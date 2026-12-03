// OuisprCore/Tests/OuisprCoreTests/HistoryListingTests.swift
// The history screen's cached listing (audit of 3 Dec 2026): same rows as the rules it
// caches, recomputed when an input moves, and the fast period classifier.
import XCTest
@testable import OuisprCore

final class HistoryListingTests: XCTestCase {

    private let calendar = Calendar(identifier: .gregorian)
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func record(_ text: String, hoursAgo: Double) -> TranscriptionRecord {
        TranscriptionRecord(text: text, language: "fr", durationSeconds: 3,
                            createdAt: now.addingTimeInterval(-hoursAgo * 3600), sttProvider: "PK")
    }

    /// What `HistoryView` computed before the cache, kept here as the reference.
    private func reference(_ records: [TranscriptionRecord], query: String,
                           unlimited: Bool) -> (sections: [[UUID]], periods: [DictationList.Period], older: Int) {
        let result = TranscriptionSearch.search(records, query: query, now: now, windowDays: 7, unlimited: unlimited)
        let sorted = result.found.enumerated()
            .sorted { $0.element.createdAt != $1.element.createdAt
                ? $0.element.createdAt > $1.element.createdAt : $0.offset < $1.offset }
            .map(\.element)
        let shown = DictationList.shown(sorted) { $0.text }
        let sections: [DictationList.Period: [TranscriptionRecord]] = Dictionary(grouping: shown) {
            DictationList.Period.of($0.createdAt, now: now, calendar: calendar)
        }
        let periods = DictationList.Period.allCases.filter { sections[$0] != nil }
        let ids: [[UUID]] = periods.map { period in sections[period, default: []].map { $0.id } }
        return (ids, periods, result.olderMatches)
    }

    private lazy var sample: [TranscriptionRecord] = {
        [
            record("Rappeler le plombier", hoursAgo: 1),
            record("rappeler le plombier.", hoursAgo: 2),     // a repeat of the one above
            record("…", hoursAgo: 3),                        // no words
            record("Devis à l'école", hoursAgo: 30),
            record("Courses pour l\u{2019}école", hoursAgo: 24 * 5),
            record("Devis plombier du 18", hoursAgo: 24 * 12),
            record("Plombier, encore", hoursAgo: 24 * 40)
        ]
    }()

    func testListingMatchesTheRulesItCaches() {
        let cache = HistoryListingCache()
        for query in ["", "plombier", "l'ecole", "ÉCOLE", "zzz", "  "] {
            for unlimited in [false, true] {
                let listing = cache.listing(for: sample, query: query, now: now, windowDays: 7,
                                            unlimited: unlimited, calendar: calendar)
                let expected = reference(sample, query: query, unlimited: unlimited)
                XCTAssertEqual(listing.sections.map { $0.items.map(\.id) }, expected.sections, query)
                XCTAssertEqual(listing.sections.map(\.period), expected.periods, query)
                XCTAssertEqual(listing.olderMatches, expected.older, query)
            }
        }
    }

    func testAnEditedTextIsSearchedWithItsNewWords() {
        let cache = HistoryListingCache()
        var records = sample
        XCTAssertTrue(cache.listing(for: records, query: "fenêtre", now: now, windowDays: 7,
                                    unlimited: true, calendar: calendar).isEmpty)

        records[0] = records[0].withText("Changer la fenêtre")
        let listing = cache.listing(for: records, query: "fenetre", now: now, windowDays: 7,
                                    unlimited: true, calendar: calendar)
        XCTAssertEqual(listing.sections.flatMap(\.items).map(\.id), [records[0].id])
    }

    func testANewRecordAppearsWithoutChangingTheQuery() {
        let cache = HistoryListingCache()
        var records = sample
        let before = cache.listing(for: records, query: "", now: now, windowDays: 7,
                                   unlimited: true, calendar: calendar)
        records.insert(record("Nouvelle dictée", hoursAgo: 0), at: 0)
        let after = cache.listing(for: records, query: "", now: now, windowDays: 7,
                                  unlimited: true, calendar: calendar)
        XCTAssertEqual(after.sections.flatMap(\.items).count, before.sections.flatMap(\.items).count + 1)
    }

    /// The fast classifier files every hour of six weeks, across both daylight-saving
    /// changes of a European calendar, exactly as `Period.of` does.
    func testClassifierAgreesWithPeriodOfAcrossDaylightSaving() throws {
        var paris = Calendar(identifier: .gregorian)
        paris.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Paris"))
        for nowComponents in [DateComponents(year: 2026, month: 3, day: 31, hour: 0, minute: 30),
                              DateComponents(year: 2026, month: 10, day: 27, hour: 23, minute: 59),
                              DateComponents(year: 2026, month: 12, day: 3, hour: 12)] {
            let now = try XCTUnwrap(paris.date(from: nowComponents))
            let classify = DictationList.Period.classifier(now: now, calendar: paris)
            for hours in -24...(24 * 42) {
                let date = now.addingTimeInterval(-Double(hours) * 3600)
                XCTAssertEqual(classify(date), DictationList.Period.of(date, now: now, calendar: paris),
                               "\(date) seen from \(now)")
            }
        }
    }

    func testSearchKeyFoldsCaseDiacriticsAndApostrophes() {
        XCTAssertEqual(TranscriptionSearch.searchKey(for: "L\u{2019}ÉCOLE"), TranscriptionSearch.searchKey(for: "l'ecole"))
        // Decomposed and precomposed accents fold to the same key.
        XCTAssertEqual(TranscriptionSearch.searchKey(for: "e\u{0301}cole"), TranscriptionSearch.searchKey(for: "école"))
    }
}
