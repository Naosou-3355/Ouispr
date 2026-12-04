// OuisprCore/Sources/OuisprCore/History/TranscriptionSearch.swift
// The rule the History screen's search field applies to the saved transcriptions.
import Foundation

/// Which saved transcriptions a search query finds (#621).
///
/// WHY the rule lives here and not in `HistoryView`: what counts as a match is a
/// product decision with test cases attached (`ecole` must find `école`), and the
/// app target has no test bundle. The view only owns the field and the list.
///
/// WHY a linear filter and no index: the records are held in memory, and a scan over
/// folded text is fast enough on every keystroke (`SearchTerms` judges each distinct
/// word of the history once per query, not each occurrence). The history has no cap any more, so
/// the scan compares against `searchKey(for:)`, which `HistoryListingCache` computes
/// once per record rather than once per keystroke (audit of 3 Dec 2026: folding every
/// text on every pass cost 17.7 ms for 1,000 records on an M-series Mac).
public enum TranscriptionSearch {

    /// Case- and diacritic-insensitive, so `ecole` and `Ecole` both find `école`
    /// and `école` finds a transcript that lost its accents. Apostrophes are
    /// folded separately, see `apostrophes`.
    private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    /// Whether `record` is found by `query`.
    ///
    /// Only the text is searched. The language and the engine are not search terms
    /// (#621 v1): a query of `fr` finding every French dictation would bury the
    /// one transcript that contains the letters. A voice note's summary is not
    /// searched either, because it is not what the card shows.
    ///
    /// A query that is empty once trimmed matches everything, which is what makes
    /// clearing the field restore the whole list.
    ///
    /// Found: the folded query inside the folded text (the #621 rule), or every word
    /// of the query finding a word of the text (`SearchTerms`, study of 25 Nov 2026).
    /// For one record alone the typo-tolerant pass is tried when the strict one fails.
    public static func matches(_ record: TranscriptionRecord, query: String) -> Bool {
        !filter([record], query: query).isEmpty
    }

    /// The records `query` finds, in the order they were given (newest first, as
    /// the store keeps them).
    public static func filter(_ records: [TranscriptionRecord], query: String) -> [TranscriptionRecord] {
        filterReportingTolerance(records, query: query) { record in
            let key = searchKey(for: record.text)
            return (key, SearchTerms.foldedWords(of: key))
        }.found
    }

    /// `filter`, reading each record's folded text and words from `facts` instead of
    /// computing them again. `facts` must return `searchKey(for: record.text)` and
    /// `SearchTerms.foldedWords(of:)` of that key.
    ///
    /// WHY two passes: typos are forgiven only when the strict rule finds nothing at
    /// all, so a query typed right is never diluted by near-spellings (`maison` must
    /// not list every `raison`). `tolerant` says which pass found the records, so the
    /// rows highlight with the same rule.
    static func filterReportingTolerance(
        _ records: [TranscriptionRecord], query: String,
        facts: (TranscriptionRecord) -> (key: String, words: [String])
    ) -> (found: [TranscriptionRecord], tolerant: Bool) {
        let needle = needle(for: query)
        guard !needle.isEmpty else { return (records, false) }

        let strict = SearchTerms(query: query)
        let found = records.filter { record in
            let fact = facts(record)
            return keyContains(fact.key, needle) || strict.matches(words: fact.words)
        }
        guard found.isEmpty, !strict.isEmpty else { return (found, false) }

        let tolerant = SearchTerms(query: query, tolerant: true)
        return (records.filter { tolerant.matches(words: facts($0).words) }, true)
    }

    /// What a search finds once the free window applies (Pro offer, 25 Nov 2026).
    public struct Result: Equatable {
        /// The records shown, newest first.
        public let found: [TranscriptionRecord]
        /// How many older records also match but sit outside the free window.
        /// Zero when the search is unlimited or the query is empty.
        public let olderMatches: Int
    }

    /// `filter`, limited to the records of the last `windowDays` days unless
    /// `unlimited`.
    ///
    /// WHY an empty query is never limited: clearing the field must restore the
    /// whole list. The history itself is free; only searching it far back is Pro.
    /// The older matches are counted, not dropped silently, so the screen can say
    /// what Pro would find.
    public static func search(_ records: [TranscriptionRecord], query: String,
                              now: Date, windowDays: Int, unlimited: Bool) -> Result {
        limit(filter(records, query: query), query: query,
              cutoff: unlimited ? nil : now.addingTimeInterval(-TimeInterval(windowDays) * 86_400))
    }

    /// The window `search` applies to what `filter` found: the records older than
    /// `cutoff` are counted rather than shown. No cutoff (Pro) or an empty query
    /// keeps everything.
    static func limit(_ found: [TranscriptionRecord], query: String, cutoff: Date?) -> Result {
        guard let cutoff, !normalized(query).isEmpty else {
            return Result(found: found, olderMatches: 0)
        }
        let recent = found.filter { $0.createdAt >= cutoff }
        return Result(found: recent, olderMatches: found.count - recent.count)
    }

    /// The apostrophes a search field can receive, folded to the straight one.
    ///
    /// WHY: `.diacriticInsensitive` does not treat them as the same character, and
    /// they do not arrive the same way. The transcripts carry a straight `'`, and so
    /// does the Ouispr keyboard; Apple's keyboard types a curly `’` with smart
    /// punctuation on. Measured on device for #621: `l'école` typed on Apple's
    /// keyboard did not find a transcript containing `l'école`. U+2018 and U+02BC
    /// are folded too, because they reach a text field as well.
    private static let apostrophes: Set<Character> = ["\u{2019}", "\u{2018}", "\u{02BC}"]

    /// `text` as the search compares it: apostrophes folded to the straight one, then
    /// case and diacritics folded (`options`), in one canonical form. A query is folded
    /// the same way (`needle(for:)`), so a plain substring test on the two is the
    /// case- and diacritic-insensitive match, and a curly apostrophe in a transcript is
    /// found by a straight one in the query.
    ///
    /// WHY folded once rather than compared with `range(of:options:)`: the comparison
    /// folds the text again on every call, and the history list calls it for every
    /// record on every keystroke. This key is computed once per record and kept.
    public static func searchKey(for text: String) -> String {
        foldingApostrophes(text)
            .folding(options: options, locale: nil)
            .precomposedStringWithCanonicalMapping
    }

    /// Whether a folded text holds a folded needle. Literal: both sides are already in
    /// the same folded, canonical form, so no further equivalence is needed.
    private static func keyContains(_ key: String, _ needle: String) -> Bool {
        key.range(of: needle, options: .literal) != nil
    }

    /// The folded query, or "" when it is empty once trimmed (which matches everything).
    static func needle(for query: String) -> String {
        let trimmed = normalized(query)
        return trimmed.isEmpty ? "" : searchKey(for: trimmed)
    }

    private static func foldingApostrophes(_ string: String) -> String {
        guard string.contains(where: apostrophes.contains) else { return string }
        return String(string.map { apostrophes.contains($0) ? "'" : $0 })
    }

    /// Leading and trailing whitespace is never meant: the keyboard adds a space
    /// after an autocompleted word, and that space must not hide a match at the
    /// end of a transcript.
    private static func normalized(_ query: String) -> String {
        foldingApostrophes(query.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
