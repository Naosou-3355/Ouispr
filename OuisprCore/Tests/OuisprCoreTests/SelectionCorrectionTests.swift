// OuisprCore/Tests/OuisprCoreTests/SelectionCorrectionTests.swift
// When a selected word gets the keep / correct / memorize strip (lot 1.0).
import XCTest
@testable import OuisprCore

final class SelectionCorrectionTests: XCTestCase {

    private func proposal(_ term: String, _ answer: String?) -> String? {
        SelectionCorrection.proposal(for: term, selection: term) { _ in answer }
    }

    func testASingleWordWithADifferentCorrectionIsOffered() {
        XCTAssertEqual(proposal("Cartié", "Cartier"), "Cartier")
        XCTAssertEqual(proposal("paris", "Paris"), "Paris", "a capital letter is a correction")
    }

    func testNothingWhenTheCheckerHasNothingOrTheSameWord() {
        XCTAssertNil(proposal("Cartier", nil))
        XCTAssertNil(proposal("Cartier", "Cartier"))
        XCTAssertNil(proposal("Cartier", "  "))
    }

    func testOnlyOneWord() {
        XCTAssertNil(proposal("Jean Cartié", "Jean Cartier"))
        XCTAssertNil(proposal("", "x"))
    }

    func testNeverOnALinkAnAddressOrAPath() {
        XCTAssertNil(proposal("exemple.com", "exemple"))
        XCTAssertNil(proposal("nom@exemple.fr", "nom"))
        XCTAssertNil(proposal("~/Documents", "Documents"))
        XCTAssertNil(proposal("https://ouispr.app", "ouispr"))
    }

    func testTheCheckerIsAskedWithTheTermItself() {
        var asked: [String] = []
        _ = SelectionCorrection.proposal(for: "Cartié", selection: "Cartié") { asked.append($0); return nil }
        XCTAssertEqual(asked, ["Cartié"])
    }

    func testNeverOnAWordInsideALinkAnAddressOrAPath() {
        func inside(_ before: String, _ term: String, _ after: String) -> String? {
            SelectionCorrection.proposal(for: term, selection: term, before: before, after: after) { _ in "exemple" }
        }
        XCTAssertNil(inside("voir https://www.", "exmaple", ".com/page"))
        XCTAssertNil(inside("écrire à jean.", "dupnt", "@gmail.com"))
        XCTAssertNil(inside("dans ~/", "Documnets", "/notes"))
        XCTAssertNil(inside("", "exmaple", ".com"))
        XCTAssertEqual(inside("un ", "exmaple", " ici."), "exemple", "plain words around are fine")
        XCTAssertEqual(inside("un ", "exmaple", ", ici"), "exemple", "punctuation is not a link")
    }

    func testNeverInAnAddressField() {
        XCTAssertNil(SelectionCorrection.proposal(for: "exmaple", selection: "exmaple",
                                                  isAddressField: true) { _ in "exemple" })
    }

    func testOnlyWhenTheSelectionIsTheTermItself() {
        // The strip replaces the whole selection: "teh," would lose its comma.
        XCTAssertNil(SelectionCorrection.proposal(for: "teh", selection: "teh,") { _ in "the" })
        XCTAssertNil(SelectionCorrection.proposal(for: "teh", selection: " teh") { _ in "the" })
    }
}
