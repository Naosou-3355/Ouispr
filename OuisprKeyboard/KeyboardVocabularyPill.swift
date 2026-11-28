// OuisprKeyboard/KeyboardVocabularyPill.swift
// « Ajouter au vocabulaire + » for the word selected in the host app (lot 1.10).
import Foundation
import UIKit
import OuisprCore

/// The toolbar's vocabulary pill, and the keyboard's copy of the vocabulary.
///
/// ### What it does
///
/// When the user selects a word in any app, the centre slot offers « Ajouter au
/// vocabulaire + ». A tap drops a request in `VocabularyKeyboardInbox` (the keyboard
/// never writes `vocabulary.json`; OuisprApp does, when it next comes forward), the
/// pill turns into « Ajouté ✓ » for 1.5 s with a light haptic, and a tap on it takes
/// the request back.
///
/// ### Why its own object and not more `KeyboardState`
///
/// `KeyboardState` is the dictation's state, shared with OuisprApp's lifecycle and
/// edited by every dictation change; this is a text feature with its own short
/// lifecycle. `KeyboardVoiceNoteState` is the same arrangement for the same reason.
///
/// ### Cost per keystroke
///
/// The hooks are `textDidChange` and `selectionDidChange`, which fire on every
/// keystroke. With no selection — every keystroke — the work is reading
/// `selectedText` and finding it empty. The vocabulary itself is read from disk only
/// when the keyboard appears and after a tap on the pill, never per selection.
@MainActor
final class KeyboardVocabularyState: ObservableObject {

    static let shared = KeyboardVocabularyState()

    /// What the pill shows, or nil for no pill.
    @Published private(set) var pill: ToolbarCentreSlot.VocabularyPill?

    /// How long « Ajouté ✓ » stays before the pill leaves.
    static let addedDuration: TimeInterval = 1.5

    /// Every term the keyboard treats as stored: the file plus the pending adds, minus
    /// the pending undos. Lowercased lookups go through `VocabularySelectionCandidate`.
    private var knownTerms: [String] = []

    /// The selection the current pill was computed for, so a repeated callback for
    /// the same selection does nothing.
    private var lastSelection: String?

    /// The add that « Ajouté ✓ » would undo.
    private var lastRequest: VocabularyKeyboardRequest?

    /// Ends the « Ajouté ✓ » state.
    private var addedTimer: Timer?

    /// Whether the user may use the vocabulary at all, read when the keyboard appears.
    private var isEntitled = false

    private var inbox: VocabularyKeyboardInbox? {
        guard KeyboardState.shared.controller?.hasFullAccess == true else { return nil }
        return .appGroup
    }

    private init() {}

    // MARK: - Vocabulary

    /// Re-read the vocabulary and hand its terms to autocorrect. Called when the
    /// keyboard appears and after every add or undo from the pill.
    func refreshVocabulary() {
        isEntitled = VocabularyAvailability.isEntitled
        let entries = isEntitled ? CustomVocabulary.currentEntries() : []
        // Every stored term, switched off or not, so the pill never offers a duplicate
        // the store would refuse; only the enabled ones reach autocorrect.
        knownTerms = entries.map(\.term)
        TextPredictionEngine.shared.setVocabularyTerms(entries.filter(\.isEnabled).map(\.term))
    }

    // MARK: - Selection

    /// The host's selection may have changed. Cheap when nothing is selected.
    ///
    /// - Parameter isSecure: the field's `isSecureTextEntry`. A password is never
    ///   read into the vocabulary.
    func selectionChanged(_ selection: String?, isSecure: Bool) {
        let selection = (selection?.isEmpty ?? true) ? nil : selection
        guard selection != lastSelection else { return }
        lastSelection = selection
        // « Ajouté ✓ » belongs to the word it was tapped on: a new selection ends it.
        endAddedState()
        guard let selection, isEntitled, inbox != nil else {
            pill = nil
            return
        }
        guard knownTerms.count < VocabularyStore.maxEntries else {
            pill = nil
            return
        }
        pill = VocabularySelectionCandidate
            .term(fromSelection: selection, isSecure: isSecure, existingTerms: knownTerms)
            .map { .offer(term: $0) }
    }

    // MARK: - Taps

    /// « Ajouter au vocabulaire + ».
    func addTapped() {
        guard case .offer(let term) = pill, let inbox, let request = inbox.add(term: term) else {
            HapticFeedback.actionRefused()
            return
        }
        lastRequest = request
        HapticFeedback.vocabularyTermAdded()
        refreshVocabulary()
        pill = .added(term: term)
        addedTimer?.invalidate()
        addedTimer = Timer.scheduledTimer(withTimeInterval: Self.addedDuration, repeats: false) { _ in
            MainActor.assumeIsolated { KeyboardVocabularyState.shared.addedTimerFired() }
        }
    }

    /// « Ajouté ✓ »: take the add back, and offer the word again.
    func addedTapped() {
        guard case .added(let term) = pill, let inbox, let request = lastRequest else { return }
        inbox.undo(request)
        lastRequest = nil
        addedTimer?.invalidate()
        addedTimer = nil
        HapticFeedback.keyTapped()
        refreshVocabulary()
        pill = .offer(term: term)
    }

    private func addedTimerFired() {
        addedTimer = nil
        guard case .added = pill else { return }
        lastRequest = nil
        // The word is in the vocabulary now, so the same selection offers nothing.
        pill = nil
    }

    private func endAddedState() {
        guard case .added = pill else { return }
        addedTimer?.invalidate()
        addedTimer = nil
        lastRequest = nil
    }
}

extension KeyboardViewController {

    /// Re-read the host field's traits (#200), then let the « Ajouter au vocabulaire
    /// + » pill follow the selection (lot 1.10). What `textDidChange` and
    /// `selectionDidChange` call: one read of `selectedText` per callback, nothing
    /// else without a selection. Both hooks, because a host reports a selection made
    /// by a drag as a selection change and one made by « Tout sélectionner »
    /// sometimes as a text one.
    ///
    /// Here rather than in the controller's body, which is at its length limit.
    func refreshHostPolicyAndVocabularySelection() {
        bridge?.refreshHostPolicy()
        KeyboardVocabularyState.shared.selectionChanged(
            textDocumentProxy.selectedText,
            isSecure: textDocumentProxy.isSecureTextEntry ?? false
        )
        // A dictation being watched for a corrected word (lot 1.11).
        refreshVocabularyRetouch()
    }
}
