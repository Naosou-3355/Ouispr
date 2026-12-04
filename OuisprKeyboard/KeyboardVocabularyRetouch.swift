// OuisprKeyboard/KeyboardVocabularyRetouch.swift
// Watches a dictation the keyboard just typed for a word the user corrects (lot 1.11).
import Foundation
import UIKit
import OuisprCore

/// The keyboard's half of automatic vocabulary learning: after a dictation is inserted,
/// it watches the field for a minute, and when a word of that dictation has been
/// replaced by a close spelling of it, it leaves the pair in `VocabularyLearningInbox`
/// for OuisprApp to count.
///
/// ### Why its own copy of the dictation
///
/// The dictation undo's record (`KeyboardState.dictationUndoText`) lives eight seconds
/// and dies on the first keystroke — by design, since it authorises deleting text. A
/// correction takes longer than that and *is* keystrokes. This record authorises
/// nothing but a comparison, so it can live `windowDuration` and survive typing.
///
/// ### When the window closes
///
/// After `windowDuration`, when the field's input session changes (another field,
/// the keyboard dismissed — `documentIdentifier`; a host that reports none never
/// opens one, since two nil identifiers do not prove the same field), when the field no longer holds the
/// dictation (sent, cleared, rewritten: `VocabularyRetouchDetector` answers nil), and
/// when the next dictation is inserted. What was last reported stays reported.
///
/// ### Privacy
///
/// Only the dictation's own words, and only a replacement that is a close spelling of
/// them, are ever written (see `VocabularyRetouchDetector`). The dictation's text is
/// held in memory for the window and never written: the inbox names it by a hash. No
/// window opens in a secure field, without Full Access, or without Pro.
///
/// ### Cost per keystroke
///
/// With no window open — almost every keystroke — one optional check. With one open,
/// one read of the context around the caret; when that context is the one already
/// compared (a caret move, or `selectionDidChange` after `textDidChange` for the same
/// keystroke), nothing more. Otherwise a word alignment of the dictation against a
/// window of about twice its length around the caret
/// (`VocabularyRetouchDetector.trimmedContext`). The file is rewritten only when the
/// set of observations changes.
@MainActor
final class KeyboardVocabularyRetouch {

    static let shared = KeyboardVocabularyRetouch()

    /// How long after an insertion a correction still counts.
    static let windowDuration: TimeInterval = 60

    private struct Window {
        let dictated: String
        let dictationKey: String
        let documentID: String
        let deadline: Date
        var reported: [VocabularyLearningObservation]
        /// Whether the field has been seen holding the dictation. Until then a field
        /// that does not hold it proves nothing: the host's context can lag one turn
        /// behind the insertion (see `armDictationUndo`).
        var confirmed: Bool
        /// The host context last compared, before and after the caret joined: the same
        /// text again is not aligned again.
        var lastContext: String?
    }

    private var window: Window?

    private init() {}

    /// A dictation was just inserted. Opens a window on it, closing any previous one.
    func dictationInserted(_ dictated: String) {
        window = nil
        guard let proxy = KeyboardState.shared.controller?.textDocumentProxy,
              KeyboardState.shared.controller?.hasFullAccess == true,
              proxy.isSecureTextEntry != true,
              VocabularyAvailability.suggestionsAreUnlocked,
              VocabularyRetouchDetector.canWatch(dictated),
              VocabularyLearningInbox.appGroup != nil,
              // No identifier, no way to tell this field from the next one: no window.
              let documentID = OuisprTextProxyIdentity.documentIdentifier(of: proxy)?.uuidString else { return }
        window = Window(
            dictated: dictated,
            dictationKey: VocabularyLearningLedger.dictationKey(for: dictated),
            documentID: documentID,
            deadline: Date().addingTimeInterval(Self.windowDuration),
            reported: [],
            confirmed: false,
            lastContext: nil
        )
    }

    /// The host's text or caret may have changed. Bails out at once with no window.
    func textMayHaveChanged(_ proxy: UITextDocumentProxy) {
        guard var current = window else { return }
        // A nil identifier never equals the window's: the window closes.
        guard Date() < current.deadline,
              let documentID = OuisprTextProxyIdentity.documentIdentifier(of: proxy)?.uuidString,
              documentID == current.documentID else {
            window = nil
            return
        }
        let before = proxy.documentContextBeforeInput, after = proxy.documentContextAfterInput
        let context = (before ?? "") + (after ?? "")
        guard context != current.lastContext else { return }
        current.lastContext = context
        window = current
        guard let found = VocabularyRetouchDetector.observations(
            dictated: current.dictated,
            dictationKey: current.dictationKey,
            before: before,
            after: after,
            // The app filters again; asking here keeps a pair it would refuse off the disk.
            isKnownWord: { TextPredictionEngine.shared.isKnownWord($0) }
        ) else {
            if current.confirmed { window = nil }
            return
        }
        current.confirmed = true
        window = current
        guard found != current.reported, let inbox = VocabularyLearningInbox.appGroup else { return }
        if inbox.replace(found, forDictation: current.dictationKey) {
            current.reported = found
            window = current
        }
    }
}

extension KeyboardViewController {

    /// What `textDidChange` and `selectionDidChange` add for automatic learning: one
    /// check when no dictation is being watched.
    func refreshVocabularyRetouch() {
        KeyboardVocabularyRetouch.shared.textMayHaveChanged(textDocumentProxy)
    }
}
