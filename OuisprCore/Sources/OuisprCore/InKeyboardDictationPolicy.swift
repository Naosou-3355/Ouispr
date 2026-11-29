// OuisprCore/Sources/OuisprCore/InKeyboardDictationPolicy.swift
// When the keyboard records and transcribes a dictation by itself, without opening
// OuisprApp, and what it does when that capture cannot start.
import Foundation

/// The decisions of the in-keyboard dictation path, as pure functions.
///
/// WHY a keyboard path at all: OuisprApp can only record from the background while its
/// audio engine is already running (`UIBackgroundModes: audio`). iOS refuses to start
/// an engine from the background, so when the engine is cold the keyboard has always
/// opened the app to record, which takes the user out of the app they were typing in.
/// The keyboard extension cannot run `AVAudioEngine` itself, but a 1 pt `WKWebView`
/// can capture the microphone in WebKit's own processes (the technique Raycast, the
/// open-source `stephancill/ios-keyboard-dictation` and KeyboardKit 11.3 use), and
/// Apple's `SpeechTranscriber` transcribes on the device in Apple's speech daemon,
/// outside the extension's ~60 MB budget. Parakeet does not fit in that budget, so the
/// warm app keeps every dictation it can take.
///
/// WHY these rules live here: they are the part of the feature that can be wrong without
/// a device, and the only part `swift test` can reach.
public enum InKeyboardDictationPolicy {

    /// Off since 2026-11-29: on the device, Apple's transcription proved clearly worse
    /// than Parakeet, so every tap takes the app path again (open the app, Parakeet
    /// transcribes, automatic return to the previous app). The code stays for a later
    /// trial; flipping this back is the only switch.
    public static let isEnabled = false

    /// The app's idle engine writes its heartbeat every 3 s (`UnifiedAudioEngine`, idle
    /// fast path), so a heartbeat younger than this means the engine is running and the
    /// app can record from the background, as it always has. 1.5 s of slack over the
    /// throttle absorbs a late audio callback.
    public static let warmHeartbeatAge: TimeInterval = 4.5

    /// No first sample by then: the keyboard gives up on its own capture and takes the
    /// path every tap took before, opening the app. Measured upstream on devices
    /// (iOS 26/27): tap to first sample 374–1240 ms over 30 starts; WebKit's start
    /// watchdog is 3 s, so this waits a little beyond it.
    public static let firstSampleDeadline: TimeInterval = 3.5

    /// A capture that ends with less audio than this is treated as never having
    /// started: the safety net opens the app rather than inserting nothing.
    public static let minimumUsefulSeconds: Double = 0.5

    /// Hard cap on one recording held in the extension: 120 s of 16 kHz Int16 is
    /// 3.75 MB of memory.
    public static let maximumSeconds: Double = 120

    /// Microphone permission of the containing app, which WebKit's capture is
    /// attributed to.
    public enum MicrophonePermission: String, Sendable {
        case granted, denied, undetermined
    }

    /// Everything the tap decision reads, gathered by the keyboard.
    public struct TapInputs: Equatable, Sendable {
        public var isBetaBuild: Bool
        public var systemMajorVersion: Int
        public var speechTranscriberAvailable: Bool
        public var hasFullAccess: Bool
        public var microphone: MicrophonePermission
        /// The dictation language the policy resolves to, nil under automatic detection.
        public var languageCode: String?
        /// Nil while the asset check has not answered yet for this language.
        public var localeInstalled: Bool?
        /// Age of OuisprApp's heartbeat in seconds, nil when there is none.
        public var appHeartbeatAge: TimeInterval?
        /// OuisprApp is the foreground app (the keyboard types into Ouispr itself).
        public var appIsForeground: Bool

        public init(isBetaBuild: Bool,
                    systemMajorVersion: Int,
                    speechTranscriberAvailable: Bool,
                    hasFullAccess: Bool,
                    microphone: MicrophonePermission,
                    languageCode: String?,
                    localeInstalled: Bool?,
                    appHeartbeatAge: TimeInterval?,
                    appIsForeground: Bool) {
            self.isBetaBuild = isBetaBuild
            self.systemMajorVersion = systemMajorVersion
            self.speechTranscriberAvailable = speechTranscriberAvailable
            self.hasFullAccess = hasFullAccess
            self.microphone = microphone
            self.languageCode = languageCode
            self.localeInstalled = localeInstalled
            self.appHeartbeatAge = appHeartbeatAge
            self.appIsForeground = appIsForeground
        }
    }

    /// What a mic tap does.
    public enum TapRoute: Equatable, Sendable {
        /// Record and transcribe in the keyboard.
        case inKeyboard
        /// Today's path: Darwin post to the app, URL after 500 ms if it does not answer.
        case app(reason: String)
        /// Neither path can record: the microphone is refused for Ouispr.
        case microphoneDenied
    }

    /// The route for one mic tap. Every `.app` names its reason, for the log line.
    public static func route(_ inputs: TapInputs, enabled: Bool = isEnabled) -> TapRoute {
        guard enabled else { return .app(reason: "disabled") }
        guard inputs.isBetaBuild else { return .app(reason: "not-beta") }
        guard inputs.systemMajorVersion >= 26 else { return .app(reason: "ios-\(inputs.systemMajorVersion)") }
        guard inputs.speechTranscriberAvailable else { return .app(reason: "no-speechtranscriber") }
        guard inputs.hasFullAccess else { return .app(reason: "no-full-access") }
        // The app itself is on screen: it records in the foreground, with Parakeet.
        if inputs.appIsForeground { return .app(reason: "app-foreground") }
        // The warm app records from the background with Parakeet: it keeps the tap.
        if let age = inputs.appHeartbeatAge, age >= 0, age < warmHeartbeatAge {
            return .app(reason: "app-warm")
        }
        switch inputs.microphone {
        case .granted: break
        // Refused: the app could not record either, so opening it would only hide why.
        case .denied: return .microphoneDenied
        // Never asked: the app is where iOS can ask.
        case .undetermined: return .app(reason: "microphone-undetermined")
        }
        guard let code = inputs.languageCode else { return .app(reason: "auto-detect") }
        // Unknown counts as installed: the transcription re-checks, and a missing model
        // then ends as a failure the user can retry, never as a wrong text.
        if inputs.localeInstalled == false { return .app(reason: "locale-\(code)-missing") }
        return .inKeyboard
    }

    /// What the safety net sees when it looks.
    public struct SafetyNetReading: Equatable, Sendable {
        public var elapsed: TimeInterval
        public var keyboardHasAudio: Bool
        public var captureEndedWithoutAudio: Bool
        public var dictationEnded: Bool

        public init(elapsed: TimeInterval, keyboardHasAudio: Bool,
                    captureEndedWithoutAudio: Bool, dictationEnded: Bool) {
            self.elapsed = elapsed
            self.keyboardHasAudio = keyboardHasAudio
            self.captureEndedWithoutAudio = captureEndedWithoutAudio
            self.dictationEnded = dictationEnded
        }
    }

    public enum SafetyNetVerdict: Equatable, Sendable {
        /// Abandon the keyboard's capture and open the app, as every tap did before.
        case openApp
        /// The keyboard has audio, or the dictation is over: nothing to do.
        case standDown
        /// Too early to tell.
        case keepWaiting
    }

    public static func safetyNet(_ reading: SafetyNetReading) -> SafetyNetVerdict {
        if reading.dictationEnded { return .standDown }
        if reading.captureEndedWithoutAudio { return .openApp }
        if reading.keyboardHasAudio { return .standDown }
        return reading.elapsed >= firstSampleDeadline ? .openApp : .keepWaiting
    }

    /// What an interruption (a call, Siri, the capture ending) does to a recording.
    public enum InterruptionAction: Equatable, Sendable {
        /// Keep what was said: transcribe and insert it.
        case finishKeepingText
        /// Too little was recorded to be a dictation: let the safety net open the app.
        case openApp
    }

    public static func interruption(recordedSeconds: Double) -> InterruptionAction {
        recordedSeconds < minimumUsefulSeconds ? .openApp : .finishKeepingText
    }

    /// The locale identifier handed to `SpeechTranscriber.supportedLocale(equivalentTo:)`.
    ///
    /// The device's own region when its language is the dictation language (a French
    /// iPhone in Belgium asks for fr-BE), otherwise the language's main region.
    public static func localeIdentifier(languageCode: String, deviceLocaleIdentifier: String) -> String {
        let device = deviceLocaleIdentifier.replacingOccurrences(of: "-", with: "_")
        let parts = device.split(separator: "_")
        if parts.count >= 2, parts[0].lowercased() == languageCode.lowercased() {
            return "\(languageCode.lowercased())_\(parts[parts.count - 1].uppercased())"
        }
        let defaults = ["fr": "fr_FR", "en": "en_US", "es": "es_ES", "de": "de_DE", "it": "it_IT", "pt": "pt_BR"]
        return defaults[languageCode.lowercased()] ?? languageCode
    }
}
