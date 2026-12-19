// OuisprCore/Tests/OuisprCoreTests/Vocabulary/VocabularyLearnerTests.swift
// The threshold, the conflicts, the ignore list and the inbox of automatic learning (lot 1.11).
import XCTest
@testable import OuisprCore

@MainActor
final class VocabularyLearnerTests: XCTestCase {

    private var root: URL!
    private var defaults: UserDefaults!
    private var suiteName: String!
    private var store: VocabularyStore!
    private var inbox: VocabularyLearningInbox!
    private var unlocked = true

    override func setUp() {
        super.setUp()
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("VocabularyLearnerTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        suiteName = "VocabularyLearnerTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        store = VocabularyStore(fileURL: root.appendingPathComponent("vocabulary.json"), isEntitled: { true })
        inbox = VocabularyLearningInbox(root: root.appendingPathComponent("Inbox", isDirectory: true))
        unlocked = true
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func makeLearner() -> VocabularyLearner {
        VocabularyLearner(
            fileURL: root.appendingPathComponent("learning.json"),
            vocabulary: store,
            ignoreList: VocabularySuggestionIgnoreList(defaults: defaults),
            inbox: inbox,
            isUnlocked: { [unowned self] in self.unlocked }
        )
    }

    private func observation(_ source: String, _ target: String, _ dictation: String) -> VocabularyLearningObservation {
        VocabularyLearningObservation(source: source, target: target, dictationKey: dictation)
    }

    // MARK: - Threshold

    func testOneOccurrenceLearnsNothing() {
        let learner = makeLearner()
        XCTAssertEqual(learner.observe([observation("ouisper", "Ouispr", "a")]), [])
        XCTAssertTrue(store.isEmpty)
    }

    func testTwoOccurrencesInTheSameDictationLearnNothing() {
        let learner = makeLearner()
        learner.observe([observation("ouisper", "Ouispr", "a")])
        XCTAssertEqual(learner.observe([observation("ouisper", "Ouispr", "a")]), [])
        XCTAssertTrue(store.isEmpty)
    }

    func testTwoDifferentDictationsLearnAnEntry() throws {
        let learner = makeLearner()
        learner.observe([observation("ouisper", "Ouispr", "a")])
        let learned = learner.observe([observation("ouisper", "Ouispr", "b")])
        XCTAssertEqual(learned.map(\.target), ["Ouispr"])
        let entry = try XCTUnwrap(store.entry(matchingTerm: "Ouispr"))
        XCTAssertEqual(entry.variants, ["ouisper"])
        XCTAssertEqual(entry.origin, .learned)
        XCTAssertEqual(learner.learned.count, 1)
        XCTAssertEqual(learner.unshownPairs.count, 1)
    }

    func testTheThresholdIsTwo() {
        XCTAssertEqual(VocabularyLearningLedger.requiredDictations, 2)
    }

    func testConflictingCorrectionsWaitUntilOneDominates() {
        let learner = makeLearner()
        learner.observe([observation("pivy", "Pivi", "a")])
        XCTAssertEqual(learner.observe([observation("pivy", "Pivie", "b")]), [])
        XCTAssertTrue(store.isEmpty, "one each: nothing dominates")
        let learned = learner.observe([observation("pivy", "Pivi", "c")])
        XCTAssertEqual(learned.map(\.target), ["Pivi"])
        XCTAssertNil(store.entry(matchingTerm: "Pivie"))
    }

    func testTheEngineSpellingIsComparedIgnoringCase() {
        let learner = makeLearner()
        learner.observe([observation("OUISPER", "Ouispr", "a")])
        XCTAssertEqual(learner.observe([observation("ouisper", "Ouispr", "b")]).count, 1)
    }

    func testTheCountSurvivesARelaunch() {
        makeLearner().observe([observation("ouisper", "Ouispr", "a")])
        let learned = makeLearner().observe([observation("ouisper", "Ouispr", "b")])
        XCTAssertEqual(learned.count, 1)
    }

    func testTheAppFilterRunsAgainWithItsDictionary() {
        let learner = makeLearner()
        learner.isKnownWord = { ["ces", "ses"].contains($0.lowercased()) }
        learner.observe([observation("ces", "ses", "a")])
        XCTAssertEqual(learner.observe([observation("ces", "ses", "b")]), [])
        XCTAssertTrue(store.isEmpty)
    }

    func testLockedLearningCountsNothing() {
        unlocked = false
        let learner = makeLearner()
        learner.observe([observation("ouisper", "Ouispr", "a")])
        learner.observe([observation("ouisper", "Ouispr", "b")])
        unlocked = true
        XCTAssertEqual(learner.observe([observation("ouisper", "Ouispr", "c")]), [],
                       "the two locked observations were never counted")
        XCTAssertTrue(store.isEmpty)
    }

    // MARK: - Merge

    func testAStoredTermGetsTheVariant() throws {
        let stored = try XCTUnwrap(VocabularyEntry(term: "Ouispr", variants: ["wisper"], origin: .manual))
        XCTAssertTrue(store.add(stored))
        let learner = makeLearner()
        learner.observe([observation("ouisper", "Ouispr", "a")])
        let learned = learner.observe([observation("ouisper", "Ouispr", "b")])
        XCTAssertEqual(learned.first?.createdEntry, false)
        XCTAssertEqual(store.count, 1)
        let entry = try XCTUnwrap(store.entry(matchingTerm: "Ouispr"))
        XCTAssertEqual(entry.id, stored.id)
        XCTAssertEqual(entry.variants, ["wisper", "ouisper"])
        XCTAssertEqual(entry.origin, .manual)
    }

    func testAVariantAlreadyStoredIsNotLearnedAgain() throws {
        XCTAssertTrue(store.add(try XCTUnwrap(VocabularyEntry(term: "Ouispr", variants: ["ouisper"]))))
        let learner = makeLearner()
        learner.observe([observation("ouisper", "Ouispr", "a")])
        XCTAssertEqual(learner.observe([observation("ouisper", "Ouispr", "b")]), [])
    }

    // MARK: - Cancel and ignore list

    func testCancelRemovesTheLearnedEntryAndNeverRelearns() throws {
        let learner = makeLearner()
        learner.observe([observation("ouisper", "Ouispr", "a")])
        let pair = try XCTUnwrap(learner.observe([observation("ouisper", "Ouispr", "b")]).first)
        XCTAssertTrue(learner.cancel(pair.id))
        XCTAssertTrue(store.isEmpty)
        XCTAssertTrue(learner.learned.isEmpty)

        for dictation in ["c", "d", "e", "f"] {
            XCTAssertEqual(learner.observe([observation("ouisper", "Ouispr", dictation)]), [])
        }
        XCTAssertTrue(store.isEmpty)
        // A fresh learner reads the same ignore list.
        let again = makeLearner()
        again.observe([observation("ouisper", "Ouispr", "g")])
        XCTAssertEqual(again.observe([observation("ouisper", "Ouispr", "h")]), [])
    }

    func testCancelOfAMergeKeepsTheUsersEntry() throws {
        let stored = try XCTUnwrap(VocabularyEntry(term: "Ouispr", variants: ["wisper"]))
        XCTAssertTrue(store.add(stored))
        let learner = makeLearner()
        learner.observe([observation("ouisper", "Ouispr", "a")])
        let pair = try XCTUnwrap(learner.observe([observation("ouisper", "Ouispr", "b")]).first)
        XCTAssertTrue(learner.cancel(pair.id))
        XCTAssertEqual(store.entry(matchingTerm: "Ouispr")?.variants, ["wisper"])
    }

    func testAVariantRemovedByHandIsNotRelearned() throws {
        let learner = makeLearner()
        learner.observe([observation("ouisper", "Ouispr", "a")])
        let pair = try XCTUnwrap(learner.observe([observation("ouisper", "Ouispr", "b")]).first)
        XCTAssertTrue(store.delete(id: pair.entryID))
        learner.pruneVanished()
        XCTAssertTrue(learner.learned.isEmpty)
        learner.observe([observation("ouisper", "Ouispr", "c")])
        XCTAssertEqual(learner.observe([observation("ouisper", "Ouispr", "d")]), [])
    }

    func testIgnoredKeysNeverCollideWithMinerSpellings() {
        let list = VocabularySuggestionIgnoreList(defaults: defaults)
        list.ignoreLearned(source: "ouisper", target: "Ouispr")
        XCTAssertFalse(list.keys.contains(VocabularySuggestionMiner.fold("ouisper")))
        XCTAssertTrue(list.isLearnedIgnored(source: "OUISPER", target: "Ouispr"))
        XCTAssertFalse(list.isLearnedIgnored(source: "ouisper", target: "Ouisper"))
    }

    // MARK: - Notices

    func testNoticesAreShownOnce() {
        let learner = makeLearner()
        learner.observe([observation("ouisper", "Ouispr", "a")])
        learner.observe([observation("ouisper", "Ouispr", "b")])
        XCTAssertEqual(learner.unshownPairs.count, 1)
        learner.markNoticesShown()
        XCTAssertTrue(learner.unshownPairs.isEmpty)
        XCTAssertTrue(makeLearner().unshownPairs.isEmpty)
        XCTAssertEqual(makeLearner().learned.count, 1)
    }

    // MARK: - Dictation collection

    private func sample(raw: String, polished: String? = nil) -> DictationSample {
        DictationSample(durationSeconds: 1, sampleRate: 16_000, language: "fr", engine: "WK",
                        origin: "app", engineRaw: nil, raw: raw, polished: polished)
    }

    func testCorrectionsOfTwoSamplesLearn() throws {
        let learner = makeLearner()
        learner.learn(fromCorrection: "Je dicte avec Ouispr.", of: sample(raw: "je dicte avec ouisper"))
        let learned = learner.learn(fromCorrection: "Ouispr est rapide.", of: sample(raw: "ouisper est rapide"))
        XCTAssertEqual(learned.map(\.source), ["ouisper"])
        XCTAssertEqual(try XCTUnwrap(store.entry(matchingTerm: "Ouispr")).variants, ["ouisper"])
    }

    func testTheSameSampleCorrectedTwiceCountsOnce() {
        let learner = makeLearner()
        let one = sample(raw: "je dicte avec ouisper")
        learner.learn(fromCorrection: "je dicte avec Ouispr", of: one)
        XCTAssertEqual(learner.learn(fromCorrection: "Je dicte avec Ouispr !", of: one), [])
    }

    // MARK: - Inbox

    func testInboxDrainIsIdempotent() {
        inbox.replace([observation("ouisper", "Ouispr", "a1")], forDictation: "a1")
        inbox.replace([observation("ouisper", "Ouispr", "b2")], forDictation: "b2")
        let learner = makeLearner()
        XCTAssertEqual(learner.drainKeyboardInbox().count, 1)
        XCTAssertEqual(learner.drainKeyboardInbox(), [])
        XCTAssertEqual(inbox.pending(), [])
        XCTAssertEqual(store.count, 1)
    }

    func testInboxReplaceKeepsTheLatestStateOnly() {
        inbox.replace([observation("ouisper", "Oui", "a1")], forDictation: "a1")
        inbox.replace([observation("ouisper", "Ouispr", "a1")], forDictation: "a1")
        XCTAssertEqual(inbox.pending(), [observation("ouisper", "Ouispr", "a1")])
        inbox.replace([], forDictation: "a1")
        XCTAssertEqual(inbox.pending(), [])
    }

    func testInboxKeepsAtMostFiftyDictationsAndDropsTheOldest() throws {
        let total = VocabularyLearningInbox.maximumFiles + 5
        let base = Date(timeIntervalSince1970: 1_000_000)
        for index in 0..<total {
            let key = String(format: "%04x", index)
            inbox.replace([observation("ouisper", "Ouispr", key)], forDictation: key)
            // Distinct, increasing dates, whatever the file system's resolution.
            try FileManager.default.setAttributes(
                [.modificationDate: base.addingTimeInterval(Double(index))],
                ofItemAtPath: inbox.root.appendingPathComponent("\(key).json").path
            )
        }
        let keys = Set(inbox.pending().map(\.dictationKey))
        XCTAssertEqual(keys.count, VocabularyLearningInbox.maximumFiles)
        XCTAssertFalse(keys.contains("0000"), "the oldest went first")
        XCTAssertTrue(keys.contains(String(format: "%04x", total - 1)), "the newest stays")
    }

    func testInboxRefusesAKeyThatIsNotHex() {
        XCTAssertFalse(inbox.replace([observation("a", "b", "../x")], forDictation: "../x"))
        XCTAssertEqual(inbox.pending(), [])
    }

    func testALockedDrainStillEmptiesTheInbox() {
        inbox.replace([observation("ouisper", "Ouispr", "a1")], forDictation: "a1")
        unlocked = false
        XCTAssertEqual(makeLearner().drainKeyboardInbox(), [])
        XCTAssertEqual(inbox.pending(), [])
    }
}
