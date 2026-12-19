// OuisprKeyboard/InKeyboardRecognizer.swift
//
// Apple's on-device speech recognizer, for the dictations the keyboard takes by itself.
//
// Ported from Dictus (getdictus/dictus-ios, MIT License), draft PR #992 at 02d829dc,
// `DictusCore/OnDeviceSpeech/OnDeviceRecognizer.swift`, reduced to what the keyboard uses.
import AVFAudio
import Foundation
import OuisprCore
import Speech

/// A finished recording: 16 kHz mono Int16 little-endian PCM, as the web capture posts it.
struct InKeyboardRecording {
    static let sampleRate: Double = 16_000
    var pcm16 = Data()

    var seconds: Double { Double(pcm16.count / 2) / Self.sampleRate }

    /// The same audio as Float32 in [-1, 1], the shape the collection mode stores.
    var floatSamples: [Float] {
        let count = pcm16.count / 2
        var samples = [Float](repeating: 0, count: count)
        pcm16.withUnsafeBytes { raw in
            let input = raw.bindMemory(to: Int16.self)
            for index in 0..<count { samples[index] = Float(Int16(littleEndian: input[index])) / 32_767 }
        }
        return samples
    }
}

enum InKeyboardRecognizerError: LocalizedError {
    case unavailable
    case localeNotInstalled(String)
    case empty

    var errorDescription: String? {
        switch self {
        case .unavailable: return "recognizer unavailable on this OS"
        case .localeNotInstalled(let code): return "on-device model not installed for \(code)"
        case .empty: return "no speech recognized"
        }
    }
}

/// `SpeechAnalyzer` + `SpeechTranscriber` (iOS 26+), on the device only.
///
/// WHY this module: it has no server mode (unlike `SFSpeechRecognizer`), and the model
/// runs in Apple's speech daemon, so it costs the extension no model memory. The asset
/// check refuses a locale whose model is not installed, so transcribing never downloads
/// anything; installing it is `requestInstall`, which asks iOS once in the background.
@available(iOS 26.0, *)
@MainActor
final class InKeyboardRecognizer {
    static var isAvailable: Bool { SpeechTranscriber.isAvailable }

    /// Locales whose install was already asked for in this process.
    private var provisioning: Set<String> = []

    /// Whether `languageCode` can be transcribed on the device now. When the model is
    /// missing, asks iOS to install it for the next dictation and answers false.
    func isReady(languageCode: String) async -> Bool {
        guard let module = await Self.module(for: languageCode) else {
            InKeyboardDictation.log("assetCheck", "lang=\(languageCode) supported=false")
            return false
        }
        if await Self.isInstalled(module) { return true }
        requestInstall(module)
        return false
    }

    func transcribe(_ recording: InKeyboardRecording, languageCode: String, contextualStrings: [String]) async throws -> String {
        guard let module = await Self.module(for: languageCode),
              await Self.isInstalled(module) else {
            throw InKeyboardRecognizerError.localeNotInstalled(languageCode)
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ouispr-keyboard-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try Self.writeWAV(recording, to: url)

        let analyzer = SpeechAnalyzer(
            modules: [module.transcriber],
            options: SpeechAnalyzer.Options(priority: .userInitiated, modelRetention: .whileInUse)
        )
        if !contextualStrings.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = contextualStrings
            try? await analyzer.setContext(context)
        }
        let file = try AVAudioFile(forReading: url)
        try await analyzer.start(inputAudioFile: file, finishAfterFile: true)

        var transcript = AttributedString()
        for try await result in module.transcriber.results where result.isFinal { transcript += result.text }
        let text = String(transcript.characters).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw InKeyboardRecognizerError.empty }
        return text
    }

    private struct Module {
        let transcriber: SpeechTranscriber
        let locale: Locale
    }

    private static func module(for languageCode: String) async -> Module? {
        let requested = Locale(identifier: InKeyboardDictationPolicy.localeIdentifier(
            languageCode: languageCode, deviceLocaleIdentifier: Locale.current.identifier
        ))
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: requested) else { return nil }
        return Module(transcriber: SpeechTranscriber(locale: locale, preset: .transcription), locale: locale)
    }

    /// Installed per `AssetInventory`, or listed in `SpeechTranscriber.installedLocales`.
    /// WHY both: `status` answers for this bundle's reservation, and another bundle (the
    /// app, Apple's own dictation) may have installed the same locale.
    private static func isInstalled(_ module: Module) async -> Bool {
        let status = await AssetInventory.status(forModules: [module.transcriber])
        let installed = await SpeechTranscriber.installedLocales
        let listed = installed.contains { $0.identifier(.bcp47) == module.locale.identifier(.bcp47) }
        InKeyboardDictation.log("assetCheck", "locale=\(module.locale.identifier) status=\(status) listed=\(listed)")
        return status == .installed || listed
    }

    private func requestInstall(_ module: Module) {
        let identifier = module.locale.identifier
        guard !provisioning.contains(identifier) else { return }
        provisioning.insert(identifier)
        Task {
            do {
                _ = try await AssetInventory.reserve(locale: module.locale)
                guard let request = try await AssetInventory.assetInstallationRequest(supporting: [module.transcriber]) else {
                    InKeyboardDictation.log("assetInstall", "locale=\(identifier) request=none")
                    return
                }
                InKeyboardDictation.log("assetInstall", "locale=\(identifier) step=downloading")
                try await request.downloadAndInstall()
                InKeyboardDictation.log("assetInstall", "locale=\(identifier) step=done")
            } catch {
                InKeyboardDictation.log("assetInstall", "locale=\(identifier) error=\(error.localizedDescription)")
            }
        }
    }

    private static func writeWAV(_ recording: InKeyboardRecording, to url: URL) throws {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: InKeyboardRecording.sampleRate,
                                         channels: 1, interleaved: true) else {
            throw CocoaError(.featureUnsupported)
        }
        let frames = recording.pcm16.count / 2
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else {
            throw InKeyboardRecognizerError.empty
        }
        buffer.frameLength = AVAudioFrameCount(frames)
        recording.pcm16.withUnsafeBytes { raw in
            guard let source = raw.baseAddress, let target = buffer.int16ChannelData?[0] else { return }
            memcpy(target, source, frames * 2)
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings,
                                   commonFormat: .pcmFormatInt16, interleaved: true)
        try file.write(from: buffer)
    }
}
