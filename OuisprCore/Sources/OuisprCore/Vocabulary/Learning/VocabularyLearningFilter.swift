// OuisprCore/Sources/OuisprCore/Vocabulary/Learning/VocabularyLearningFilter.swift
// Which replaced spans are a spelling worth learning, and which are anything else (lot 1.11).
import Foundation

/// Whether a substitution the user made reads as "Ouispr misspelled this word", the
/// only thing automatic learning may store.
///
/// Learning is silent, so this filter and the two-dictation threshold
/// (`VocabularyLearningLedger.requiredDictations`) are the whole of its protection.
/// Every rule resolves toward learning nothing.
///
/// 1. **One to three words on each side**, forty characters at most (the keyboard
///    pill's limits): a term, not a rewritten sentence.
/// 2. **Never an address or a number.** A link, an e-mail, a handle, a path, or any
///    digit on either side: `deux` → `2` is formatting, and a number is not a term.
/// 3. **Never punctuation alone.** `e-mail` → `email` changes no letter.
/// 4. **A spelling of the same word.** `SpellingSimilarity.spanScore`, the pair
///    generator's closeness: equal skeletons, equal phonetic keys, or a few edits
///    (`ouispeur` → `Ouispr`, `cloud code` → `Claude Code`). An unrelated word
///    (`chat` → `chien`) is a change of mind, not a misspelling.
/// 5. **Not two ordinary words.** When every word on both sides is a dictionary word
///    and the correction adds no capital, it is grammar (`ces` → `ses`) or word
///    choice, and learning it would rewrite a correct word everywhere.
/// 6. **A case change only for a proper noun.** `ouispr` → `Ouispr` is the commonest
///    mangling of a name and is learned; `bonjour` → `Bonjour`, a capital at the start
///    of a sentence, is not. A case-only change is accepted when the correction has a
///    capital inside a word (`whisperkit` → `WhisperKit`, `ios` → `iOS`) or when one of
///    its words is not a dictionary word.
///
/// `isKnownWord` is nil in the keyboard, which has no system dictionary to ask: rules 5
/// and 6 then pass, and OuisprApp applies the whole filter again, with its dictionary,
/// before counting anything (`VocabularyLearner`).
public enum VocabularyLearningFilter {

    /// Most words on either side.
    public static let maximumWords = 3

    /// Longest side, in characters. The keyboard pill's limit.
    public static let maximumLength = VocabularySelectionCandidate.maximumLength

    /// Whether `substitution` may be counted toward learning.
    public static func accepts(_ substitution: VocabularyLearningAlignment.Substitution,
                               isKnownWord: ((String) -> Bool)?) -> Bool {
        let source = substitution.source, target = substitution.target
        guard source != target else { return false }
        let sourceWords = words(source), targetWords = words(target)
        guard (1...maximumWords).contains(sourceWords.count), (1...maximumWords).contains(targetWords.count),
              source.count <= maximumLength, target.count <= maximumLength else { return false }
        guard !isAddressOrNumber(source), !isAddressOrNumber(target) else { return false }

        let sourceLetters = source.filter(\.isLetter), targetLetters = target.filter(\.isLetter)
        guard !sourceLetters.isEmpty, !targetLetters.isEmpty else { return false }
        // Rule 3: the same letters, case and accents included.
        guard sourceLetters != targetLetters else { return false }

        if sourceLetters.lowercased() == targetLetters.lowercased() {
            return acceptsCaseChange(targetWords, isKnownWord: isKnownWord)
        }

        guard SpellingSimilarity.spanScore(source, canonical: target, wordCount: sourceWords.count) != nil else {
            return false
        }
        if let isKnownWord {
            let ordinary = pieces(source).allSatisfy(isKnownWord) && pieces(target).allSatisfy(isKnownWord)
            if ordinary && !addsCapital(source: source, target: target) { return false }
        }
        return true
    }

    /// The first of a span's alternatives the filter accepts, if any.
    public static func firstAccepted(_ span: VocabularyLearningAlignment.Span,
                                     isKnownWord: ((String) -> Bool)?) -> VocabularyLearningAlignment.Substitution? {
        span.alternatives.first { accepts($0, isKnownWord: isKnownWord) }
    }

    // MARK: - Rules

    private static func acceptsCaseChange(_ targetWords: [Substring], isKnownWord: ((String) -> Bool)?) -> Bool {
        // `WhisperKit`, `iOS`, `OpenAI`: a capital after a word's first letter.
        let innerCapital = targetWords.contains { word in
            word.dropFirst().contains(where: \.isUppercase)
        }
        if innerCapital { return true }
        guard let isKnownWord else { return true }
        return targetWords.flatMap { pieces(String($0)) }.contains { !isKnownWord($0.lowercased()) }
    }

    /// A capital in the correction where the engine had none: `cloud code` →
    /// `Claude Code` names something, `ces` → `ses` does not.
    private static func addsCapital(source: String, target: String) -> Bool {
        target.filter(\.isUppercase).count > source.filter(\.isUppercase).count
    }

    private static func isAddressOrNumber(_ text: String) -> Bool {
        if text.contains(where: \.isNumber) { return true }
        if text.contains("/") || text.contains("\\") || text.contains("_") { return true }
        return VocabularySelectionCandidate.looksLikeAnAddress(text)
    }

    private static func words(_ text: String) -> [Substring] {
        text.split(whereSeparator: \.isWhitespace)
    }

    /// The dictionary words of a side: split at spaces, apostrophes and hyphens, pieces
    /// of two letters or more. `l'ouispeur` is asked as `ouispeur`.
    static func pieces(_ text: String) -> [String] {
        text.split(whereSeparator: { $0.isWhitespace || $0 == "'" || $0 == "’" || $0 == "-" })
            .map { String($0).trimmingCharacters(in: ObservedVariant.surroundingMarks) }
            .filter { $0.filter(\.isLetter).count >= 2 }
    }
}
