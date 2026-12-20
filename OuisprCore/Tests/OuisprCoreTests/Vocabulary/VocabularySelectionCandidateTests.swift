// OuisprCore/Tests/OuisprCoreTests/Vocabulary/VocabularySelectionCandidateTests.swift
// When the keyboard offers « Ajouter au vocabulaire + » for a selection (lot 1.10).
import XCTest
@testable import OuisprCore

final class VocabularySelectionCandidateTests: XCTestCase {

    private func term(_ selection: String?, secure: Bool = false, existing: [String] = []) -> String? {
        VocabularySelectionCandidate.term(fromSelection: selection, isSecure: secure, existingTerms: existing)
    }

    func testOneToThreeWordsAreOfferedWithTheirCase() {
        XCTAssertEqual(term("Ouispr"), "Ouispr")
        XCTAssertEqual(term("Claude Code"), "Claude Code")
        XCTAssertEqual(term("Jean Pierre Durand"), "Jean Pierre Durand")
        XCTAssertNil(term("un deux trois quatre"))
    }

    func testEdgePunctuationIsStrippedAndInnerPunctuationKept() {
        XCTAssertEqual(term(" Pivi, "), "Pivi")
        XCTAssertEqual(term("« Ouispr »."), "Ouispr")
        XCTAssertEqual(term("l'ampli"), "l'ampli")
        XCTAssertEqual(term("Node.js"), "Node.js")
        XCTAssertEqual(term("C++"), "C++")
        XCTAssertEqual(term("Claude   Code"), "Claude Code", "inner whitespace collapses to one space")
    }

    func testNothingOrBlankIsNotOffered() {
        XCTAssertNil(term(nil))
        XCTAssertNil(term(""))
        XCTAssertNil(term("   "))
        XCTAssertNil(term("..."))
    }

    func testLengthIsCappedAtFortyCharacters() {
        XCTAssertNotNil(term(String(repeating: "a", count: 40)))
        XCTAssertNil(term(String(repeating: "a", count: 41)))
    }

    func testLinksAndAddressesAreNotOffered() {
        XCTAssertNil(term("https://ouispr.app"))
        XCTAssertNil(term("www.ouispr.fr"))
        XCTAssertNil(term("ouispr.com"))
        XCTAssertNil(term("pivi.fr/contact"))
        XCTAssertNil(term("pierre@pivi.solutions"))
        XCTAssertNil(term("@pivi"))
    }

    func testNumbersAreNotOffered() {
        XCTAssertNil(term("2026"))
        XCTAssertNil(term("12h30"))
        XCTAssertNil(term("06 12 34 56"))
        XCTAssertNil(term("a"), "a single letter is not a term")
        XCTAssertEqual(term("COVID-19"), "COVID-19")
    }

    func testMultiLineSelectionsAreNotOffered() {
        XCTAssertNil(term("Pivi\nOuispr"))
        XCTAssertNil(term("Pivi\r\n"))
        XCTAssertNil(term("Pivi\u{2028}Ouispr"))
    }

    func testATermAlreadyStoredIsNotOfferedIgnoringCase() {
        XCTAssertNil(term("ouispr", existing: ["Ouispr"]))
        XCTAssertNil(term("Ouispr,", existing: ["OUISPR"]))
        XCTAssertEqual(term("Ouispr", existing: ["Pivi"]), "Ouispr")
    }

    func testASecureFieldNeverOffers() {
        XCTAssertNil(term("Ouispr", secure: true))
    }
}
