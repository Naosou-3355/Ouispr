// OuisprApp/Views/VocabularySuggestionDictionary.swift
// What counts as an ordinary word for the vocabulary suggestions (#512 trial).
import UIKit
import OuisprCore

/// The `isKnownWord` predicate `VocabularySuggestionMiner` is built with.
///
/// ### Why `UITextChecker`
///
/// The keyboard's tries ship inside the extension and need its C++ engine to read.
/// The app process has the system spell checker, which covers every language Ouispr
/// ships and is already the keyboard's completion source.
///
/// ### Which languages
///
/// The languages the History was dictated in, the active one, and English always.
/// English because a French or German speaker dictates English technical words
/// (`meeting`, `build`) that are not misrecognitions. Not every language Ouispr
/// ships: a German dictionary would accept a garbled French word that happens to be
/// German, and every word it accepts is a suggestion lost.
///
/// ### Words the user typed
///
/// A word the keyboard learned (`UserDictionary`) is one the user wrote themselves
/// twice: its spelling is theirs, so seeing it in a dictation is not a mistake. It
/// never surfaces as an unknown word; the paired path uses it as the correct spelling
/// instead (`VocabularySuggestionMiner.pairedSuggestions`).
@MainActor
struct VocabularySuggestionDictionary {

    private let checker = UITextChecker()
    private let checkerLanguages: [String]

    init(records: [TranscriptionRecord]) {
        var languages: Set<SupportedLanguage> = [.english, .active]
        for record in records {
            if let language = record.supportedLanguage {
                languages.insert(language)
            } else if record.language == TranscriptionRecord.autoDetectedCode {
                // Auto-detect gives no single language: every one Ouispr ships may
                // have been spoken.
                languages.formUnion(SupportedLanguage.allCases)
            }
        }
        let available = UITextChecker.availableLanguages
        checkerLanguages = languages
            .sorted { $0.rawValue < $1.rawValue }
            .compactMap { language in available.first { $0.hasPrefix(language.rawValue) } }
    }

    /// Known as written or in lowercase (a capital at the start of a sentence is not
    /// part of the word), in any of the languages, or learned by the keyboard.
    func isKnown(_ word: String) -> Bool {
        if UserDictionary.shared.isLearned(word) { return true }
        let candidates = word == word.lowercased() ? [word] : [word, word.lowercased()]
        for candidate in candidates {
            let range = NSRange(location: 0, length: (candidate as NSString).length)
            for language in checkerLanguages {
                let misspelled = checker.rangeOfMisspelledWord(
                    in: candidate, range: range, startingAt: 0, wrap: false, language: language
                )
                if misspelled.location == NSNotFound { return true }
            }
        }
        return false
    }
}

/// `VocabularySuggestionDictionary.isKnown` callable from any thread, for the analysis
/// that now runs off the main actor (#512, 2.1 s main-thread freeze on device).
///
/// `UITextChecker` is UIKit, so each verdict is still asked on the main thread, once
/// per distinct word (a few hundred per analysis), and remembered. The main thread
/// gets short separate slices instead of the whole analysis.
final class KnownWordVerdicts: @unchecked Sendable {

    private let dictionary: VocabularySuggestionDictionary
    private let lock = NSLock()
    private var verdicts: [String: Bool] = [:]

    @MainActor
    init(records: [TranscriptionRecord]) {
        dictionary = VocabularySuggestionDictionary(records: records)
    }

    func isKnown(_ word: String) -> Bool {
        lock.lock()
        let remembered = verdicts[word]
        lock.unlock()
        if let remembered { return remembered }
        let verdict: Bool
        if Thread.isMainThread {
            verdict = MainActor.assumeIsolated { dictionary.isKnown(word) }
        } else {
            // Never called while the main thread waits on the analysis: the view
            // awaits it, which leaves the main thread free to run this.
            verdict = DispatchQueue.main.sync { MainActor.assumeIsolated { dictionary.isKnown(word) } }
        }
        lock.lock()
        verdicts[word] = verdict
        lock.unlock()
        return verdict
    }
}

/// The `isKnownWord` the dictation's vocabulary pass asks before its fuzzy step
/// rewrites a word into a term (lot 1.10, `VocabularyFuzzyMatcher`).
///
/// The same dictionary as the suggestions, with the languages a dictation can be in
/// right now: the active one and English (see `VocabularySuggestionDictionary` for why
/// English always). A dictation is transcribed on the main actor
/// (`DictationCoordinator`), which is where `UITextChecker` must be asked. Asked from
/// any other thread, it answers "known", which leaves the word alone.
enum DictationKnownWords {

    @MainActor
    static func install() {
        CustomVocabulary.isKnownWord = { word in
            guard Thread.isMainThread else { return true }
            return MainActor.assumeIsolated {
                VocabularySuggestionDictionary(records: []).isKnown(word)
            }
        }
    }
}
