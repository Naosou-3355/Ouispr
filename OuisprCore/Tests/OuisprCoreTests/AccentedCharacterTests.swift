// OuisprCore/Tests/OuisprCoreTests/AccentedCharacterTests.swift
import XCTest
@testable import OuisprCore

final class AccentedCharacterTests: XCTestCase {

    func testEMapsToFourAccentedVariants() {
        let accents = AccentedCharacters.accents(for: "e")
        XCTAssertNotNil(accents)
        // Apple's French set: é è ê ë first, then ę ė ē.
        XCTAssertEqual(accents?.count, 7)
        XCTAssertEqual(accents?.prefix(4), ["\u{00E9}", "\u{00E8}", "\u{00EA}", "\u{00EB}"])
    }

    func testAMapsToFourAccentedVariants() {
        // Includes Spanish á (added in #82/#83 alongside Spanish support).
        let accents = AccentedCharacters.accents(for: "a")
        XCTAssertNotNil(accents)
        XCTAssertEqual(accents?.count, 8)
        XCTAssertEqual(accents?.prefix(3), ["\u{00E0}", "\u{00E2}", "\u{00E6}"])
        XCTAssertTrue(accents?.contains("\u{00E1}") ?? false)
    }

    func testCMapsTo1Variant() {
        let accents = AccentedCharacters.accents(for: "c")
        XCTAssertNotNil(accents)
        XCTAssertEqual(accents?.first, "\u{00E7}")
    }

    func testZHasNoAccentedVariants() {
        let accents = AccentedCharacters.accents(for: "z")
        XCTAssertNil(accents)
    }

    func testLookupIsCaseInsensitive() {
        let lowercaseResult = AccentedCharacters.accents(for: "e")
        let uppercaseResult = AccentedCharacters.accents(for: "E")
        XCTAssertEqual(lowercaseResult, uppercaseResult)
    }

    func testUMapsToFourVariants() {
        // Includes Spanish ú (added in #82/#83).
        let accents = AccentedCharacters.accents(for: "u")
        XCTAssertNotNil(accents)
        XCTAssertEqual(accents?.prefix(4), ["\u{00F9}", "\u{00FB}", "\u{00FC}", "\u{00FA}"])
    }

    func testIMapsToThreeVariants() {
        // Includes Spanish í (added in #82/#83).
        let accents = AccentedCharacters.accents(for: "i")
        XCTAssertNotNil(accents)
        XCTAssertEqual(accents?.prefix(2), ["\u{00EE}", "\u{00EF}"])
        XCTAssertTrue(accents?.contains("\u{00ED}") ?? false)
    }

    func testOMapsToThreeVariants() {
        // Includes Spanish ó (added in #82/#83).
        let accents = AccentedCharacters.accents(for: "o")
        XCTAssertNotNil(accents)
        // ô then œ, as on Apple's French keyboard; Spanish ó kept.
        XCTAssertEqual(accents?.prefix(2), ["\u{00F4}", "\u{0153}"])
        XCTAssertTrue(accents?.contains("\u{00F3}") ?? false)
    }

    func testYMapsTo1Variant() {
        let accents = AccentedCharacters.accents(for: "y")
        XCTAssertNotNil(accents)
        XCTAssertEqual(accents, ["\u{00FF}"])
    }

    func testNMapsTo1Variant() {
        let accents = AccentedCharacters.accents(for: "n")
        XCTAssertNotNil(accents)
        XCTAssertEqual(accents?.first, "\u{00F1}")
    }

    func testSMapsToEszettForGerman() {
        // Long-press `s` exposes ß so German users can override autocorrect
        // (surnames `Weiss`/`Strauss`, Swiss spelling, code-switching).
        let accents = AccentedCharacters.accents(for: "s")
        XCTAssertEqual(accents, ["\u{00DF}"])
    }
}
