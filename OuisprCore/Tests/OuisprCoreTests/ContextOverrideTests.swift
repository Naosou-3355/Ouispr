import XCTest
@testable import OuisprCore

final class ContextOverrideTests: XCTestCase {

    private func fix(_ word: String, after previous: String?, _ lang: String = "fr") -> String? {
        ContextOverride.correction(for: word, after: previous, languageCode: lang)
    }

    func testSesAfterSubjectIsSEst() {
        XCTAssertEqual(fix("ses", after: "Elle"), "s'est")
        XCTAssertEqual(fix("ces", after: "il"), "s'est")
        XCTAssertEqual(fix("ses", after: "on"), "s'est")
    }

    func testPossessiveElsewhereIsKept() {
        XCTAssertNil(fix("ses", after: "avec"))
        XCTAssertNil(fix("ses", after: nil))
    }

    func testPluralSubjectIsLeftAlone() {
        XCTAssertNil(fix("ses", after: "ils"))
    }

    func testPrepositionAfterSubjectIsVerb() {
        XCTAssertEqual(fix("à", after: "il"), "a")
        XCTAssertEqual(fix("à", after: "elles"), "ont")
    }

    func testOtherLanguagesUntouched() {
        XCTAssertNil(fix("ses", after: "elle", "en"))
    }
}
