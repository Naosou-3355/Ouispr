// EmojiUsageRanking.swift
// « Fréquemment utilisés »: emoji ranked by how often and how lately they were used.

import Foundation

/// A frecency score per emoji: each use adds 1, and the total halves every week.
///
/// WHY not the last 30 used (the 1.0 list): one emoji sent once pushed down one used
/// every day. Apple's section is named « Fréquemment utilisés » and keeps the habitual
/// ones in front; a decaying count does that and still lets a new favourite rise in a
/// few uses.
public struct EmojiUsageRanking: Equatable, Sendable {

    /// One emoji's score and when it was last brought up to date.
    public struct Entry: Equatable, Sendable {
        public var score: Double
        public var updated: TimeInterval
    }

    public static let halfLife: TimeInterval = 7 * 24 * 3600
    /// Entries kept; the section shows fewer.
    public static let capacity = 60

    public private(set) var entries: [String: Entry]

    public init(entries: [String: Entry] = [:]) {
        self.entries = entries
    }

    /// Seeds scores from a most-recent-first list (the 1.0 recents), so the section
    /// is not empty after the update.
    public init(recentsMostRecentFirst recents: [String], now: TimeInterval) {
        var entries: [String: Entry] = [:]
        for (index, emoji) in recents.enumerated() where entries[emoji] == nil {
            entries[emoji] = Entry(score: Double(recents.count - index) / Double(max(recents.count, 1)), updated: now)
        }
        self.entries = entries
    }

    static func decayed(_ entry: Entry, at now: TimeInterval) -> Double {
        let age = max(0, now - entry.updated)
        return entry.score * pow(0.5, age / halfLife)
    }

    /// Records one use of `emoji`.
    public mutating func recordUse(of emoji: String, at now: TimeInterval) {
        let current = entries[emoji].map { Self.decayed($0, at: now) } ?? 0
        entries[emoji] = Entry(score: current + 1, updated: now)
        if entries.count > Self.capacity {
            let ranked = ranking(at: now)
            entries = entries.filter { ranked.prefix(Self.capacity).contains($0.key) }
        }
    }

    /// Emoji, most used first; ties go to the more recent.
    public func ranking(at now: TimeInterval, limit: Int? = nil) -> [String] {
        let sorted = entries
            .map { (emoji: $0.key, score: Self.decayed($0.value, at: now), updated: $0.value.updated) }
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                if lhs.updated != rhs.updated { return lhs.updated > rhs.updated }
                return lhs.emoji < rhs.emoji
            }
            .map(\.emoji)
        if let limit { return Array(sorted.prefix(limit)) }
        return sorted
    }

    // MARK: - Storage as a property list

    /// `[emoji: [score, updated]]`, what UserDefaults can hold.
    public var propertyList: [String: [Double]] {
        entries.mapValues { [$0.score, $0.updated] }
    }

    public init(propertyList: [String: [Double]]) {
        var entries: [String: Entry] = [:]
        for (emoji, values) in propertyList where values.count == 2 {
            entries[emoji] = Entry(score: values[0], updated: values[1])
        }
        self.entries = entries
    }
}
