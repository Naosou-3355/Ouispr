// OuisprKeyboard/TextPrediction/SuggestionState.swift
// Observable state for the suggestion bar UI, bridging TextPredictionEngine to SwiftUI.
import UIKit
import OuisprCore

/// The current mode of the suggestion bar.
///
/// WHY an enum:
/// The suggestion bar displays different content depending on context:
/// - idle: empty bar (user just typed a space or field is empty)
/// - completions: showing word completions for partial input
/// - corrections: showing spell corrections for a complete misspelled word
/// The UI layer uses this to style the bar differently per mode.
enum SuggestionMode {
    case idle
    case completions
    case corrections
    case predictions      // After space: showing n-gram predicted next words
    case undoAvailable    // After autocorrect: showing undo option for previous correction
}

/// Tracks the last autocorrection so the user can undo it.
///
/// WHY:
/// Autocorrect can be wrong. iOS convention is that tapping the suggestion bar
/// after an autocorrection undoes it. We store the original + corrected word
/// and whether a space was auto-inserted, so undo can restore exact state.
struct AutocorrectState {
    let originalWord: String
    let correctedWord: String
    let insertedSpace: Bool
}

/// Observable suggestion state for SwiftUI binding.
///
/// WHY ObservableObject:
/// The suggestion bar is a SwiftUI view that needs to reactively update when
/// suggestions change. @Published properties trigger SwiftUI re-renders
/// automatically when the engine produces new suggestions.
///
/// WHY a separate class from TextPredictionEngine:
/// Separation of concerns: TextPredictionEngine is pure logic (testable without UI),
/// SuggestionState is the UI-facing adapter that holds @Published state and
/// handles UITextDocumentProxy interaction.
class SuggestionState: ObservableObject {

    /// Process-wide shared instance.
    /// Per-controller instances were being retained by SwiftUI's @ObservedObject backing
    /// store past their owning KeyboardViewController.deinit (#134). Sharing makes the
    /// leak no-op since all observers point to the same instance — only one keyboard
    /// is visible at a time.
    static let shared = SuggestionState()

    @Published var suggestions: [String] = []
    @Published var mode: SuggestionMode = .idle
    @Published var currentWord: String = ""

    /// Tracks an autocorrection that can be undone by tapping the suggestion bar.
    /// Set when autocorrect fires on space, cleared on next space or undo tap.
    @Published var pendingUndo: AutocorrectState?

    /// Where in the current document the user refused an autocorrection (#872).
    /// The bar reads it too, so it never previews a correction space will not make.
    let rejectionMemory = AutocorrectRejectionMemory()

    /// Policy derived from the host field's input traits (#200).
    /// Refreshed on the main thread by OuisprKeyboardBridge/KeyboardViewController
    /// whenever the field can have changed (appearance, text/selection change,
    /// each keystroke). Cached here because updateAsync/updatePredictions run on
    /// a background queue and cannot read UITextDocumentProxy themselves.
    var hostPolicy: HostFieldPolicy = .allowed

    /// Shared engine — heavy resources (frequency dict, trie) are process-wide singletons
    /// to avoid the per-controller leak documented in #134.
    private let engine = TextPredictionEngine.shared

    private init() {}

    /// Serial background queue for suggestion computation.
    /// WHY serial: Ensures suggestion computations don't race each other.
    /// WHY .userInitiated: Suggestions are user-facing but not blocking the touch pipeline.
    private let suggestionQueue = DispatchQueue(
        label: "com.pivi.ouispr.suggestions",
        qos: .userInitiated
    )

    /// Current in-flight suggestion work. Cancelled when a new keystroke arrives.
    /// WHY DispatchWorkItem: Thread-safe cancellation built into GCD.
    /// Without coalescing, rapid typing queues 6-10 suggestion computations per second,
    /// all running to completion. With coalescing, only the latest keystroke runs.
    private var currentSuggestionWork: DispatchWorkItem?

    /// Bumped on the main thread each time a computation starts, and by `clear()` while
    /// a completion is in flight. A result publishes only if its generation is still the
    /// current one.
    ///
    /// WHY not `isCancelled` alone: `cancel()` "does not affect the execution of a work
    /// item that has already begun" (Apple, DispatchWorkItem.cancel()), and the old guard
    /// read the *latest* work item's flag, not its own. A completion computed for
    /// « bonj » could therefore land after the field was emptied or a newer row shown.
    private var publishGeneration = 0

    /// Whether the computation in flight is the next-word one. `clear()` leaves that one
    /// alone: the space bar clears, then asks for predictions, and a whitespace context
    /// clears again while they are on their way (see `updateAsync`).
    private var inFlightIsPrediction = false

    /// Starts a new generation on the main thread and returns it.
    private func beginGeneration(prediction: Bool) -> Int {
        currentSuggestionWork?.cancel()
        publishGeneration &+= 1
        inFlightIsPrediction = prediction
        return publishGeneration
    }

    /// Whether autocorrect is enabled (reads from App Group shared preferences).
    var autocorrectEnabled: Bool {
        AppGroup.defaults.object(forKey: SharedKeys.autocorrectEnabled) as? Bool ?? true
    }

    /// The completions row, with the emoji for the typed word in its last slot when
    /// there is one (« pizza » → 🍕), as Apple's bar does (1.2). Nil for an empty row.
    /// A tap on it replaces the word with the emoji, like any completion.
    static func completionsRow(_ completions: [String], typedWord: String) -> [String]? {
        let language = AppGroup.defaults.string(forKey: SharedKeys.language) ?? "fr"
        if language == "fr", let emoji = EmojiSearchFR.predictedEmoji(forWord: typedWord) {
            return Array(completions.prefix(2)) + [emoji]
        }
        return completions.isEmpty ? nil : completions
    }

    /// Async suggestion update: takes pre-read context string (read on main thread),
    /// then dispatches computation to background. Cancels previous in-flight work.
    ///
    /// Called on every keystroke. The bar previews what the space bar will do: when a
    /// correction is due it shows [typed | **correction** | alternative], the standard
    /// mobile layout; otherwise completions. The context is read on the main thread by
    /// the caller, and the engine lookups run on the suggestion queue.
    func updateAsync(context: String?) {
        // Host field traits gate (#200): reads the cached policy — this method
        // dispatches to a background queue and cannot touch the proxy itself.
        guard hostPolicy.suggestionsAllowed else {
            clear()
            return
        }

        guard let context = context, !context.isEmpty else {
            clear()
            return
        }

        // If text ends with whitespace, no partial word to complete.
        // BUT don't clear if we're showing predictions — handleSpace() already
        // triggered updatePredictions(), and clearing here would race with the
        // async prediction result. Predictions are the correct state after space.
        if let lastChar = context.last, lastChar.isWhitespace || lastChar.isNewline {
            if mode != .predictions && mode != .undoAvailable {
                clear()
            }
            return
        }

        // Cancel previous in-flight computation
        let generation = beginGeneration(prediction: false)

        // Read on the main thread, like the context: the memory is not thread-safe.
        let previewsCorrection = rejectionMemory.previewsCorrection(context: context)

        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }

            let partial = self.extractLastWord(from: context)
            guard !partial.isEmpty else {
                DispatchQueue.main.async {
                    guard generation == self.publishGeneration else { return }
                    self.clear()
                }
                return
            }

            // Guard: skip spell correction for tokens containing digits (#74)
            // Same for URLs, e-mail addresses and paths: no correction to offer.
            let containsDigit = partial.unicodeScalars.contains {
                CharacterSet.decimalDigits.contains($0)
            } || LinkLikeToken.isAtCursor(context: context)
            if containsDigit {
                let completions = self.engine.suggestions(for: partial)
                DispatchQueue.main.async { [weak self] in
                    guard let self = self, generation == self.publishGeneration else { return }
                    self.currentWord = partial
                    self.suggestions = completions.isEmpty ? [] : completions
                    self.mode = completions.isEmpty ? .idle : .completions
                }
                return
            }

            // Extract previous word for n-gram context boosting
            let previousWord = self.extractPreviousWord(from: context, currentWord: partial)
            let beforePrevious = Self.wordBeforePrevious(in: context)

            // Check spell correction first (mirrors what handleSpace will do)
            let spellResult: (correction: String, alternatives: [String])?
            if self.autocorrectEnabled, previewsCorrection {
                spellResult = self.engine.spellCheck(
                    partial,
                    previousWord: previousWord,
                    isAtSentenceStart: ProperNounGuard.isAtSentenceStart(context: context, word: partial),
                    beforePrevious: beforePrevious
                )
            } else {
                spellResult = nil
            }

            // Compute completions as fallback
            let completions = self.engine.suggestions(for: partial)

            // Snapshot the learned set here rather than in the main-thread block
            // below: it is the same background queue `suggestions(for:)` already
            // reads it on, and the corrections row must be built from the same
            // view of the dictionary the completions were.
            let learnedWords = UserDictionary.shared.learnedWordsByLastUsed

            // Publish on main thread (required for @Published)
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                // Publish only the latest computation's result.
                guard generation == self.publishGeneration else { return }

                self.currentWord = partial

                // Undo available: show original word as first slot, fill remaining with completions
                if let undo = self.pendingUndo {
                    var undoSuggestions = [undo.originalWord]
                    undoSuggestions.append(contentsOf: completions.prefix(2))
                    self.suggestions = undoSuggestions
                    self.mode = .undoAvailable
                } else if let result = spellResult,
                   self.isVisibleCorrection(result.correction, of: partial) {
                    // Spell correction (standard mobile layout), third slot to a
                    // learned word when one extends the typed prefix (#346).
                    // Same function as the sync path so the two agree.
                    self.suggestions = LearnedWordCompletions.correctionsRow(
                        typedWord: partial,
                        correction: result.correction,
                        alternative: result.alternatives.first,
                        learnedWords: learnedWords
                    )
                    self.mode = .corrections
                } else if let row = Self.completionsRow(completions, typedWord: partial) {
                    self.suggestions = row
                    self.mode = .completions
                } else {
                    self.suggestions = []
                    self.mode = .idle
                }
            }
        }

        currentSuggestionWork = work
        suggestionQueue.async(execute: work)
    }

    /// Delegates spell-checking to the engine.
    /// Returns the best correction and alternatives for a misspelled word, or nil if correct.
    func performSpellCheck(_ word: String) -> (correction: String, alternatives: [String])? {
        return engine.spellCheck(word)
    }

    /// Spell check with optional previous word context for n-gram boosting.
    /// When previousWord is provided, correction candidates are reranked by bigram frequency.
    /// isAtSentenceStart drives the proper-noun guard (#199); defaults to true
    /// (conservative — corrections stay enabled for callers without position info).
    func performSpellCheck(
        _ word: String,
        previousWord: String?,
        isAtSentenceStart: Bool = true,
        beforePrevious: String? = nil,
        committedByPunctuation: Bool = false
    ) -> (correction: String, alternatives: [String])? {
        return engine.spellCheck(
            word, previousWord: previousWord, isAtSentenceStart: isAtSentenceStart,
            beforePrevious: beforePrevious, committedByPunctuation: committedByPunctuation
        )
    }

    /// Reads the contacts + text replacements lexicon (#873) and hands it to the
    /// engine. `requestSupplementaryLexicon` needs neither Contacts permission nor
    /// Full Access.
    ///
    /// Also re-reads the user's vocabulary terms (lot 1.10), the other list of words
    /// the user owns: never autocorrected, offered as completions, and what the
    /// « Ajouter au vocabulaire » pill checks against.
    func refreshSupplementaryLexicon(from controller: UIInputViewController) {
        // Called from `viewWillAppear`, on the main thread.
        MainActor.assumeIsolated { KeyboardVocabularyState.shared.refreshVocabulary() }
        controller.requestSupplementaryLexicon { [engine] lexicon in
            let entries = lexicon.entries.map { (userInput: $0.userInput, documentText: $0.documentText) }
            let supplementary = SupplementaryLexicon(entries: entries)
            #if DEBUG
            AutocorrectDebugLog.note(
                "lexicon loaded: \(supplementary.shortcutCount) shortcuts, \(supplementary.wordCount) words"
            )
            #endif
            engine.setSupplementaryLexicon(supplementary)
        }
    }

    /// Whether the bar previews `correction` for `word`. A casing-only change is
    /// shown for a lexicon word alone (#873), as the space bar applies it there.
    private func isVisibleCorrection(_ correction: String, of word: String) -> Bool {
        correction != word
            && (correction.lowercased() != word.lowercased() || isInSupplementaryLexicon(word))
    }

    /// Whether the lexicon decides `word` (#873). The space handler asks so it
    /// can apply a casing-only replacement (`zofiak` -> "Zofiak").
    func isInSupplementaryLexicon(_ word: String) -> Bool {
        engine.lexiconDecision(for: word) != nil
    }

    /// Resets the suggestion state to idle.
    func clear() {
        // A completion still being computed belongs to the text that was just cleared.
        if !inFlightIsPrediction {
            currentSuggestionWork?.cancel()
            publishGeneration &+= 1
        }
        publish(suggestions: [], mode: .idle, currentWord: "")
    }

    /// Assigns only what changed. WHY: every `@Published` assignment fires
    /// `objectWillChange`, equal value or not, and `KeyboardRootView` observes this
    /// object, so a redundant assignment re-evaluates the whole SwiftUI root, toolbar
    /// included. `clear()` runs on most keystrokes in a field without suggestions.
    private func publish(suggestions newSuggestions: [String], mode newMode: SuggestionMode, currentWord newWord: String) {
        if suggestions != newSuggestions { suggestions = newSuggestions }
        if mode != newMode { mode = newMode }
        if currentWord != newWord { currentWord = newWord }
    }

    /// Updates the prediction engine's language.
    func setLanguage(_ lang: String) {
        engine.setLanguage(lang)
    }

    /// Whether the active language's dictionary does not know this word (#287).
    /// The word-boundary learning site asks before recording anything.
    /// The language the engine corrects in (« fr »).
    var languageCode: String { engine.languageCode }

    func isUnknownToDictionary(_ word: String) -> Bool {
        engine.isUnknownToDictionary(word)
    }

    /// Attempts the user dictionary's one-shot prune (#287). Call from a moment
    /// with a dictionary already mounted and no load pending — see the engine.
    func pruneUserDictionaryIfPossible(trigger: String) {
        engine.pruneUserDictionaryIfPossible(trigger: trigger)
    }

    // MARK: - N-gram Predictions

    /// Updates suggestion bar with n-gram predicted next words.
    /// Called after space insertion (handleSpace) and after prediction tap (chaining).
    ///
    /// WHY a separate method from update/updateAsync:
    /// Predictions use a different data path: instead of extracting the current partial
    /// word and running spell check, we extract the last 1-2 complete words and query
    /// the n-gram engine. The result is displayed in .predictions mode, not .corrections.
    func updatePredictions(context: String?) {
        // Host field traits gate (#200): no next-word predictions in search/URL fields.
        guard hostPolicy.suggestionsAllowed else {
            clear()
            return
        }

        guard let context = context, !context.isEmpty else {
            clear()
            return
        }

        // Cancel any in-flight completion work
        let generation = beginGeneration(prediction: true)

        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }

            // Extract last 1-2 complete words from context
            let words = self.extractLastWords(from: context, count: 2)
            guard !words.isEmpty else {
                DispatchQueue.main.async {
                    guard generation == self.publishGeneration else { return }
                    self.clear()
                }
                return
            }

            let predictions = self.engine.predictNextWords(after: words)

            DispatchQueue.main.async { [weak self] in
                guard let self = self, generation == self.publishGeneration else { return }

                if let undo = self.pendingUndo {
                    var undoSuggestions = [undo.originalWord]
                    undoSuggestions.append(contentsOf: predictions.prefix(2))
                    self.suggestions = undoSuggestions
                    self.mode = .undoAvailable
                } else if predictions.isEmpty {
                    self.suggestions = []
                    self.mode = .idle
                } else {
                    self.suggestions = Array(predictions.prefix(3))
                    self.mode = .predictions
                }
            }
        }

        currentSuggestionWork = work
        suggestionQueue.async(execute: work)
    }

    /// Extracts the last N complete words from text context.
    /// Used for n-gram context: "Je suis en " -> ["suis", "en"]
    ///
    /// WHY not reuse extractLastWord: that returns the partial word being typed
    /// (before cursor, no trailing space). For predictions, we need the complete
    /// words before the space -- the n-gram engine looks up what comes AFTER these words.
    private func extractLastWords(from text: String, count: Int) -> [String] {
        var words: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .byWords) { substring, _, _, _ in
            if let word = substring {
                words.append(word)
            }
        }
        let start = max(0, words.count - count)
        return Array(words[start...])
    }

    // MARK: - Private

    /// Extract the word before the current partial word in the text context.
    /// "Je sui" with currentWord "sui" returns "Je".
    /// "J'ai un prblm" with currentWord "prblm" returns "un".
    ///
    /// WHY not just split on spaces: Swift's enumerateSubstrings handles
    /// Unicode word boundaries correctly (apostrophes, hyphens, etc.).
    /// The third word from the end of `text` (« il » in « il ne peu »), for the
    /// context rules that look two words back.
    static func wordBeforePrevious(in text: String) -> String? {
        // The tail only: this runs at every keystroke. A word cut by its start is dropped.
        let tail = text.suffix(96)
        var words: [(word: String, start: String.Index)] = []
        text.enumerateSubstrings(in: tail.startIndex..., options: .byWords) { substring, range, _, _ in
            if let word = substring { words.append((word, range.lowerBound)) }
            if words.count > 3 { words.removeFirst() }
        }
        if tail.startIndex != text.startIndex, words.count == 3, words[0].start == tail.startIndex { return nil }
        return words.count >= 3 ? words[words.count - 3].word : nil
    }

    private func extractPreviousWord(from text: String, currentWord: String) -> String? {
        var words: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .byWords) { substring, _, _, _ in
            if let word = substring {
                words.append(word)
            }
        }
        // The last word should be currentWord; the one before it is previousWord
        guard words.count >= 2, words.last?.lowercased() == currentWord.lowercased() else {
            return nil
        }
        return words[words.count - 2]
    }

    /// Extracts the last word from a text context string.
    ///
    /// WHY manual extraction:
    /// We use Swift's built-in word boundary detection via enumerateSubstrings
    /// to correctly handle Unicode, apostrophes in French (l'homme), and
    /// other edge cases. This is more reliable than splitting on spaces.
    private func extractLastWord(from text: String) -> String {
        var lastWord = ""
        text.enumerateSubstrings(in: text.startIndex..., options: .byWords) { substring, _, _, _ in
            if let word = substring {
                lastWord = word
            }
        }
        return lastWord
    }
}
