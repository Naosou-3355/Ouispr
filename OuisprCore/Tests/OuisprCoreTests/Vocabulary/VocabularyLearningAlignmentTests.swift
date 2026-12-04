// OuisprCore/Tests/OuisprCoreTests/Vocabulary/VocabularyLearningAlignmentTests.swift
// The word alignment, the filter and the keyboard's retouch detector (lot 1.11).
import XCTest
@testable import OuisprCore

final class VocabularyLearningAlignmentTests: XCTestCase {

    private typealias Substitution = VocabularyLearningAlignment.Substitution

    private func subs(_ engine: String, _ corrected: String) -> [Substitution] {
        VocabularyLearningAlignment.substitutions(engine: engine, corrected: corrected)
    }

    // MARK: - Alignment

    func testIdenticalTextsHaveNoSubstitution() {
        XCTAssertEqual(subs("J'utilise ouispr tous les jours", "J'utilise ouispr tous les jours"), [])
    }

    func testOneWordSubstitution() {
        XCTAssertEqual(subs("je dicte avec ouisper tous les jours", "je dicte avec Ouispr tous les jours"),
                       [Substitution(source: "ouisper", target: "Ouispr")])
    }

    func testPunctuationAndCaseOfSentenceAreNotSubstitutions() {
        // A comma, a full stop and quotes never make a word "replaced"; an identical
        // word keeps matching whatever punctuation surrounds it.
        XCTAssertEqual(subs("bonjour je suis là", "Bonjour, je suis là."),
                       [Substitution(source: "bonjour", target: "Bonjour")])
        XCTAssertEqual(subs("il a dit oui", "il a dit « oui »"), [])
    }

    func testInsertionAloneIsNotASubstitution() {
        XCTAssertEqual(subs("je dicte avec Ouispr", "je dicte vraiment avec Ouispr"), [])
    }

    func testDeletionAloneIsNotASubstitution() {
        XCTAssertEqual(subs("je dicte euh avec Ouispr", "je dicte avec Ouispr"), [])
    }

    func testMultiWordSpanMergedIntoOne() {
        XCTAssertEqual(subs("on déploie sur kuber netes demain", "on déploie sur Kubernetes demain"),
                       [Substitution(source: "kuber netes", target: "Kubernetes")])
    }

    func testOneWordSplitIntoTwo() {
        XCTAssertEqual(subs("on code avec cloudcode ici", "on code avec Claude Code ici"),
                       [Substitution(source: "cloudcode", target: "Claude Code")])
    }

    func testTwoWordsReplacedByTwo() {
        XCTAssertEqual(subs("j'ouvre cloud code maintenant", "j'ouvre Claude Code maintenant"),
                       [Substitution(source: "cloud code", target: "Claude Code")])
    }

    func testSeparateSpansAreSeparate() {
        XCTAssertEqual(
            subs("pivy a parlé de ouisper hier", "Pivi a parlé de Ouispr hier"),
            [Substitution(source: "pivy", target: "Pivi"), Substitution(source: "ouisper", target: "Ouispr")]
        )
    }

    func testElisionIsItsOwnToken() {
        XCTAssertEqual(subs("c'est l'ouisper qui écrit", "c'est l'Ouispr qui écrit"),
                       [Substitution(source: "ouisper", target: "Ouispr")])
    }

    func testSpanTrimsAFillerAtItsEdge() {
        let alignment = VocabularyLearningAlignment.align(reference: "je dicte euh ouisper ici",
                                                          text: "je dicte Ouispr ici")
        XCTAssertEqual(alignment.spans.count, 1)
        let accepted = alignment.spans.first.flatMap { VocabularyLearningFilter.firstAccepted($0, isKnownWord: nil) }
        XCTAssertEqual(accepted, Substitution(source: "ouisper", target: "Ouispr"))
    }

    func testEmptySidesAlignToNothing() {
        XCTAssertEqual(subs("", "Ouispr"), [])
        XCTAssertEqual(subs("ouispr", ""), [])
        XCTAssertEqual(subs("…", "!"), [])
    }

    // MARK: - Filter

    private func accepts(_ source: String, _ target: String, known: Set<String>? = nil) -> Bool {
        VocabularyLearningFilter.accepts(
            Substitution(source: source, target: target),
            isKnownWord: known.map { set in { set.contains($0.lowercased()) } }
        )
    }

    func testFilterAcceptsCloseSpellings() {
        XCTAssertTrue(accepts("ouisper", "Ouispr"))
        XCTAssertTrue(accepts("kuber netes", "Kubernetes"))
        XCTAssertTrue(accepts("stephane", "Stéphane"))
    }

    func testFilterRefusesAnUnrelatedWord() {
        XCTAssertFalse(accepts("chat", "chien"))
        XCTAssertFalse(accepts("ouisper", "Kubernetes"))
    }

    func testFilterRefusesUrlEmailHandleAndNumbers() {
        XCTAssertFalse(accepts("ouispr point com", "ouispr.com"))
        XCTAssertFalse(accepts("alex arobase ouispr", "alex@ouispr.fr"))
        XCTAssertFalse(accepts("ouispr slash app", "ouispr/app"))
        XCTAssertFalse(accepts("deux", "2"))
        XCTAssertFalse(accepts("ouispr deux", "Ouispr 2"))
    }

    func testFilterRefusesPunctuationOnly() {
        XCTAssertFalse(accepts("e-mail", "email"))
        XCTAssertFalse(accepts("ouispr", "ouispr"))
    }

    func testFilterRefusesTooManyWordsOrTooLong() {
        XCTAssertFalse(accepts("un deux trois quatre", "un deux trois quatres"))
        XCTAssertFalse(accepts(String(repeating: "a", count: 41), String(repeating: "a", count: 40) + "b"))
    }

    func testFilterRefusesAnOrdinaryWordSwap() {
        // `ces` → `ses`: two dictionary words — grammar, not a term.
        XCTAssertFalse(accepts("ces", "ses", known: ["ces", "ses"]))
        // The same swap passes in the keyboard, which has no dictionary; the app
        // filters again before counting.
        XCTAssertTrue(accepts("ces", "ses"))
    }

    func testFilterRefusesADictionaryWordSourceWhateverTheTarget() {
        // The replacer would turn every later « cloud computing » into « Claude computing ».
        XCTAssertFalse(accepts("cloud", "Claude", known: ["cloud"]))
        XCTAssertFalse(accepts("cloud code", "Claude Code", known: ["cloud", "code", "claude"]))
        XCTAssertFalse(accepts("ces", "Ses", known: ["ces"]))
        // A known word in another of the checked languages counts the same.
        XCTAssertFalse(accepts("open ai", "OpenAI", known: ["open"]))
        // An unknown source is still learned.
        XCTAssertTrue(accepts("ouisper", "Ouispr", known: ["cloud"]))
    }

    func testFilterRefusesTwoProperNouns() {
        XCTAssertFalse(accepts("Martin", "Martine"))
        XCTAssertFalse(accepts("Martin", "Martine", known: []))
        // An all-capitals source is not read as a name.
        XCTAssertTrue(accepts("OUISPER", "Ouispr"))
    }

    func testFilterCaseOnlyChange() {
        // A proper noun the dictionary does not know: learned.
        XCTAssertTrue(accepts("ouispr", "Ouispr", known: ["bonjour"]))
        // A capital at the start of a sentence on a common word: not learned.
        XCTAssertFalse(accepts("bonjour", "Bonjour", known: ["bonjour"]))
        XCTAssertFalse(accepts("Maison", "maison", known: ["maison"]))
        // A capital inside a word, on a word the dictionary does not know: learned.
        XCTAssertTrue(accepts("whisperkit", "WhisperKit", known: ["bonjour"]))
        XCTAssertTrue(accepts("ios", "iOS", known: ["bonjour"]))
        // The same with a dictionary that knows the source: refused.
        XCTAssertFalse(accepts("ios", "iOS", known: ["ios"]))
    }

    // MARK: - Retouch detector (keyboard)

    private let dictated = "je teste ouisper dans mes notes"
    private var key: String { VocabularyLearningLedger.dictationKey(for: dictated) }

    func testRetouchReportsTheReplacedDictationWord() {
        let found = VocabularyRetouchDetector.observations(
            dictated: dictated, dictationKey: key,
            before: "Salut. je teste Ouispr", after: " dans mes notes"
        )
        XCTAssertEqual(found, [VocabularyLearningObservation(source: "ouisper", target: "Ouispr", dictationKey: key)])
    }

    func testRetouchOfTheLastWord() {
        let dictation = "on en parle avec pivy"
        let found = VocabularyRetouchDetector.observations(
            dictated: dictation, dictationKey: "1", before: "on en parle avec Pivi", after: nil
        )
        XCTAssertEqual(found?.map(\.target), ["Pivi"])
    }

    func testRetouchIgnoresTextTypedAroundTheDictation() {
        // Words before and after the dictation are never part of a span, even when
        // they would pass the filter on their own.
        let found = VocabularyRetouchDetector.observations(
            dictated: dictated, dictationKey: key,
            before: "Ouisper: \(dictated) et ouisper encore", after: nil
        )
        XCTAssertEqual(found, [])
    }

    func testRetouchReportsNothingForAnUnrelatedWord() {
        let found = VocabularyRetouchDetector.observations(
            dictated: dictated, dictationKey: key,
            before: "je teste ceci dans mes notes", after: nil
        )
        XCTAssertEqual(found, [])
    }

    func testRetouchAnswersNilWhenTheFieldNoLongerHoldsTheDictation() {
        XCTAssertNil(VocabularyRetouchDetector.observations(dictated: dictated, dictationKey: key,
                                                            before: "", after: nil))
        XCTAssertNil(VocabularyRetouchDetector.observations(dictated: dictated, dictationKey: key,
                                                            before: "tout autre chose ici", after: nil))
    }

    func testRetouchTrimsALongContextAroundTheCaret() {
        let filler = Array(repeating: "mot", count: 400).joined(separator: " ")
        let before = filler + " Salut. je teste Ouispr"
        let after = " dans mes notes " + filler
        XCTAssertGreaterThanOrEqual(VocabularyLearningAlignment.tokens(in: before + after).count, 800)
        let trimmed = VocabularyRetouchDetector.trimmedContext(dictated: dictated, before: before, after: after)
        let dictationTokens = VocabularyLearningAlignment.tokens(in: dictated).count
        let budget = 2 * (dictationTokens + VocabularyRetouchDetector.contextSlackWords)
        XCTAssertLessThanOrEqual(VocabularyLearningAlignment.tokens(in: trimmed).count, budget)
        XCTAssertTrue(trimmed.contains("je teste Ouispr dans mes notes"))
        // Past the alignment's own 800-token limit, the retouch is still found.
        let found = VocabularyRetouchDetector.observations(dictated: dictated, dictationKey: key,
                                                           before: before, after: after)
        XCTAssertEqual(found, [VocabularyLearningObservation(source: "ouisper", target: "Ouispr", dictationKey: key)])
    }

    func testRetouchTrimKeepsShortSidesWhole() {
        XCTAssertEqual(VocabularyRetouchDetector.lastWords(3, of: "a b"), "a b")
        XCTAssertEqual(VocabularyRetouchDetector.lastWords(2, of: "un deux trois quatre"), "trois quatre")
        XCTAssertEqual(VocabularyRetouchDetector.firstWords(2, of: " un deux trois"), " un deux")
        XCTAssertEqual(VocabularyRetouchDetector.lastWords(1, of: "un deux "), "deux ")
    }

    /// Run in release (`swift test -c release -Xswiftc -enable-testing --filter
    /// testRetouchCostOnASixtyWordDictation`) for numbers worth reading.
    func testRetouchCostOnASixtyWordDictation() {
        let words = ["je", "teste", "ouisper", "dans", "mes", "notes", "avec", "Pierre", "demain", "matin"]
        let dictation = (0..<60).map { words[$0 % words.count] }.joined(separator: " ")
        let edited = dictation.replacingOccurrences(of: "ouisper", with: "Ouispr")
        let filler = Array(repeating: "texte libre écrit avant", count: 200).joined(separator: " ")
        let dictationKey = VocabularyLearningLedger.dictationKey(for: dictation)
        func run(before: String, after: String) -> Double {
            let start = Date()
            let rounds = 20
            for _ in 0..<rounds {
                _ = VocabularyRetouchDetector.observations(dictated: dictation, dictationKey: dictationKey,
                                                           before: before, after: after)
            }
            return Date().timeIntervalSince(start) * 1_000 / Double(rounds)
        }
        let short = run(before: edited, after: "")
        let long = run(before: filler + " " + edited, after: " " + filler)
        print("retouch detector, 60-word dictation: \(String(format: "%.2f", short)) ms bare, "
              + "\(String(format: "%.2f", long)) ms in a long context")
        XCTAssertNotNil(VocabularyRetouchDetector.observations(dictated: dictation, dictationKey: dictationKey,
                                                               before: filler + " " + edited, after: " " + filler))
    }

    func testShortDictationsAreNotWatched() {
        XCTAssertFalse(VocabularyRetouchDetector.canWatch("ouisper"))
        XCTAssertFalse(VocabularyRetouchDetector.canWatch("salut ouisper"))
        XCTAssertTrue(VocabularyRetouchDetector.canWatch(dictated))
    }

    func testDictationKeyIgnoresStyleAndHidesTheText() {
        let styled = VocabularyLearningLedger.dictationKey(for: "Je teste ouisper, dans mes notes.")
        XCTAssertEqual(styled, key)
        XCTAssertFalse(key.contains("ouisper"))
        XCTAssertNotEqual(VocabularyLearningLedger.dictationKey(for: "autre dictée"), key)
    }
}
