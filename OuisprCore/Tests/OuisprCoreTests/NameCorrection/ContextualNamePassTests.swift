// OuisprCore/Tests/OuisprCoreTests/NameCorrection/ContextualNamePassTests.swift
// The deterministic half of the contextual name pass (lot 1.12): candidates, budget,
// and how a verdict is applied. The model itself is measured on device, not here.
import XCTest
@testable import OuisprCore

/// An arbiter that answers from a table, and remembers what it was asked.
private final class ScriptedArbiter: NameArbiter, @unchecked Sendable {
    var answers: [String: Bool?] = [:]
    private(set) var asked: [(asHeard: String, withName: String)] = []

    func prefersName(asHeard: String, withName: String, name: NameLexiconEntry) async -> Bool? {
        asked.append((asHeard, withName))
        return answers[name.name] ?? false
    }
}

final class ContextualNamePassTests: XCTestCase {

    private let lexicon = NameLexicon.entries(userTerms: [])

    private func candidates(_ text: String) -> [String] {
        NameCandidateFinder.candidates(in: text, lexicon: lexicon).map { "\($0.spoken)→\($0.entry.name)" }
    }

    // MARK: - Finder

    func testQuartierIsACandidateForCartier() {
        XCTAssertEqual(candidates("Une bague quartier."), ["quartier→Cartier"])
    }

    func testNearSoundsAreCandidates() {
        XCTAssertTrue(candidates("J'ai demandé à cloud de m'aider.").contains("cloud→Claude"))
        XCTAssertTrue(candidates("Je l'ai acheté chez appel.").contains("appel→Apple"))
    }

    func testANameAlreadySpelledIsNotACandidate() {
        XCTAssertEqual(candidates("Une bague Cartier."), [])
        XCTAssertEqual(candidates("Cartier a ouvert une boutique."), [])
    }

    func testTheNamesOwnLettersWrittenAnotherWayAreCandidates() {
        // The shapes Parakeet writes: split, or in lowercase.
        XCTAssertEqual(candidates("On passe chez le clerc ce soir."), ["le clerc→Leclerc"])
        XCTAssertEqual(candidates("J'ai pris un long champ noir."), ["long champ→Longchamp"])
        XCTAssertEqual(candidates("une bague cartier"), ["cartier→Cartier"])
    }

    func testAStretchOfSeveralWordsNeverSwallowsAWord() {
        // `notion le` is one sound away from `Notion`; it must not replace the `le`.
        XCTAssertEqual(candidates("J'ai noté dans notion le signal de départ."), ["notion→Notion"])
        XCTAssertEqual(candidates("J'ai demandé à cloud de m'aider."), ["cloud→Claude"])
        XCTAssertEqual(candidates("Je l'ai pris chez appel le mois dernier."), ["appel→Apple"])
        XCTAssertEqual(candidates("C'est sur notion la page."), ["notion→Notion"])
    }

    func testOneSoundApartMustKeepTheLastSound() {
        // `apli` against `apl`: the extra sound is at the end, so `appli` is not Apple.
        XCTAssertEqual(candidates("Mon appli ne reçoit plus les messages."), [])
        // Two words, one sound apart, same first and last sound.
        XCTAssertEqual(candidates("Un polo la côte en solde."), ["la côte→Lacoste"])
    }

    func testANewSpellingOfTheSoundIsTriedBeforeTheNamesOwnLetters() async {
        let arbiter = ScriptedArbiter()
        let text = "Note dans notion, puis chez le clerc et une bague quartier."
        _ = await ContextualNamePass.run(text, lexicon: lexicon, arbiter: arbiter, budget: 10)
        XCTAssertEqual(arbiter.asked.first?.withName, "Note dans notion, puis chez le clerc et une bague Cartier.")
    }

    func testAWordInsideALinkOrAnAddressIsNeverACandidate() {
        XCTAssertEqual(candidates("Va sur quartier.fr ou écris à quartier@mail.com"), [])
    }

    func testAnOrdinarySentenceHasNoCandidate() {
        XCTAssertEqual(candidates("On se voit demain pour le déjeuner."), [])
    }

    func testTheUserVocabularyComesFirst() {
        let entries = NameLexicon.entries(userTerms: ["Cartié"])
        XCTAssertEqual(entries.first?.name, "Cartié")
        XCTAssertEqual(entries.first?.hint, NameLexicon.userTermHint)
    }

    // MARK: - Pass

    func testTheNameIsWrittenWhenTheModelChoosesIt() async {
        let arbiter = ScriptedArbiter()
        arbiter.answers["Cartier"] = true
        let outcome = await ContextualNamePass.run("Une bague quartier. On se voit ce soir.",
                                                   lexicon: lexicon, arbiter: arbiter, budget: 3)
        XCTAssertEqual(outcome.text, "Une bague Cartier. On se voit ce soir.")
        XCTAssertEqual(outcome.replaced, 1)
        // The model judges the one sentence, with and without the name.
        XCTAssertEqual(arbiter.asked.first?.asHeard, "Une bague quartier.")
        XCTAssertEqual(arbiter.asked.first?.withName, "Une bague Cartier.")
    }

    func testTheWordStaysWhenTheModelKeepsItOrCannotAnswer() async {
        let arbiter = ScriptedArbiter()
        arbiter.answers["Cartier"] = false
        var outcome = await ContextualNamePass.run("Le quartier latin.", lexicon: lexicon, arbiter: arbiter, budget: 3)
        XCTAssertEqual(outcome.text, "Le quartier latin.")
        arbiter.answers["Cartier"] = .some(nil)
        outcome = await ContextualNamePass.run("Le quartier latin.", lexicon: lexicon, arbiter: arbiter, budget: 3)
        XCTAssertEqual(outcome.text, "Le quartier latin.")
        XCTAssertEqual(outcome.replaced, 0)
    }

    func testNoBudgetMeansNoModelCall() async {
        let arbiter = ScriptedArbiter()
        arbiter.answers["Cartier"] = true
        let outcome = await ContextualNamePass.run("Une bague quartier.", lexicon: lexicon, arbiter: arbiter, budget: 0.5)
        XCTAssertEqual(outcome.text, "Une bague quartier.")
        XCTAssertTrue(arbiter.asked.isEmpty)
        XCTAssertEqual(outcome.candidates, 1)
    }

    func testAtMostTwoCandidatesAreAsked() async {
        let arbiter = ScriptedArbiter()
        let text = "Une bague quartier, une montre quartier et un collier quartier."
        let outcome = await ContextualNamePass.run(text, lexicon: lexicon, arbiter: arbiter, budget: 10)
        XCTAssertEqual(outcome.candidates, 3)
        XCTAssertEqual(outcome.asked, ContextualNamePass.maximumCandidates)
    }

    func testSeveralAcceptedNamesAreAllWritten() async {
        let arbiter = ScriptedArbiter()
        arbiter.answers["Cartier"] = true
        arbiter.answers["Apple"] = true
        let outcome = await ContextualNamePass.run("Une bague quartier et un Mac de chez appel.",
                                                   lexicon: lexicon, arbiter: arbiter, budget: 3)
        XCTAssertEqual(outcome.text, "Une bague Cartier et un Mac de chez Apple.")
    }

    // MARK: - Budget

    func testAShortDictationGetsTheFullBudget() {
        XCTAssertEqual(ContextualNamePass.budget(forCharacters: 60),
                       Double(ContextualNamePass.maximumCandidates) * ContextualNamePass.secondsPerCandidate,
                       accuracy: 0.001)
    }

    func testTheTightestLengthStillLeavesOneCandidateButNotTwo() {
        // Around 375 characters the watchdog is at its floor while the polish is
        // already long: the narrowest point of the budget.
        let budget = ContextualNamePass.budget(forCharacters: 375)
        XCTAssertGreaterThanOrEqual(budget, ContextualNamePass.secondsPerCandidate)
        XCTAssertLessThan(budget, 2 * ContextualNamePass.secondsPerCandidate)
    }

    // MARK: - Language gate (review of lot 1.12)

    private func policy(_ mode: TranscriptionLanguageMode, keyboard: SupportedLanguage) -> TranscriptionLanguagePolicy {
        TranscriptionLanguagePolicy(mode: mode, keyboardLanguage: keyboard, engine: .parakeet,
                                    modelIdentifier: "parakeet-tdt-0.6b-v3")
    }

    func testThePassRunsOnlyForFrenchDictation() {
        XCTAssertTrue(ContextualNamePass.runs(for: policy(.followKeyboard, keyboard: .french)))
        XCTAssertTrue(ContextualNamePass.runs(for: policy(.autoDetect, keyboard: .french)))
        XCTAssertTrue(ContextualNamePass.runs(for: policy(.explicit(.french), keyboard: .english)))
        XCTAssertFalse(ContextualNamePass.runs(for: policy(.followKeyboard, keyboard: .english)))
        XCTAssertFalse(ContextualNamePass.runs(for: policy(.explicit(.german), keyboard: .french)))
    }
}
