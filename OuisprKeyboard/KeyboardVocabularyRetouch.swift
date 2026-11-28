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
/// the keyboard dismissed — `documentIdentifier`), when the field no longer holds the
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
/// one read of the context around the caret and a word alignment bounded by
/// `VocabularyRetouchDetector.maximumDictationWords`; the file is rewritten only when
/// the set of observations changes.
@MainActor
final class KeyboardVocabularyRetouch {

    static let shared = KeyboardVocabularyRetouch()

    /// How long after an insertion a correction still counts.
    static let windowDuration: TimeInterval = 60

    private struct Window {
        let dictated: String
        let dictationKey: String
        let documentID: String?
        let deadline: Date
        var reported: [VocabularyLearningObservation]
        /// Whether the field has been seen holding the dictation. Until then a field
        /// that does not hold it proves nothing: the host's context can lag one turn
        /// behind the insertion (see `armDictationUndo`).
        var confirmed: Bool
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
              VocabularyLearningInbox.appGroup != nil else { return }
        window = Window(
            dictated: dictated,
            dictationKey: VocabularyLearningLedger.dictationKey(for: dictated),
            documentID: OuisprTextProxyIdentity.documentIdentifier(of: proxy)?.uuidString,
            deadline: Date().addingTimeInterval(Self.windowDuration),
            reported: [],
            confirmed: false
        )
    }

    /// The host's text or caret may have changed. Bails out at once with no window.
    func textMayHaveChanged(_ proxy: UITextDocumentProxy) {
        guard var current = window else { return }
        guard Date() < current.deadline,
              OuisprTextProxyIdentity.documentIdentifier(of: proxy)?.uuidString == current.documentID else {
            window = nil
            return
        }
        guard let found = VocabularyRetouchDetector.observations(
            dictated: current.dictated,
            dictationKey: current.dictationKey,
            before: proxy.documentContextBeforeInput,
            after: proxy.documentContextAfterInput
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
