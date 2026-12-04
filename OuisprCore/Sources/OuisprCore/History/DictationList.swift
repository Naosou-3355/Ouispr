// OuisprCore/Sources/OuisprCore/History/DictationList.swift
// The rules behind Home's recent dictations and the history's sections.
import Foundation

/// What Home's three recent rows and the history's sections show (« Banc Ouispr
/// épuré », 27 Nov 2026): which records have words to show, the repeats left out, and
/// the period each one is filed under. Pure, so the screens only draw.
public enum DictationList {

    /// How many dictations Home lists.
    public static let homeCount = 3

    /// Whether a record's text has anything to read: a letter or a digit. A dictation
    /// that came back as « … » is saved, but a row of punctuation says nothing.
    public static func hasWords(_ text: String) -> Bool {
        text.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) }
    }

    /// The items without the repeats that follow each other: the same words dictated
    /// twice in a row are one row, the newest (audit of 26 Nov 2026, n°9, two « C'est pas
    /// mal » side by side). Compared without case, surrounding spaces or final punctuation.
    public static func droppingRepeats<T>(_ items: [T], text: (T) -> String) -> [T] {
        droppingRepeatedKeys(items, key: { repeatKey(text($0)) })
    }

    /// `droppingRepeats`, reading each item's `repeatKey` from `key` instead of
    /// computing it again (`HistoryListingCache` keeps it per record).
    static func droppingRepeatedKeys<T>(_ items: [T], key: (T) -> String) -> [T] {
        var kept: [T] = []
        var previous: String?
        for item in items {
            let key = key(item)
            if key != previous || key.isEmpty { kept.append(item) }
            previous = key
        }
        return kept
    }

    /// What two texts are compared by to be repeats: without case, surrounding spaces
    /// or final punctuation.
    static func repeatKey(_ text: String) -> String {
        text.trimmingCharacters(in: repeatTrimmed).lowercased()
    }

    private static let repeatTrimmed = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)

    /// The records a list shows: those with words, without consecutive repeats.
    public static func shown<T>(_ items: [T], text: (T) -> String) -> [T] {
        droppingRepeats(items.filter { hasWords(text($0)) }, text: text)
    }

    /// The first `limit` records `shown` would return, without walking the rest.
    ///
    /// WHY: Home asks for three rows on every body pass, and the history has no cap,
    /// so filtering all of it to keep three would grow with every dictation.
    public static func shown<T>(_ items: [T], limit: Int, text: (T) -> String) -> [T] {
        var kept: [T] = []
        var previous: String?
        for item in items where kept.count < limit {
            let raw = text(item)
            guard hasWords(raw) else { continue }
            let key = repeatKey(raw)
            if key != previous || key.isEmpty { kept.append(item) }
            previous = key
        }
        return kept
    }

    // MARK: - Periods

    /// The history's sections, newest first.
    public enum Period: String, CaseIterable, Identifiable, Sendable {
        case today, yesterday, week, older

        public var id: String { rawValue }

        /// The period `date` falls in, seen from `now`: today, yesterday, the six days
        /// before, or anything older.
        public static func of(_ date: Date, now: Date, calendar: Calendar = .current) -> Period {
            let day = calendar.startOfDay(for: date)
            let today = calendar.startOfDay(for: now)
            let days = calendar.dateComponents([.day], from: day, to: today).day ?? 0
            switch days {
            case ..<1: return .today
            case 1: return .yesterday
            case 2...7: return .week
            default: return .older
            }
        }

        /// `of(_:now:calendar:)` for many dates seen from the same `now`.
        ///
        /// WHY: `of` asks the calendar three questions per date, and the history files
        /// every record on every pass (9.8 ms for 1,000 records on an M-series Mac,
        /// audit of 3 Dec 2026). The day boundaries depend on `now` alone, so they are
        /// computed once and each date costs three comparisons. The boundaries are
        /// calendar days (`date(byAdding: .day)`), so a daylight-saving change files a
        /// date exactly as `of` does; `DictationListTests` holds the two to the same answers.
        public static func classifier(now: Date, calendar: Calendar = .current) -> (Date) -> Period {
            let today = calendar.startOfDay(for: now)
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today),
                  let weekStart = calendar.date(byAdding: .day, value: -7, to: today) else {
                return { of($0, now: now, calendar: calendar) }
            }
            return { date in
                if date >= today { return .today }
                if date >= yesterday { return .yesterday }
                if date >= weekStart { return .week }
                return .older
            }
        }
    }

    /// The items filed by period, in the periods' order, each keeping the items' order;
    /// periods with nothing in them left out.
    public static func sections<T>(_ items: [T], now: Date, calendar: Calendar = .current,
                                   date: (T) -> Date) -> [(period: Period, items: [T])] {
        let classify = Period.classifier(now: now, calendar: calendar)
        var buckets: [Period: [T]] = [:]
        for item in items {
            buckets[classify(date(item)), default: []].append(item)
        }
        return Period.allCases.compactMap { period in
            buckets[period].map { (period, $0) }
        }
    }
}
