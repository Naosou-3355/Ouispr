// OuisprCore/Sources/OuisprCore/History/HistoryListing.swift
// What the history screen lists for a query, computed once per change.
import Foundation

/// The history screen's rows for one query: the records the search finds, newest
/// first, without wordless records and consecutive repeats, filed by period; and how
/// many older matches the free window leaves out.
public struct HistoryListing {
    public let sections: [(period: DictationList.Period, items: [TranscriptionRecord])]
    /// See `TranscriptionSearch.Result.olderMatches`.
    public let olderMatches: Int
    /// Whether the rows were found with typos forgiven (`SearchTerms.tolerant`), so
    /// the rows highlight with the same rule.
    public var tolerant = false

    /// Whether no row is listed (older matches aside).
    public var isEmpty: Bool { sections.isEmpty }
}

/// Computes `HistoryListing` once per change of its inputs, and the per-record facts
/// it needs once per record.
///
/// ### Why (audit of 3 Dec 2026)
///
/// The history has no cap, and `HistoryView` used to rebuild the list in computed
/// properties read several times per `body` pass, so every keystroke in the search
/// field searched, sorted and filed the whole history two to three times. Measured on
/// an M-series Mac, release build, 1,000 records: 35 ms per rebuild with a query, so
/// 70 to 100 ms per keystroke, more on an iPhone, and growing with every dictation.
/// Apple's guidance is to keep `body` cheap and filter in the model, not inline
/// ("Demystify SwiftUI performance", WWDC23 10160).
///
/// Two things are cached:
/// - the last listing, returned as is while the records, the query, the window and
///   the day are unchanged — every `body` pass that is not a new keystroke or a new
///   record costs one comparison (an unchanged array compares by its buffer);
/// - each record's folded search text, repeat key and word check, recomputed only
///   when its text changes — a keystroke then costs a substring test per record.
///
/// WHY keyed on the day and not the instant: the sections are days, and the free
/// window's cutoff moving by a few minutes while the screen is open changes nothing a
/// user can see. Any new record or keystroke recomputes with the current time.
///
/// WHY one shared instance: the per-record facts are the costly part (16.6 ms for
/// 1,000 records the first time, then about 1 ms per keystroke), and the sheet is
/// opened and closed many times in one launch. Shared, only the first opening pays.
///
/// Main thread only: the history screens read it from `body`.
public final class HistoryListingCache {

    /// The one the history screens use.
    @MainActor public static let shared = HistoryListingCache()

    private struct Facts {
        let text: String
        let searchKey: String
        let words: [String]
        let repeatKey: String
        let hasWords: Bool

        init(_ text: String) {
            self.text = text
            searchKey = TranscriptionSearch.searchKey(for: text)
            words = SearchTerms.foldedWords(of: searchKey)
            repeatKey = DictationList.repeatKey(text)
            hasWords = DictationList.hasWords(text)
        }
    }

    private struct Input: Equatable {
        let records: [TranscriptionRecord]
        let query: String
        let windowDays: Int
        let unlimited: Bool
        let day: Date
    }

    private var facts: [UUID: Facts] = [:]
    private var last: (input: Input, listing: HistoryListing)?

    public init() {}

    public func listing(for records: [TranscriptionRecord], query: String, now: Date,
                        windowDays: Int, unlimited: Bool,
                        calendar: Calendar = .current) -> HistoryListing {
        let input = Input(records: records, query: query, windowDays: windowDays,
                          unlimited: unlimited, day: calendar.startOfDay(for: now))
        if let last, last.input == input { return last.listing }

        let listing = compute(input, now: now, calendar: calendar)
        last = (input, listing)
        return listing
    }

    private func compute(_ input: Input, now: Date, calendar: Calendar) -> HistoryListing {
        // Deleted records are forgotten once they would make up half of what is kept.
        if facts.count > 2 * max(input.records.count, 64) { facts = [:] }

        // `TranscriptionSearch.search`, with the folded texts and words read from the cache.
        let (found, tolerant) = TranscriptionSearch.filterReportingTolerance(input.records, query: input.query) {
            let fact = facts(for: $0)
            return (fact.searchKey, fact.words)
        }
        let cutoff = input.unlimited ? nil : now.addingTimeInterval(-TimeInterval(input.windowDays) * 86_400)
        let result = TranscriptionSearch.limit(found, query: input.query, cutoff: cutoff)

        // Newest first in a stable order: a letter typed narrows the list, it does not
        // reshuffle it (audit of 26 Nov 2026, n°4).
        let sorted = result.found.enumerated()
            .sorted { $0.element.createdAt != $1.element.createdAt
                ? $0.element.createdAt > $1.element.createdAt : $0.offset < $1.offset }
            .map(\.element)

        // `DictationList.shown`, with the keys read from the cache.
        let withWords = sorted.filter { facts(for: $0).hasWords }
        let shown = DictationList.droppingRepeatedKeys(withWords, key: { facts(for: $0).repeatKey })

        let sections = DictationList.sections(shown, now: now, calendar: calendar) { $0.createdAt }
        return HistoryListing(sections: sections, olderMatches: result.olderMatches, tolerant: tolerant)
    }

    private func facts(for record: TranscriptionRecord) -> Facts {
        if let known = facts[record.id], known.text == record.text { return known }
        let fresh = Facts(record.text)
        facts[record.id] = fresh
        return fresh
    }
}
