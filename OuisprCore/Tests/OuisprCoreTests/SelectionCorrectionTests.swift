// OuisprCore/Tests/OuisprCoreTests/SelectionCorrectionTests.swift
// When a selected word gets the keep / correct / memorize strip (lot 1.0).
import XCTest
@testable import OuisprCore

final class SelectionCorrectionTests: XCTestCase {

    private func proposal(_ term: String, _ answer: String?) -> String? {
        SelectionCorrection.proposal(for: term) { _ in answer }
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
        _ = SelectionCorrection.proposal(for: "Cartié") { asked.append($0); return nil }
        XCTAssertEqual(asked, ["Cartié"])
    }
}
