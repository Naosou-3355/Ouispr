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
/// 5. **Never a dictionary word on the engine's side.** `VocabularyReplacer` applies a
///    variant everywhere, whatever the words around it, so learning `cloud` → `Claude`
///    would turn every later « cloud computing » into « Claude computing », and `ces` →
///    `ses` would rewrite a correct word in every sentence. A pair whose source holds
///    a known word, in any of the checked languages, is refused whatever its target.
///    Such pairs are left to a future feature that applies a variant only next to its
///    `contextWords`, or to the user adding the variant by hand.
/// 6. **Not two proper nouns.** A source capitalized like a name (`Martin`) corrected
///    to another name (`Martine`) is two people, not a misspelling: refused. An
///    all-capitals source (`OUISPER`) is not read as a name.
/// 7. **A case change only for a word the dictionary does not know.** `ouispr` →
///    `Ouispr` is the commonest mangling of a name and is learned; `bonjour` →
///    `Bonjour`, a capital at the start of a sentence, is not (rule 5).
///
/// `isKnownWord` is nil when the caller has no dictionary to ask: rules 5 and 7 then
/// pass, and OuisprApp applies the whole filter again, with its dictionary, before
/// counting anything (`VocabularyLearner`).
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

        // Rule 5: an ordinary word on the engine's side is never learned silently.
        if let isKnownWord, pieces(source).contains(where: { isKnownWord($0.lowercased()) }) {
            return false
        }

        // Rule 7: a case-only change whose source the dictionary does not know.
        if sourceLetters.lowercased() == targetLetters.lowercased() { return true }

        // Rule 6: two proper nouns.
        if looksLikeAName(source), looksLikeAName(target) { return false }

        return SpellingSimilarity.spanScore(source, canonical: target, wordCount: sourceWords.count) != nil
    }

    /// The first of a span's alternatives the filter accepts, if any.
    public static func firstAccepted(_ span: VocabularyLearningAlignment.Span,
                                     isKnownWord: ((String) -> Bool)?) -> VocabularyLearningAlignment.Substitution? {
        span.alternatives.first { accepts($0, isKnownWord: isKnownWord) }
    }

    // MARK: - Rules

    /// Capitalized like a name: a capital first letter and a lowercase letter after it.
    /// `Martin` is, `OUISPER` and `ouisper` are not.
    private static func looksLikeAName(_ text: String) -> Bool {
        guard let first = text.first(where: \.isLetter), first.isUppercase else { return false }
        return text.contains(where: \.isLowercase)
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
