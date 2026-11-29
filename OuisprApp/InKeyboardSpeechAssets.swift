// OuisprApp/InKeyboardSpeechAssets.swift
// Ouispr Beta: make sure Apple's on-device speech model for the dictation language is on
// the iPhone, so the keyboard can transcribe a dictation itself while the app is closed.
import Foundation
import OuisprCore
import Speech

/// Asks iOS, once per activation, to install `SpeechTranscriber`'s model for the
/// dictation language. The keyboard asks too (`InKeyboardRecognizer.requestInstall`);
/// this is the second chance, from the process that certainly may download.
///
/// Inspired by Dictus (getdictus/dictus-ios, MIT License), draft PR #992,
/// `DictusApp/Views/InKeyboardSpeechAssets.swift`.
@MainActor
enum InKeyboardSpeechAssets {
    private static var inFlight = false

    static func prepareIfBeta() {
        guard InKeyboardDictationPolicy.isEnabled, OuisprVariant.current == .beta, !inFlight else { return }
        guard #available(iOS 26.0, *), SpeechTranscriber.isAvailable,
              let code = TranscriptionLanguagePolicy.snapshot().sttLanguageCode else { return }
        inFlight = true
        Task {
            defer { inFlight = false }
            let requested = Locale(identifier: InKeyboardDictationPolicy.localeIdentifier(
                languageCode: code, deviceLocaleIdentifier: Locale.current.identifier
            ))
            guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: requested) else { return }
            let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
            let status = await AssetInventory.status(forModules: [transcriber])
            log("status=\(status) locale=\(locale.identifier)")
            guard status != .installed else { return }
            do {
                _ = try await AssetInventory.reserve(locale: locale)
                if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                    try await request.downloadAndInstall()
                    log("installed locale=\(locale.identifier)")
                }
            } catch {
                log("error=\(error.localizedDescription)")
            }
        }
    }

    private static func log(_ details: String) {
        PersistentLog.log(.diagnosticProbe(component: "InKeyboardSpeechAssets", instanceID: "app",
                                           action: "assets", details: details))
    }
}
