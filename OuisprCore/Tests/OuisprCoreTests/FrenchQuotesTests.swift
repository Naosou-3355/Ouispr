import XCTest
@testable import OuisprCore

/// The « " » key in French: « » with no-break spaces, from the text before the cursor.
final class FrenchQuotesTests: XCTestCase {

    /// The text after typing « " » at the end of `context`.
    private func type(_ context: String) -> String {
        guard let edit = FrenchQuotes.edit(context: context, languageCode: "fr") else { return context + "\"" }
        return String(context.dropLast(edit.deleteBefore)) + edit.text
    }

    func testOpensAtABoundary() {
        XCTAssertEqual(type(""), "«\u{00A0}")
        XCTAssertEqual(type("Il a dit "), "Il a dit «\u{00A0}")
        XCTAssertEqual(type("Fin.\n"), "Fin.\n«\u{00A0}")
        XCTAssertEqual(type("("), "(«\u{00A0}")
    }

    func testClosesAnOpenQuote() {
        XCTAssertEqual(type("Il a dit «\u{00A0}oui"), "Il a dit «\u{00A0}oui\u{00A0}»")
        XCTAssertEqual(type("«\u{00A0}Oui."), "«\u{00A0}Oui.\u{00A0}»")
        XCTAssertEqual(type("«\u{00A0}oui "), "«\u{00A0}oui\u{00A0}»", "the typed space becomes the no-break one")
    }

    func testOpensAgainOnceClosed() {
        XCTAssertEqual(type("«\u{00A0}oui\u{00A0}» et "), "«\u{00A0}oui\u{00A0}» et «\u{00A0}")
    }

    func testAQuoteNeverStaysOpenAcrossParagraphs() {
        XCTAssertEqual(type("«\u{00A0}oui\nnon"), "«\u{00A0}oui\nnon\"")
    }

    func testKeepsTheStraightQuote() {
        XCTAssertEqual(type("un écran 15"), "un écran 15\"")
        XCTAssertEqual(type("«\u{00A0}un écran 15"), "«\u{00A0}un écran 15\"", "inches, even inside a quote")
        XCTAssertEqual(type("mot"), "mot\"", "nothing to close")
        XCTAssertEqual(type("https://exemple.fr/?q="), "https://exemple.fr/?q=\"")
        XCTAssertEqual(type("«\u{00A0}nom@exemple.fr"), "«\u{00A0}nom@exemple.fr\"")
    }

    func testOtherLanguagesUntouched() {
        XCTAssertNil(FrenchQuotes.edit(context: "He said ", languageCode: "en"))
    }

    func testLongContextReadsOnlyItsEnd() {
        let long = String(repeating: "Une phrase sans guillemets. ", count: 100)
        XCTAssertEqual(type(long), long + "«\u{00A0}")
        XCTAssertEqual(type(long + "«\u{00A0}oui"), long + "«\u{00A0}oui\u{00A0}»")
    }
}
