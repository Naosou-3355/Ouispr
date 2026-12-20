// OuisprCore/Sources/OuisprCore/History/SearchTerms.swift
// The word-by-word half of the History search: several words in any order, plurals
// and conjugations, small typos, and which words of a text to highlight.
import Foundation

/// A query split into words, each matched against the words of a transcript
/// (history search engine, step 1 of the study of 25 Nov 2026).
///
/// ### What a word of the query finds
///
/// A word of the transcript, after both are folded (`TranscriptionSearch.searchKey`):
/// - that starts with it: `fact` finds `factures`, which keeps the search live while
///   the word is being typed;
/// - that shares its stem (`FrenchStem`): `factures` finds `facture`, `appelé` finds
///   `appeler`;
/// - only in a `tolerant` pass, one typo away (two from nine letters), first letter
///   kept: `plombeir` finds `plombier`. Words under five letters get no tolerance:
///   `de` one edit from `le` would find every dictation. The first letter is kept
///   because otherwise `maison` would find `raison` and `saison`.
///
/// WHY typos only in a second pass: `TranscriptionSearch.filter` tries the strict
/// rule first and tolerates typos only when it finds nothing. A query typed right
/// must not have its results diluted by near-spellings of other words.
///
/// A transcript is found when **every** word of the query finds one of its words, in
/// any order. `TranscriptionSearch` also keeps its original rule (the folded query
/// inside the folded text), so nothing the old search found is lost.
///
/// ### Why it costs little per keystroke
///
/// A history repeats the same few thousand words. `SearchTerms` is built once per
/// query and remembers its verdict for every distinct word it has judged, so the
/// typo check (the only costly part) runs once per word of the vocabulary, not once
/// per occurrence. Not thread-safe: one instance per search pass, on one thread.
public final class SearchTerms {

    /// One word of the query, folded, with its stem.
    struct Term {
        let word: String
        let scalars: [Unicode.Scalar]
        let stem: String

        init(_ word: String) {
            self.word = word
            scalars = Array(word.unicodeScalars)
            stem = FrenchStem.stem(word)
        }

        /// Edits allowed for this term in a tolerant pass: none under five letters,
        /// one up to eight, two from nine.
        var allowedTypos: Int {
            switch scalars.count {
            case ..<5: return 0
            case ..<9: return 1
            default: return 2
            }
        }
    }

    let terms: [Term]

    /// Whether small typos are forgiven (see the type's comment).
    public let tolerant: Bool

    /// Verdicts already given, per term, keyed by the folded word of a transcript.
    private var memo: [[String: Bool]]

    /// The query's words, folded. Empty when the query holds no word (only
    /// punctuation, or nothing), in which case `matches(words:)` is false.
    public init(query: String, tolerant: Bool = false) {
        self.tolerant = tolerant
        let folded = TranscriptionSearch.needle(for: query)
        // Duplicates are dropped: "le le" asks for one word, not two.
        var seen = Set<String>()
        terms = SearchTerms.words(in: folded).compactMap { range in
            let word = String(folded[range])
            return seen.insert(word).inserted ? Term(word) : nil
        }
        memo = Array(repeating: [:], count: terms.count)
    }

    /// Whether the query has at least one word.
    public var isEmpty: Bool { terms.isEmpty }

    /// Whether every word of the query finds one of `words` (folded words of one
    /// transcript, as `foldedWords(of:)` returns them).
    public func matches(words: [String]) -> Bool {
        guard !terms.isEmpty else { return false }
        for index in terms.indices where !words.contains(where: { finds(index, $0) }) {
            return false
        }
        return true
    }

    /// Whether some word of the query finds `foldedWord`.
    public func findsAny(_ foldedWord: String) -> Bool {
        terms.indices.contains { finds($0, foldedWord) }
    }

    /// The ranges of the words of `text` that some word of the query finds, in
    /// order: what the history's rows draw in bold.
    ///
    /// Only the first `maxCharacters` are read: a row shows two lines, and a long
    /// voice note must not be scanned to its end on every keystroke.
    public func highlights(in text: String, maxCharacters: Int = .max) -> [Range<String.Index>] {
        guard !terms.isEmpty else { return [] }
        let end = text.index(text.startIndex, offsetBy: maxCharacters, limitedBy: text.endIndex) ?? text.endIndex
        return SearchTerms.words(in: text[..<end]).filter { range in
            findsAny(TranscriptionSearch.searchKey(for: String(text[range])))
        }
    }

    // MARK: - One word against one word

    private func finds(_ index: Int, _ word: String) -> Bool {
        if let known = memo[index][word] { return known }
        let verdict = SearchTerms.finds(terms[index], word, tolerant: tolerant)
        memo[index][word] = verdict
        return verdict
    }

    static func finds(_ term: Term, _ word: String, tolerant: Bool) -> Bool {
        if word.hasPrefix(term.word) { return true }
        // Stems are compared only from four letters: under that, "ne" and "né"
        // would meet on a stem nobody meant.
        // A word that starts with the term's stem only from five letters: `devis`
        // cut to `devi` must not find `devient`, `importante` cut to `important`
        // must find `important`.
        if term.stem.count >= 4 {
            if FrenchStem.stem(word) == term.stem { return true }
            if term.stem.count >= 5, word.hasPrefix(term.stem) { return true }
        }
        let allowed = term.allowedTypos
        guard tolerant, allowed > 0 else { return false }
        let other = Array(word.unicodeScalars)
        guard other.first == term.scalars.first else { return false }
        if abs(other.count - term.scalars.count) <= allowed,
           editDistance(term.scalars, other, limit: allowed) <= allowed {
            return true
        }
        // A word still being typed, with a typo in it: `plonbi` finds `plombier`.
        if other.count > term.scalars.count {
            let start = Array(other.prefix(term.scalars.count))
            return editDistance(term.scalars, start, limit: 1) <= 1
        }
        return false
    }

    /// Edits (insert, delete, substitute, swap two neighbours) between `a` and `b`,
    /// or `limit + 1` as soon as it is known to exceed `limit`.
    static func editDistance(_ a: [Unicode.Scalar], _ b: [Unicode.Scalar], limit: Int) -> Int {
        if a == b { return 0 }
        if abs(a.count - b.count) > limit { return limit + 1 }
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }

        // Optimal string alignment, three rows kept.
        var previous2 = [Int](repeating: 0, count: b.count + 1)
        var previous = Array(0...b.count)
        var current = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            current[0] = i
            var rowMinimum = current[0]
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                var value = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    value = min(value, previous2[j - 2] + 1)
                }
                current[j] = value
                rowMinimum = min(rowMinimum, value)
            }
            if rowMinimum > limit { return limit + 1 }
            (previous2, previous, current) = (previous, current, previous2)
        }
        return min(previous[b.count], limit + 1)
    }

    // MARK: - Words

    /// The ranges of the words of `text`: runs of letters and digits. An apostrophe
    /// or a hyphen ends a word, so `l'école` holds `l` and `école`, and
    /// `rendez-vous` holds `rendez` and `vous`.
    public static func words<Text: StringProtocol>(in text: Text) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var start: String.Index?
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            let isWordCharacter = character.isLetter || character.isNumber
            if isWordCharacter, start == nil {
                start = index
            } else if !isWordCharacter, let begun = start {
                ranges.append(begun..<index)
                start = nil
            }
            index = text.index(after: index)
        }
        if let begun = start { ranges.append(begun..<text.endIndex) }
        return ranges
    }

    /// The distinct words of a folded text (`TranscriptionSearch.searchKey`), in the
    /// order they first appear. What `HistoryListingCache` keeps per record.
    public static func foldedWords(of searchKey: String) -> [String] {
        var seen = Set<String>()
        return words(in: searchKey).compactMap { range in
            let word = String(searchKey[range])
            return seen.insert(word).inserted ? word : nil
        }
    }
}

/// A light French stemmer: the endings of plurals, feminines and the commonest
/// conjugations, cut so that the forms of one word meet.
///
/// WHY light and hand-written rather than Snowball or `NLTagger`'s lemmas: the search
/// runs on every keystroke over the whole history, and a lemma tagger costs a model
/// pass per text. Cutting endings is a table lookup. It errs on the side of cutting
/// too little: a missed form is still found by its beginning (`appel` finds
/// `appellerai`), a wrong merge would show a dictation that has nothing to do with
/// the query.
enum FrenchStem {

    /// Longest first, so `ements` is tried before `es`. Folded: no accents.
    private static let endings = [
        "issements", "issement", "eraient", "eront", "erions", "ements", "ations",
        "ement", "ation", "erais", "erait", "erez", "aient", "ions", "iez", "ent",
        "ais", "ait", "ant", "ees", "ee", "es", "er", "ez", "e", "s", "x"
    ]

    /// What is left must keep this many letters, so short words keep their identity.
    private static let minimumStem = 4

    static func stem(_ word: String) -> String {
        for ending in endings where word.hasSuffix(ending) && word.count - ending.count >= minimumStem {
            return String(word.dropLast(ending.count))
        }
        return word
    }
}
