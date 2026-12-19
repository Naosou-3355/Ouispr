// OuisprKeyboard/InKeyboardDictation.swift
//
// Dictation that runs inside the keyboard, without opening OuisprApp, when the app's
// audio engine is cold. Ouispr Beta only.
//
// The capture technique and its edge cases (start safety net, interruptions, music,
// controller rebuilds, memory) come from Dictus (getdictus/dictus-ios, MIT License),
// draft PR #992 at 02d829dc, `DictusKeyboard/InKeyboardDictation.swift`. The integration
// is Ouispr's own: see "Playing the app's part" below.
import AVFAudio
import Foundation
import OuisprCore
import UIKit
import os

/// Records through `InKeyboardWebCapture`, transcribes with Apple's `SpeechTranscriber`,
/// and hands the text to the keyboard's normal tail (vocabulary, cleanup, style, insert).
///
/// ### Playing the app's part
/// The keyboard already knows how to follow a dictation OuisprApp runs: it reads the
/// status, heartbeat and waveform the app writes to the App Group, and polishes and
/// inserts the raw text the app hands over (`DictationHandoff.handOffToKeyboard`). This
/// type writes exactly those keys, in the same order, and posts the same Darwin
/// notifications, which this process receives too. So the overlay, the watchdog, the
/// cleanup, the Smart Modes and the insertion run unchanged, with no second copy of
/// any of them. The App Group is left at `idle` with no heartbeat when it is done, so a
/// later tap reads the app as cold again and an app launched later finds nothing owed.
@MainActor
final class InKeyboardDictation {
    static let shared = InKeyboardDictation()

    private enum Phase: String { case idle, starting, recording, transcribing, handedOff }

    private var phase: Phase = .idle

    /// Recording or transcribing in this process: the stop and cancel buttons are ours.
    var isActive: Bool { phase == .starting || phase == .recording || phase == .transcribing }

    private let defaults = AppGroup.defaults
    private var recognizerBox: AnyObject?
    private var capture: InKeyboardWebCapture?
    private var localeAnswer: (code: String, installed: Bool)?
    private var recording = InKeyboardRecording()
    private var energies: [Float] = []
    private weak var state: KeyboardState?
    private var tapAt = Date.distantPast
    private var policy: TranscriptionLanguagePolicy?
    private var firstSampleArrived = false
    private var captureEndedWithoutAudio = false
    private var heartbeatTimer: Timer?
    private var waveformTimer: Timer?
    private var transcription: Task<Void, Never>?
    /// The history entry and collected sample of the dictation handed over, so the text
    /// the cleanup produced can replace the raw in both (`polishDidFinish`).
    private var handedOffHistoryID: UUID?
    private var handedOffSampleID: UUID?

    private init() {
        Self.installKnownWords()
        DarwinNotificationCenter.addObserver(for: DarwinNotificationName.polishDidFinish) {
            DispatchQueue.main.async {
                MainActor.assumeIsolated { InKeyboardDictation.shared.tailDidFinish() }
            }
        }
        observeAudioSession()
    }

    // MARK: - Before the tap

    /// A keyboard controller appeared: load the capture page and check the language's
    /// model now, off the tap's path. The microphone stays closed.
    func prewarm(in view: UIView) {
        guard InKeyboardDictationPolicy.isEnabled, OuisprVariant.current == .beta, recognizer() != nil else { return }
        if capture == nil {
            let capture = InKeyboardWebCapture()
            capture.onEvent = { [weak self] event in self?.handle(event) }
            self.capture = capture
            Self.log("prewarm", "webview=loading \(Self.memory())")
        }
        capture?.attach(to: view)
        refreshLocaleAnswer()
    }

    private func refreshLocaleAnswer() {
        guard let code = TranscriptionLanguagePolicy.snapshot().sttLanguageCode,
              localeAnswer?.code != code || localeAnswer?.installed == false else { return }
        guard #available(iOS 26.0, *), let recognizer = recognizer() as? InKeyboardRecognizer else { return }
        Task { [weak self] in
            let installed = await recognizer.isReady(languageCode: code)
            self?.localeAnswer = (code, installed)
            Self.log("localeCheck", "lang=\(code) installed=\(installed)")
        }
    }

    private func recognizer() -> AnyObject? {
        guard #available(iOS 26.0, *), InKeyboardRecognizer.isAvailable else { return nil }
        if recognizerBox == nil { recognizerBox = InKeyboardRecognizer() }
        return recognizerBox
    }

    // MARK: - The tap

    /// The route for this tap, with every input logged on one line.
    func route(for state: KeyboardState) -> InKeyboardDictationPolicy.TapRoute {
        let policy = TranscriptionLanguagePolicy.snapshot()
        let code = policy.sttLanguageCode
        defaults.synchronize()
        let heartbeat = defaults.double(forKey: SharedKeys.recordingHeartbeat)
        let inputs = InKeyboardDictationPolicy.TapInputs(
            isBetaBuild: OuisprVariant.current == .beta,
            systemMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
            speechTranscriberAvailable: recognizer() != nil,
            hasFullAccess: state.controller?.hasFullAccess ?? false,
            microphone: Self.microphonePermission,
            languageCode: code,
            localeInstalled: code.flatMap { code in localeAnswer.flatMap { $0.code == code ? $0.installed : nil } },
            appHeartbeatAge: heartbeat > 0 ? Date().timeIntervalSince1970 - heartbeat : nil,
            appIsForeground: AppScenePhaseProbe.currentPhase(from: defaults) == .active
        )
        let route = InKeyboardDictationPolicy.route(inputs)
        if inputs.isBetaBuild {
            Self.log("route", "route=\(route) lang=\(code ?? "auto") locale=\(inputs.localeInstalled.map(String.init) ?? "unknown") "
                     + "heartbeatAge=\(inputs.appHeartbeatAge.map { String(format: "%.1f", $0) } ?? "none") "
                     + "mic=\(inputs.microphone.rawValue) fullAccess=\(inputs.hasFullAccess) foreground=\(inputs.appIsForeground)")
        }
        // A model missing now is asked for in the background, for the next tap.
        if case .app = route, inputs.localeInstalled == false { refreshLocaleAnswer() }
        return route
    }

    /// Start the keyboard's own dictation. `KeyboardState` has already written
    /// `requested` and started its watchdog.
    func start(for state: KeyboardState) {
        guard !isActive else { return }
        self.state = state
        if capture == nil, let view = state.controller?.view { prewarm(in: view) }
        guard let capture else {
            state.fallBackToOpeningApp(reason: "in-keyboard-no-capture")
            return
        }
        phase = .starting
        tapAt = Date()
        policy = TranscriptionLanguagePolicy.snapshot()
        recording = InKeyboardRecording()
        energies = []
        firstSampleArrived = false
        captureEndedWithoutAudio = false
        handedOffHistoryID = nil
        handedOffSampleID = nil

        defaults.set(false, forKey: SharedKeys.coldStartActive)
        writeHeartbeat()
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.everySecond() }
        }
        if let view = state.controller?.view { capture.attach(to: view) }
        InKeyboardAudioSession.prepareForCapture()
        capture.start()
        Self.log("start", "lang=\(policy?.sttLanguageCode ?? "auto") \(Self.memory())")
        DispatchQueue.main.asyncAfter(deadline: .now() + InKeyboardDictationPolicy.firstSampleDeadline) { [weak self, tapAt] in
            guard let self, self.tapAt == tapAt else { return }
            self.evaluateSafetyNet(trigger: "deadline")
        }
    }

    /// The overlay's stop button. False when this process is not dictating.
    func stop() -> Bool {
        guard isActive else { return false }
        switch phase {
        case .recording: finishRecording(reason: "stop-tap")
        case .starting: abort(reason: "stop-before-audio")
        default: break
        }
        return true
    }

    /// The overlay's cancel button. False when this process is not dictating.
    func cancel() -> Bool {
        guard isActive else { return false }
        abort(reason: "cancel")
        return true
    }

    // MARK: - Capture events

    private func handle(_ event: InKeyboardWebCapture.Event) {
        if case .stopped = event {
            InKeyboardAudioSession.releaseAfterCapture()
            return
        }
        guard phase == .starting || phase == .recording else { return }
        switch event {
        case .started(let rate, let device):
            Self.log("captureStarted", "latencyMs=\(msSinceTap()) contextRate=\(Int(rate)) device=\(device)")
        case .timing(let gumMs, let contextMs, let firstMs):
            Self.log("captureTiming", "getUserMediaMs=\(Int(gumMs)) audioContextMs=\(Int(contextMs)) pageFirstSampleMs=\(Int(firstMs))")
        case .samples(let data, let rms):
            recording.pcm16.append(data)
            energies.append(min(rms * 15, 1))
            if energies.count > 30 { energies.removeFirst(energies.count - 30) }
            if !firstSampleArrived {
                firstSampleArrived = true
                phase = .recording
                Self.log("firstSample", "tapToFirstSampleMs=\(msSinceTap())")
                writeStatus(.recording)
                waveformTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.publishWaveform() }
                }
            }
            if recording.seconds >= InKeyboardDictationPolicy.maximumSeconds { finishRecording(reason: "max-duration") }
        case .interrupted(let reason):
            Self.log("captureInterrupted", "reason=\(reason)")
            applyInterruption(reason: reason)
        case .failed(let reason):
            Self.log("captureFailed", "reason=\(reason) seconds=\(String(format: "%.2f", recording.seconds))")
            if reason.contains("NotAllowedError") {
                abort(reason: "microphone-refused")
                refuseForMicrophone()
            } else {
                applyInterruption(reason: "failed")
            }
        case .stopped:
            break
        }
    }

    /// A call, Siri, the page's capture ending: keep what was said, or, when nothing
    /// was, open the app as the tap would have before.
    private func applyInterruption(reason: String) {
        guard phase == .starting || phase == .recording else { return }
        switch InKeyboardDictationPolicy.interruption(recordedSeconds: recording.seconds) {
        case .finishKeepingText:
            finishRecording(reason: "interruption-\(reason)")
        case .openApp:
            captureEndedWithoutAudio = true
            evaluateSafetyNet(trigger: "capture-ended")
        }
    }

    private func evaluateSafetyNet(trigger: String) {
        guard let state else { return }
        let elapsed = Date().timeIntervalSince(tapAt)
        let verdict = InKeyboardDictationPolicy.safetyNet(.init(
            elapsed: elapsed,
            keyboardHasAudio: recording.seconds >= InKeyboardDictationPolicy.minimumUsefulSeconds || phase == .recording,
            captureEndedWithoutAudio: captureEndedWithoutAudio,
            dictationEnded: !isActive
        ))
        Self.log("safetyNet", "verdict=\(verdict) trigger=\(trigger) elapsedMs=\(Int(elapsed * 1000))")
        guard verdict == .openApp else { return }
        // Never open the app for a keyboard the user can no longer see.
        guard state.isKeyboardVisible else {
            abort(reason: "safety-net-keyboard-hidden")
            return
        }
        stopEverything()
        phase = .idle
        defaults.removeObject(forKey: SharedKeys.recordingHeartbeat)
        defaults.synchronize()
        state.fallBackToOpeningApp(reason: "in-keyboard-\(trigger)")
    }

    // MARK: - Transcription and hand-over

    private func finishRecording(reason: String) {
        guard phase == .recording else { return }
        capture?.stop()
        waveformTimer?.invalidate()
        waveformTimer = nil
        let finished = recording
        recording = InKeyboardRecording()
        Self.log("recordingStopped", "reason=\(reason) seconds=\(String(format: "%.1f", finished.seconds)) \(Self.memory())")
        guard finished.seconds >= InKeyboardDictationPolicy.minimumUsefulSeconds,
              let policy, let code = policy.sttLanguageCode,
              #available(iOS 26.0, *), let recognizer = recognizer() as? InKeyboardRecognizer else {
            fail("recording too short or no language (\(String(format: "%.2f", finished.seconds)) s)")
            return
        }
        phase = .transcribing
        writeStatus(.transcribing)
        HapticFeedback.recordingStopped()
        // Read at the same moment the app reads it (`DictationCoordinator`, #79, #226).
        let smartMode = SmartModeStore.resolveArmedMode()
        let begun = Date()
        transcription = Task { [weak self] in
            do {
                let text = try await recognizer.transcribe(finished, languageCode: code, contextualStrings: Self.vocabularyTerms())
                guard let self, !Task.isCancelled, self.phase == .transcribing else { return }
                Self.log("transcribed", "ms=\(Int(Date().timeIntervalSince(begun) * 1000)) chars=\(text.count) \(Self.memory())")
                self.transcription = nil
                self.handOver(engineText: text, recording: finished, policy: policy, smartMode: smartMode)
            } catch {
                guard let self, !Task.isCancelled, self.phase == .transcribing else { return }
                self.fail("transcription: \(error.localizedDescription)")
            }
        }
    }

    /// What `DictationCoordinator` does between a transcript and the keyboard's tail,
    /// then `handOffToKeyboard`'s writes, key for key.
    private func handOver(engineText: String, recording: InKeyboardRecording,
                          policy: TranscriptionLanguagePolicy, smartMode: SmartModeResolution) {
        let transcript = DictationTranscript.corrected(engineText)
        DictationTally.record(transcript.text, audioDuration: recording.seconds)
        handedOffSampleID = DictationSampleStore.shared.recordIfEnabled(
            samples: recording.floatSamples, transcript: transcript, policy: policy,
            origin: .keyboard, engineOverride: "AP"
        )
        // The keyboard never writes the history file (two writers lose dictations, audit
        // of 4 Dec 2026): it leaves the record in the App Group outbox and the app adds
        // it at its next activation. Same gates as `append`: switched on, not blank.
        handedOffHistoryID = nil
        if HistoryAvailability.isEntitled,
           !transcript.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let record = TranscriptionRecord(text: transcript.text, policy: policy, duration: recording.seconds)
            if HistoryOutbox().enqueue(.append(record)) { handedOffHistoryID = record.id }
        }

        defaults.set(transcript.text, forKey: SharedKeys.lastTranscription)
        if let engineRaw = transcript.engineRaw {
            defaults.set(engineRaw, forKey: SharedKeys.lastTranscriptionEngineRaw)
        } else {
            defaults.removeObject(forKey: SharedKeys.lastTranscriptionEngineRaw)
        }
        if let data = try? JSONEncoder().encode(policy) {
            defaults.set(data, forKey: SharedKeys.lastTranscriptionPolicy)
        } else {
            defaults.removeObject(forKey: SharedKeys.lastTranscriptionPolicy)
        }
        defaults.set(recording.seconds, forKey: SharedKeys.lastTranscriptionDuration)
        if let mode = smartMode.mode, let data = try? JSONEncoder().encode(mode) {
            defaults.set(data, forKey: SharedKeys.lastTranscriptionSmartMode)
        } else {
            defaults.removeObject(forKey: SharedKeys.lastTranscriptionSmartMode)
        }
        if let skipped = smartMode.skipped, let data = try? JSONEncoder().encode(skipped) {
            defaults.set(data, forKey: SharedKeys.lastTranscriptionSmartModeSkipped)
        } else {
            defaults.removeObject(forKey: SharedKeys.lastTranscriptionSmartModeSkipped)
        }
        defaults.set(UUID().uuidString, forKey: SharedKeys.handoffToken)
        defaults.set(Date().timeIntervalSince1970, forKey: SharedKeys.lastTranscriptionTimestamp)
        defaults.set(DictationStatus.ready.rawValue, forKey: SharedKeys.dictationStatus)
        PolishedTextChannel.clear(in: defaults)
        stopEverything()
        defaults.removeObject(forKey: SharedKeys.recordingHeartbeat)
        defaults.removeObject(forKey: SharedKeys.waveformEnergy)
        defaults.removeObject(forKey: SharedKeys.recordingElapsedSeconds)
        defaults.synchronize()
        phase = .handedOff
        Self.log("handedOver", "chars=\(transcript.text.count) vocabularyChanged=\(transcript.engineRaw != nil) "
                 + "mode=\(smartMode.mode?.id ?? "normal") history=\(handedOffHistoryID != nil) collected=\(handedOffSampleID != nil)")
        DarwinNotificationCenter.post(DarwinNotificationName.statusChanged)
        DarwinNotificationCenter.post(DarwinNotificationName.transcriptionReady)
        showFirstUseLineIfNeeded()
    }

    /// The keyboard's tail posted `polishDidFinish`, the post the app would have answered:
    /// the cleaned text joins the history entry and the collected sample, and the App
    /// Group goes back to `idle`, as `polishHandoffFinished` does in the app.
    private func tailDidFinish() {
        guard phase == .handedOff else { return }
        phase = .idle
        if let produced = PolishedTextChannel.read(from: defaults).text {
            if let id = handedOffHistoryID { HistoryOutbox().enqueue(.updateText(id: id, text: produced)) }
            DictationSampleStore.shared.setPolished(produced, for: handedOffSampleID)
        }
        handedOffHistoryID = nil
        handedOffSampleID = nil
        let stored = defaults.string(forKey: SharedKeys.dictationStatus)
        if stored == DictationStatus.ready.rawValue {
            defaults.set(DictationStatus.idle.rawValue, forKey: SharedKeys.dictationStatus)
            defaults.synchronize()
            DarwinNotificationCenter.post(DarwinNotificationName.statusChanged)
        }
        Self.log("tailFinished", Self.memory())
    }

    // MARK: - The App Group, written as the app would

    private func writeStatus(_ status: DictationStatus) {
        defaults.set(status.rawValue, forKey: SharedKeys.dictationStatus)
        writeHeartbeat()
        defaults.synchronize()
        DarwinNotificationCenter.post(DarwinNotificationName.statusChanged)
    }

    private func writeHeartbeat() {
        defaults.set(Date().timeIntervalSince1970, forKey: SharedKeys.recordingHeartbeat)
    }

    private func publishWaveform() {
        guard phase == .recording else { return }
        if let data = try? JSONEncoder().encode(energies) {
            defaults.set(data, forKey: SharedKeys.waveformEnergy)
        }
        defaults.set(recording.seconds, forKey: SharedKeys.recordingElapsedSeconds)
        DarwinNotificationCenter.post(DarwinNotificationName.waveformUpdate)
    }

    private func everySecond() {
        guard isActive else { return }
        writeHeartbeat()
        // iOS rebuilds keyboard controllers mid-dictation: keep the web view in the one
        // on screen, or WebKit throttles the capture.
        if let view = state?.controller?.view { capture?.attach(to: view) }
    }

    // MARK: - Endings

    private func stopEverything() {
        capture?.stop()
        transcription?.cancel()
        transcription = nil
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        waveformTimer?.invalidate()
        waveformTimer = nil
        recording = InKeyboardRecording()
        energies = []
    }

    /// Drop the dictation and leave the App Group at `idle`.
    private func abort(reason: String) {
        Self.log("abort", "reason=\(reason) phase=\(phase.rawValue)")
        stopEverything()
        phase = .idle
        state?.forceResetToIdle()
    }

    private func fail(_ reason: String) {
        Self.log("failed", "reason=\(reason) \(Self.memory())")
        abort(reason: "failed")
        state?.presentStatusMessage(
            String(localized: "Dictation in the keyboard failed. Try again.",
                   comment: "Keyboard line when a dictation recorded inside the keyboard (Ouispr app closed) could not be transcribed."),
            reason: "inKeyboardFailed",
            timeoutReason: "inKeyboardFailed-timeout"
        )
    }

    /// Neither the keyboard nor the app can record: say so in one line, open nothing.
    func refuseForMicrophone() {
        Self.log("microphoneDenied", "")
        let state = self.state ?? KeyboardState.shared
        state.forceResetToIdle()
        state.presentStatusMessage(
            String(localized: "Microphone access is off for Ouispr. Turn it on in Settings to dictate.",
                   comment: "Keyboard line when the microphone permission of the Ouispr app is refused."),
            reason: "inKeyboardMicrophoneDenied",
            timeoutReason: "inKeyboardMicrophoneDenied-timeout"
        )
    }

    private static let firstUseKey = "ouispr.inKeyboardDictation.firstUseShown"

    /// Once: why this text came from Apple's engine and not Parakeet.
    private func showFirstUseLineIfNeeded() {
        guard !defaults.bool(forKey: Self.firstUseKey) else { return }
        defaults.set(true, forKey: Self.firstUseKey)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.state?.presentStatusMessage(
                String(localized: "The Ouispr app was closed, so Apple's on-device engine transcribed this dictation.",
                       comment: "One-time keyboard line after the first dictation transcribed inside the keyboard."),
                reason: "inKeyboardFirstUse",
                timeoutReason: "inKeyboardFirstUse-timeout"
            )
        }
    }

    // MARK: - System audio events

    private func observeAudioSession() {
        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard raw.flatMap(AVAudioSession.InterruptionType.init(rawValue:)) == .began else { return }
            MainActor.assumeIsolated { InKeyboardDictation.shared.applyInterruption(reason: "audio-session") }
        }
    }

    // MARK: - Inputs

    static var microphonePermission: InKeyboardDictationPolicy.MicrophonePermission {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return .granted
        case .denied: return .denied
        default: return .undetermined
        }
    }

    /// The user's vocabulary, offered to Apple's recognizer as hints. Empty without the
    /// entitlement, as `CustomVocabulary.corrected` treats it. The stored entries with
    /// the keyboard's pending requests applied (`CustomVocabulary.currentEntries`), so a
    /// term just added from the pill is a hint before OuisprApp has drained it.
    private static func vocabularyTerms() -> [String] {
        guard VocabularyAvailability.isEntitled else { return [] }
        return CustomVocabulary.currentEntries().filter(\.isEnabled).map(\.term)
    }

    /// Give `CustomVocabulary.corrected` (reached through `DictationTranscript.corrected`
    /// in `handOver`) the keyboard's dictionary, so the term-only fuzzy pass runs here
    /// as it does in OuisprApp. The keyboard's is the active language only
    /// (`TextPredictionEngine.isKnownWord`); without it the fuzzy step would be skipped.
    private static func installKnownWords() {
        guard CustomVocabulary.isKnownWord == nil else { return }
        CustomVocabulary.isKnownWord = { word in TextPredictionEngine.shared.isKnownWord(word) }
    }

    private func msSinceTap() -> Int { Int(Date().timeIntervalSince(tapAt) * 1000) }

    private static func memory() -> String {
        "footprintKB=\(MemoryFootprint.residentKB()) availableKB=\(Int(os_proc_available_memory() / 1024))"
    }

    nonisolated static func log(_ action: String, _ details: String) {
        PersistentLog.log(.diagnosticProbe(component: "InKeyboardDictation", instanceID: "shared",
                                           action: action, details: details))
    }
}

/// The keyboard extension's side of the audio session, so music paused by the capture
/// can resume. Ported unchanged in substance from Dictus PR #992 (MIT License), where
/// the reasoning is measured: WebKit's capture session is PlayAndRecord without
/// MixWithOthers and deactivates without notifying others, in WebKit's process, so
/// ducking is not reachable. When music plays, the extension activates its own
/// non-mixable session before the capture and deactivates it with
/// `notifyOthersOnDeactivation` after, which is the signal a music app resumes on.
enum InKeyboardAudioSession {
    private static var interruptedMusic = false

    static func prepareForCapture() {
        let session = AVAudioSession.sharedInstance()
        // Ask for the iPhone microphone, so AirPods stay on A2DP.
        if let builtIn = session.availableInputs?.first(where: { $0.portType == .builtInMic }) {
            try? session.setPreferredInput(builtIn)
        }
        guard session.isOtherAudioPlaying else {
            interruptedMusic = false
            return
        }
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
            interruptedMusic = true
        } catch {
            interruptedMusic = false
            InKeyboardDictation.log("audioSession", "phase=prepare error=\(error.localizedDescription)")
        }
    }

    static func releaseAfterCapture() {
        guard interruptedMusic else { return }
        interruptedMusic = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            do {
                try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            } catch {
                InKeyboardDictation.log("audioSession", "phase=release error=\(error.localizedDescription)")
            }
        }
    }
}

// MARK: - The tap, from KeyboardState

extension KeyboardState {

    /// Take this tap in the keyboard when the app cannot record it from the background
    /// (`InKeyboardDictationPolicy.route`). True when the tap is handled: recorded here,
    /// or refused for the microphone. False leaves today's path to run.
    func takeTapInKeyboardIfPossible() -> Bool {
        MainActor.assumeIsolated {
            let dictation = InKeyboardDictation.shared
            switch dictation.route(for: self) {
            case .app:
                return false
            case .microphoneDenied:
                dictation.refuseForMicrophone()
                return true
            case .inKeyboard:
                activeSessionID = String(UUID().uuidString.prefix(8))
                logProbe("startRecording", details: "route=inKeyboard \(sessionDetails())")
                PersistentLog.log(.keyboardMicTapped)
                markRequested()
                dictation.start(for: self)
                return true
            }
        }
    }

    /// How long after one opening another is taken for the same tap.
    static let fallbackOpenWindow: TimeInterval = 3

    /// Today's path for a tap nobody in the background took: open OuisprApp to record,
    /// or on its preparation screen when its model is not ready. Called by the 500 ms
    /// fallback of `KeyboardState.startRecording` and by the safety net above.
    func fallBackToOpeningApp(reason: String) {
        if let deferral = preparationDeferral() {
            forceResetToIdle()
            deferRecordingForModelPreparation(
                reason: "model became unready before fallback URL (\(deferral))"
            )
            return
        }
        // One opening per tap (Alex, 1 Dec 2026: the trip to the app and back could run
        // twice). The 500 ms fallback and the in-keyboard safety net can both decide to
        // open for the same tap; the second one inside the window is dropped.
        if let last = lastFallbackOpenAt, Date().timeIntervalSince(last) < Self.fallbackOpenWindow {
            logProbe("fallbackOpenURL-skipped", details: "reason=\(reason) sinceLastMs=\(Int(Date().timeIntervalSince(last) * 1000))")
            return
        }
        lastFallbackOpenAt = Date()
        logProbe("fallbackOpenURL", details: "reason=\(reason) \(sessionDetails())")
        // App didn't respond — not running. Open URL to launch it.
        //
        // The host resolved at the tap rides along as `&hostId=` (#23), and is
        // consumed here so it cannot be reused by a later hand-off. A nil host
        // simply omits the parameter and the app shows the swipe-back overlay,
        // which is what it does today.
        let hostId = pendingHostId
        pendingHostId = nil
        guard let url = KeyboardDictationURL.dictationURL(intent: .record, hostId: hostId) else {
            return
        }
        openOuisprURL(url)
    }
}

/// When the keyboard last opened OuisprApp to record. File scope because the extension
/// above cannot store it. Not `@MainActor`: `KeyboardState` is not isolated, so the
/// compiler cannot check it; its callers (the 500 ms fallback and the safety net) run on
/// the main thread, like every other `KeyboardState` write.
private var lastFallbackOpenAt: Date?
