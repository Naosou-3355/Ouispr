// OuisprKeyboard/KeyboardVocabularyPill.swift
// The selection strip: « Mémoriser » for a selected word (lot 1.10), and keep / correct /
// memorize when the spell checker would correct it (lot 1.0).
import Foundation
import UIKit
import OuisprCore

/// The toolbar's vocabulary pill, and the keyboard's copy of the vocabulary.
///
/// ### What it does
///
/// When the user selects a word in any app, the centre slot offers « Mémoriser ». When
/// the selection is one word the spell checker would correct, it shows three cells
/// instead: « mot » keeps it, the correction in bold replaces it (« ↺ mot » then takes
/// it back for a moment), « Mémoriser » adds it to the vocabulary. A tap on Mémoriser drops a request in `VocabularyKeyboardInbox` (the keyboard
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

    /// How long « Mémorisé ✓ » stays before the pill leaves.
    static let addedDuration: TimeInterval = 1.5

    /// How long « ↺ mot » stays after a correction, to take it back.
    static let correctedDuration: TimeInterval = 2.5

    /// Every term the keyboard treats as stored: the file plus the pending adds, minus
    /// the pending undos. Lowercased lookups go through `VocabularySelectionCandidate`.
    private var knownTerms: [String] = []

    /// The selection the current pill was computed for, so a repeated callback for
    /// the same selection does nothing.
    private var lastSelection: String?

    /// The add that « Ajouté ✓ » would undo.
    private var lastRequest: VocabularyKeyboardRequest?

    /// The selection a keystroke dismissed the pill for (`keystrokeTyped`), ignored if
    /// the host keeps reporting it.
    private var dismissedSelection: String?

    /// Ends the « Mémorisé ✓ » state.
    private var addedTimer: Timer?

    /// Ends the « ↺ mot » state after a correction.
    private var correctedTimer: Timer?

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
    /// - Parameters:
    ///   - isSecure: the field's `isSecureTextEntry`. A password is never read into
    ///     the vocabulary.
    ///   - before: the host's text before the selection, and `after` after it: a word
    ///     inside a link gets no correction strip.
    ///   - isAddressField: the field's keyboard type is for a URL or an e-mail address.
    func selectionChanged(_ selection: String?, isSecure: Bool,
                          before: String? = nil, after: String? = nil, isAddressField: Bool = false) {
        let selection = (selection?.isEmpty ?? true) ? nil : selection
        // A correction consumes the selection it replaced; its « ↺ » outlives it.
        if selection == nil, case .corrected = pill {
            lastSelection = nil
            return
        }
        // A host still reporting the selection typing replaced: not a new selection.
        if let dismissedSelection {
            if selection == dismissedSelection { return }
            self.dismissedSelection = nil
        }
        guard selection != lastSelection else { return }
        lastSelection = selection
        // « Mémorisé ✓ » and « ↺ » belong to the word they were tapped on: a new
        // selection ends them.
        endAddedState()
        endCorrectedState()
        guard let selection, isEntitled, inbox != nil else {
            pill = nil
            return
        }
        guard knownTerms.count < VocabularyStore.maxEntries,
              let term = VocabularySelectionCandidate
                .term(fromSelection: selection, isSecure: isSecure, existingTerms: knownTerms)
        else {
            pill = nil
            return
        }
        // WHY isAtSentenceStart false: a selection sits anywhere in a sentence, and a
        // checker told it starts one would propose a capital the text does not need.
        if let correction = SelectionCorrection.proposal(
            for: term, selection: selection, before: before, after: after, isAddressField: isAddressField, spellCheck: {
            TextPredictionEngine.shared.spellCheck($0, isAtSentenceStart: false)?.correction
        }) {
            pill = .correction(term: term, correction: correction)
        } else {
            pill = .offer(term: term)
        }
    }

    /// The user typed a key. Ends an offer made for a selection, which typing has just
    /// replaced or collapsed.
    ///
    /// WHY here and not only from the host's callbacks: a host reports selection and
    /// text changes as it pleases. Instagram left a stale selection behind an undone
    /// autocorrection, and the pill — ranked before the suggestions — then hid them for
    /// a whole sentence (retour 8 d'Alex, 30 nov. 2026). The next real selection still
    /// brings the pill back through `selectionChanged`.
    func keystrokeTyped() {
        switch pill {
        case .offer, .correction:
            pill = nil
            dismissedSelection = lastSelection
            lastSelection = nil
        default:
            break
        }
    }

    // MARK: - Taps

    /// « Mémoriser », alone or as the strip's right cell.
    func addTapped() {
        let term: String
        var correction: String?
        switch pill {
        case .offer(let value): term = value
        case .correction(let value, let proposed): term = value; correction = proposed
        default:
            HapticFeedback.actionRefused()
            return
        }
        guard let inbox, let request = inbox.add(term: term) else {
            HapticFeedback.actionRefused()
            return
        }
        lastRequest = request
        HapticFeedback.vocabularyTermAdded()
        refreshVocabulary()
        if let correction {
            pill = .correctionMemorized(term: term, correction: correction)
        } else {
            pill = .added(term: term)
        }
        addedTimer?.invalidate()
        addedTimer = Timer.scheduledTimer(withTimeInterval: Self.addedDuration, repeats: false) { _ in
            MainActor.assumeIsolated { KeyboardVocabularyState.shared.addedTimerFired() }
        }
    }

    /// « Mémorisé ✓ »: take the add back, and offer the word again.
    func addedTapped() {
        guard let inbox, let request = lastRequest else { return }
        let restored: ToolbarCentreSlot.VocabularyPill
        switch pill {
        case .added(let term): restored = .offer(term: term)
        case .correctionMemorized(let term, let correction): restored = .correction(term: term, correction: correction)
        default: return
        }
        inbox.undo(request)
        lastRequest = nil
        addedTimer?.invalidate()
        addedTimer = nil
        HapticFeedback.keyTapped()
        refreshVocabulary()
        pill = restored
    }

    /// « mot », the strip's left cell: keep the word as it is. The text is not
    /// touched; the strip leaves, and the same selection does not bring it back.
    func keepTapped() {
        guard pill?.isCorrectionStrip == true else { return }
        endAddedState()
        HapticFeedback.keyTapped()
        pill = nil
    }

    /// The correction, the strip's centre cell: replace the selected word.
    ///
    /// WHY the selection is read again first: the strip is offered only when the
    /// selection is the term itself, and the host may have moved it since.
    ///
    /// WHY a memorized term is taken back: « Mémoriser » then the correction means the
    /// word was a typo after all; keeping it in the vocabulary would protect the typo,
    /// with no « Mémorisé ✓ » left to undo it.
    func correctTapped() {
        let term: String, correction: String
        switch pill {
        case .correction(let value, let proposed), .correctionMemorized(let value, let proposed):
            term = value; correction = proposed
        default: return
        }
        guard let proxy = KeyboardState.shared.controller?.textDocumentProxy,
              proxy.selectedText == term else {
            HapticFeedback.actionRefused()
            return
        }
        if case .correctionMemorized = pill, let inbox, let request = lastRequest {
            inbox.undo(request)
            refreshVocabulary()
        }
        endAddedState()
        proxy.insertText(correction)
        HapticFeedback.autocorrectApplied()
        pill = .corrected(original: term, correction: correction)
        correctedTimer?.invalidate()
        correctedTimer = Timer.scheduledTimer(withTimeInterval: Self.correctedDuration, repeats: false) { _ in
            MainActor.assumeIsolated { KeyboardVocabularyState.shared.correctedTimerFired() }
        }
    }

    /// « ↺ mot »: put the original word back, if the correction is still right
    /// before the cursor.
    func correctedTapped() {
        guard case .corrected(let original, let correction) = pill else { return }
        endCorrectedState()
        pill = nil
        guard let proxy = KeyboardState.shared.controller?.textDocumentProxy,
              (proxy.documentContextBeforeInput ?? "").hasSuffix(correction) else {
            HapticFeedback.actionRefused()
            return
        }
        for _ in correction { proxy.deleteBackward() }
        proxy.insertText(original)
        HapticFeedback.keyTapped()
    }

    private func addedTimerFired() {
        addedTimer = nil
        switch pill {
        case .added, .correctionMemorized: break
        default: return
        }
        lastRequest = nil
        // The word is in the vocabulary now, so the same selection offers nothing.
        pill = nil
    }

    private func correctedTimerFired() {
        correctedTimer = nil
        guard case .corrected = pill else { return }
        pill = nil
    }

    private func endAddedState() {
        switch pill {
        case .added, .correctionMemorized: break
        default: return
        }
        addedTimer?.invalidate()
        addedTimer = nil
        lastRequest = nil
    }

    private func endCorrectedState() {
        correctedTimer?.invalidate()
        correctedTimer = nil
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
        let keyboardType = textDocumentProxy.keyboardType ?? .default
        KeyboardVocabularyState.shared.selectionChanged(
            textDocumentProxy.selectedText,
            isSecure: textDocumentProxy.isSecureTextEntry ?? false,
            before: textDocumentProxy.documentContextBeforeInput,
            after: textDocumentProxy.documentContextAfterInput,
            isAddressField: keyboardType == .URL || keyboardType == .emailAddress
        )
        // A dictation being watched for a corrected word (lot 1.11).
        refreshVocabularyRetouch()
    }
}
