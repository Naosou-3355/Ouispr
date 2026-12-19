// OuisprKeyboard/Models/RecentEmojis.swift
import Foundation
import OuisprCore

/// The emoji picker's memory, in App Group UserDefaults: how often each emoji is used
/// (« Fréquemment utilisés », `EmojiUsageRanking`) and the skin tone last chosen for each.
///
/// The name is the 1.0 one, when it held the last 30 emoji used; that list is read
/// once to seed the ranking, so the section is not empty after the update.
enum RecentEmojis {
    private static let legacyKey = "recentEmojis"
    private static let usageKey = "emojiUsageRanking"
    private static let tonesKey = "emojiSkinTones"

    /// How many emoji the « Fréquemment utilisés » section shows (Apple: about 30).
    static let shownCount = 30

    private static var now: TimeInterval { Date().timeIntervalSince1970 }

    private static func loadRanking() -> EmojiUsageRanking {
        if let stored = AppGroup.defaults.dictionary(forKey: usageKey) as? [String: [Double]] {
            return EmojiUsageRanking(propertyList: stored)
        }
        let legacy = AppGroup.defaults.stringArray(forKey: legacyKey) ?? []
        return EmojiUsageRanking(recentsMostRecentFirst: legacy, now: now)
    }

    /// The emoji to show first, most used first.
    static func load() -> [String] {
        loadRanking().ranking(at: now, limit: shownCount)
    }

    /// Records one use of `emoji` (as inserted, tone included).
    static func add(_ emoji: String) {
        var ranking = loadRanking()
        ranking.recordUse(of: emoji, at: now)
        AppGroup.defaults.set(ranking.propertyList, forKey: usageKey)
    }

    // MARK: - Skin tones

    /// The toned form last chosen for `emoji`, or nil: Apple's keyboard remembers the
    /// tone per emoji and shows it in the grid from then on.
    static func preferredTone(for emoji: String) -> String? {
        (AppGroup.defaults.dictionary(forKey: tonesKey) as? [String: String])?[emoji]
    }

    static func allPreferredTones() -> [String: String] {
        AppGroup.defaults.dictionary(forKey: tonesKey) as? [String: String] ?? [:]
    }

    /// Remembers `variant` for `emoji`; choosing the untoned form forgets the tone.
    static func setPreferredTone(_ variant: String, for emoji: String) {
        var tones = allPreferredTones()
        tones[emoji] = variant == emoji ? nil : variant
        AppGroup.defaults.set(tones, forKey: tonesKey)
    }
}
