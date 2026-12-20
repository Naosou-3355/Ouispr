import XCTest
@testable import OuisprCore

final class EmojiSkinToneTests: XCTestCase {

    func testHandTakesFiveTones() {
        let variants = EmojiSkinTone.variants(of: "👍")
        XCTAssertEqual(variants.count, 6)
        XCTAssertEqual(variants[0], "👍")
        XCTAssertEqual(variants[1], "👍🏻")
        XCTAssertEqual(variants[5], "👍🏿")
    }

    func testFaceTakesNoTone() {
        XCTAssertFalse(EmojiSkinTone.acceptsTone("😀"))
        XCTAssertEqual(EmojiSkinTone.variants(of: "😀"), ["😀"])
    }

    func testVariationSelectorIsReplacedByTheTone() {
        // ☝️ is U+261D U+FE0F; toned it is U+261D U+1F3FD.
        XCTAssertEqual(EmojiSkinTone.apply("\u{1F3FD}", to: "\u{261D}\u{FE0F}"), "\u{261D}\u{1F3FD}")
    }

    func testToneGoesRightAfterTheBaseInASequence() {
        // 🧑‍💻 = U+1F9D1 ZWJ U+1F4BB.
        XCTAssertEqual(EmojiSkinTone.apply("\u{1F3FE}", to: "\u{1F9D1}\u{200D}\u{1F4BB}"),
                       "\u{1F9D1}\u{1F3FE}\u{200D}\u{1F4BB}")
    }

    func testTwoPeopleAreLeftAlone() {
        // 🧑‍🤝‍🧑 holds two modifier bases.
        XCTAssertFalse(EmojiSkinTone.acceptsTone("\u{1F9D1}\u{200D}\u{1F91D}\u{200D}\u{1F9D1}"))
    }

    func testAlreadyTonedIsLeftAlone() {
        XCTAssertFalse(EmojiSkinTone.acceptsTone("👍🏽"))
    }
}

final class EmojiUsageRankingTests: XCTestCase {

    private let day: TimeInterval = 24 * 3600

    func testFrequentBeatsOnceRecent() {
        var ranking = EmojiUsageRanking()
        for i in 0..<5 { ranking.recordUse(of: "😂", at: Double(i) * 60) }
        ranking.recordUse(of: "🦄", at: 600)
        XCTAssertEqual(ranking.ranking(at: 700), ["😂", "🦄"])
    }

    func testOldHabitFades() {
        var ranking = EmojiUsageRanking()
        for _ in 0..<3 { ranking.recordUse(of: "😂", at: 0) }
        // Four weeks later, two uses of another emoji outrank three old ones (3/16 < 2).
        ranking.recordUse(of: "🙏", at: 28 * day)
        ranking.recordUse(of: "🙏", at: 28 * day)
        XCTAssertEqual(ranking.ranking(at: 28 * day).first, "🙏")
    }

    func testSeedKeepsRecentsOrder() {
        let ranking = EmojiUsageRanking(recentsMostRecentFirst: ["❤️", "😂", "👍"], now: 0)
        XCTAssertEqual(ranking.ranking(at: 0), ["❤️", "😂", "👍"])
    }

    func testCapacityIsKept() {
        var ranking = EmojiUsageRanking()
        for i in 0..<(EmojiUsageRanking.capacity + 10) {
            ranking.recordUse(of: "e\(i)", at: Double(i))
        }
        XCTAssertEqual(ranking.entries.count, EmojiUsageRanking.capacity)
    }

    func testPropertyListRoundTrip() {
        var ranking = EmojiUsageRanking()
        ranking.recordUse(of: "😂", at: 10)
        XCTAssertEqual(EmojiUsageRanking(propertyList: ranking.propertyList), ranking)
    }
}
