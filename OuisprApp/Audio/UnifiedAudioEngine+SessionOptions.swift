// OuisprApp/Audio/UnifiedAudioEngine+SessionOptions.swift
// What the audio session asks of the rest of the device: lowering other apps' audio
// while the user speaks, and the record permission.
//
// WHY a file of its own: UnifiedAudioEngine.swift went past the file_length budget of
// #146 again when the ducking moved from "whole standby window" to "only while the user
// speaks". The stored wish (`ducksOtherAudio`) stays in the main file, internal rather
// than private, next to `sessionConfigured` which it follows.
@preconcurrency import AVFoundation
import OuisprCore

extension UnifiedAudioEngine {
    // MARK: - Other Audio Ducking

    /// The category options for the session, with or without lowering other apps' audio.
    ///
    /// `.mixWithOthers` in both: without it, activating `.playAndRecord` would stop the
    /// user's music instead of playing under it.
    static func sessionOptions(ducking: Bool) -> AVAudioSession.CategoryOptions {
        var options: AVAudioSession.CategoryOptions = [.allowBluetoothA2DP, .defaultToSpeaker, .mixWithOthers]
        if ducking {
            options.insert(.duckOthers)
        }
        return options
    }

    /// Lower other apps' audio while the user speaks, or give it back its own volume.
    ///
    /// The wanted state is stored first, so a session that is not active yet picks it up
    /// in `configureAudioSession`. On an active session the category is changed in place,
    /// without deactivating: a deactivation would stop the warm engine, and a stopped input
    /// cannot be started again from the background (#106). Ducking starts on activation,
    /// so turning it on also re-asserts `setActive(true)`.
    ///
    /// Best effort, never thrown: a failure only leaves the music at the wrong volume, and
    /// must not cost the user their dictation. The log line says it happened.
    func setOtherAudioDucking(_ ducking: Bool, context: String) {
        ducksOtherAudio = ducking
        guard sessionConfigured else { return }
        let session = AVAudioSession.sharedInstance()
        guard session.category == .playAndRecord,
              session.categoryOptions.contains(.duckOthers) != ducking else { return }
        do {
            try session.setCategory(.playAndRecord, options: Self.sessionOptions(ducking: ducking))
            if ducking {
                try session.setActive(true)
            }
            PersistentLog.log(.otherAudioDucking(context: context, ducking: ducking))
        } catch {
            PersistentLog.log(.otherAudioDuckingFailed(
                context: context,
                ducking: ducking,
                error: error.localizedDescription
            ))
        }
    }

    // MARK: - Record Permission

    /// Check and request microphone permission if needed.
    /// Returns true if permission is granted, false otherwise.
    func ensureMicrophonePermission() async throws -> Bool {
        let session = AVAudioSession.sharedInstance()
        switch session.recordPermission {
        case .granted:
            return true
        case .undetermined:
            let granted = await withCheckedContinuation { continuation in
                session.requestRecordPermission { allowed in
                    continuation.resume(returning: allowed)
                }
            }
            return granted
        case .denied:
            throw AudioEngineError.permissionDenied
        @unknown default:
            return false
        }
    }

    /// The record permission, read without asking for it.
    ///
    /// `AVAudioApplication` rather than the session's `recordPermission`, which iOS 17
    /// deprecated; the onboarding already reads it this way.
    static func currentRecordPermission() -> MicrophonePermissionState {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            return .granted
        case .denied:
            return .denied
        case .undetermined:
            return .undetermined
        @unknown default:
            // An unknown future state is not a grant, and treating it as undetermined
            // keeps the warm-up from opening an input iOS may answer with a prompt.
            return .undetermined
        }
    }
}
