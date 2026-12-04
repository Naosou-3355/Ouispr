// FuzzyContraction.swift
// A typo inside a frequent French contraction typed without its apostrophe:
// "cerzit" or "cetzit" for « c'était », "jzvais" for « j'avais ».

import Foundation

/// Finds the contraction a typo most likely stands for, when the user typed it without
/// its apostrophe and with a slip in the word after it.
///
/// WHY a separate pass: the dictionary stores « était », not « c'était », and the exact
/// contraction pass (`expandContractions`) only matches a suffix typed correctly. A
/// slip in the suffix ("cetzit") left the whole word to the trie, which picked the
/// closest plain word ("ferait"). Alex hit it on 30 nov. 2026 (retour 8).
///
/// WHY a closed list of forms: allowing any prefix + any vowel-initial word turned
/// 47 of 4,164 synthetic typos of common words into wrong contractions
/// ("dpses" → « d'oses », "coivre" → « c'ouvre ») and fixed none. Limited to the forms
/// below, the same run changed nothing on those typos and still fixed Alex's cases.
public enum FuzzyContraction {

    /// French contractions common enough in messages to be worth reaching from a typo.
    public static let frenchForms: Set<String> = [
        "c'est", "c'était", "c'étaient",
        "j'ai", "j'avais", "j'étais", "j'aurais", "j'aime", "j'adore", "j'arrive",
        "j'espère", "j'imagine", "j'allais",
        "n'est", "n'était", "n'ai", "n'avais", "n'avait", "n'importe",
        "s'est", "s'était", "s'il",
        "l'ai", "l'avais", "l'avait", "l'était", "l'autre",
        "qu'il", "qu'elle", "qu'on", "qu'ils", "qu'elles",
        "d'accord", "d'autres",
        "m'a", "m'avait", "t'as", "t'es", "t'avais", "t'étais"
    ]

    /// The shortest suffix, in letters, a fuzzy lookup is attempted on. Below it the
    /// trie finds a neighbour for almost anything.
    public static let minimumSuffixLength = 4

    /// The contraction to propose for `word`, or nil.
    ///
    /// - Parameters:
    ///   - word: the typed word, without an apostrophe.
    ///   - prefixes: the language's contraction prefixes, apostrophe included ("c'", "qu'").
    ///   - forms: the contractions allowed as an answer.
    ///   - wholeWordScore: the trie's score for its own best correction of the whole
    ///     word, or nil when it has none. The contraction must beat it.
    ///   - scoredCorrection: the trie's best correction of a suffix and its score, on
    ///     the same scale as `wholeWordScore`.
    public static func candidate(
        for word: String,
        prefixes: [String],
        forms: Set<String>,
        wholeWordScore: Float?,
        scoredCorrection: (String) -> (word: String, score: Float)?
    ) -> String? {
        let lowered = word.lowercased()
        guard !lowered.contains("'"), !forms.isEmpty else { return nil }
        var best: (form: String, score: Float)?
        for prefix in prefixes {
            let letters = String(prefix.dropLast())
            guard !letters.isEmpty, lowered.hasPrefix(letters) else { continue }
            let suffix = String(lowered.dropFirst(letters.count))
            guard suffix.count >= minimumSuffixLength,
                  let corrected = scoredCorrection(suffix) else { continue }
            let form = prefix + corrected.word.lowercased()
            guard forms.contains(form) else { continue }
            if corrected.score > (wholeWordScore ?? 0), corrected.score > (best?.score ?? 0) {
                best = (form, corrected.score)
            }
        }
        guard let form = best?.form else { return nil }
        return word.first?.isUppercase == true ? form.prefix(1).uppercased() + form.dropFirst() : form
    }
}
