// OuisprCore/Tests/OuisprCoreTests/VocabularyCompletionsTests.swift
// Vocabulary terms in the keyboard's suggestion bar (lot 1.10).
import XCTest
@testable import OuisprCore

final class VocabularyCompletionsTests: XCTestCase {

    func testATermExtendingThePrefixTakesTheFirstSlotWithItsCasing() {
        XCTAssertEqual(
            VocabularyCompletions.merge(typedPrefix: "oui", terms: ["Ouispr"], completions: ["oui", "ouistiti", "ouie"]),
            ["Ouispr", "oui", "ouistiti"]
        )
    }

    func testNoTermLeavesTheCompletionsAlone() {
        XCTAssertEqual(
            VocabularyCompletions.merge(typedPrefix: "pa", terms: ["Ouispr"], completions: ["pas", "par", "pour", "peu"]),
            ["pas", "par", "pour"]
        )
    }

    func testOneLetterAndTheWholeTermOfferNothing() {
        XCTAssertNil(VocabularyCompletions.bestTerm(for: "o", in: ["Ouispr"]))
        XCTAssertNil(VocabularyCompletions.bestTerm(for: "ouispr", in: ["Ouispr"]))
    }

    func testTheShortestTermWinsAndMultiWordTermsAreSkipped() {
        XCTAssertEqual(VocabularyCompletions.bestTerm(for: "pi", in: ["Pivinette", "Pivi", "Pi Labs"]), "Pivi")
    }

    func testDiacriticsAndCaseAreIgnoredAndTheTermIsNotDuplicated() {
        XCTAssertEqual(
            VocabularyCompletions.merge(typedPrefix: "Ste", terms: ["Stéphane"], completions: ["stephane", "steak"]),
            ["Stéphane", "steak"]
        )
    }
}
