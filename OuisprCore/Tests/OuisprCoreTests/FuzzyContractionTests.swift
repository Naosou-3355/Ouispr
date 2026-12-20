import XCTest
@testable import OuisprCore

final class FuzzyContractionTests: XCTestCase {

    private let prefixes = ["l'", "d'", "c'", "j'", "n'", "s'", "m'", "t'", "qu'"]

    /// Scores measured on the 99,000-word French trie with the 1.1 scorer.
    private func trie(_ suffix: String) -> (word: String, score: Float)? {
        switch suffix {
        case "erzit", "etzit": return ("était", 0.20)
        case "zvais": return ("avais", 0.22)
        case "pses": return ("oses", 0.05)
        default: return nil
        }
    }

    private func candidate(_ word: String, whole: Float?) -> String? {
        FuzzyContraction.candidate(for: word, prefixes: prefixes, forms: FuzzyContraction.frenchForms,
                                   wholeWordScore: whole, scoredCorrection: trie)
    }

    func testTypoInsideCetaitBecomesCetait() {
        // "cerzit" -> trie alone: « ferait » at 0.17 (retour 8 d'Alex).
        XCTAssertEqual(candidate("cerzit", whole: 0.17), "c'était")
        XCTAssertEqual(candidate("cetzit", whole: 0.10), "c'était")
    }

    func testCapitalIsKept() {
        XCTAssertEqual(candidate("Cetzit", whole: 0.10), "C'était")
    }

    func testFormOutsideTheListIsRefused() {
        // « d'oses » is not a common contraction: the whole-word correction stands.
        XCTAssertNil(candidate("dpses", whole: 0.01))
    }

    func testWholeWordThatScoresHigherWins() {
        XCTAssertNil(candidate("cerzit", whole: 0.30))
    }

    func testTypedApostropheIsLeftToTheOtherPasses() {
        XCTAssertNil(candidate("c'etzit", whole: nil))
    }

    func testShortSuffixIsNotTried() {
        XCTAssertNil(FuzzyContraction.candidate(
            for: "jai", prefixes: prefixes, forms: FuzzyContraction.frenchForms,
            wholeWordScore: nil, scoredCorrection: { _ in ("ai", 1) }))
    }

    func testOtherPrefixWorks() {
        XCTAssertEqual(candidate("jzvais", whole: 0.05), "j'avais")
    }
}
