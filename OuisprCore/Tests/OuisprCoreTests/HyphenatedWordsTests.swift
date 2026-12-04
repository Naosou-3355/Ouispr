import XCTest
@testable import OuisprCore

/// The hyphenated words Alex validated on 4 Dec 2026, typed joined.
final class HyphenatedWordsTests: XCTestCase {

    private func fix(_ word: String, after previous: String? = "et") -> String? {
        ContextOverride.correction(for: word, after: previous, beforePrevious: nil, languageCode: "fr")
    }

    func testJoinedWithoutAccents() {
        XCTAssertEqual(fix("labas"), "là-bas")
        XCTAssertEqual(fix("peutetre"), "peut-être")
        XCTAssertEqual(fix("apresmidi"), "après-midi")
        XCTAssertEqual(fix("dismoi"), "dis-moi")
        XCTAssertEqual(fix("vasy"), "vas-y")
        XCTAssertEqual(fix("bellesoeur"), "belle-sœur")
    }

    func testJoinedWithAccentsOrApostrophes() {
        XCTAssertEqual(fix("làbas"), "là-bas")
        XCTAssertEqual(fix("peutêtre"), "peut-être")
        XCTAssertEqual(fix("cestadire"), "c'est-à-dire")
        XCTAssertEqual(fix("c'estàdire"), "c'est-à-dire")
        XCTAssertEqual(fix("c’estadire"), "c'est-à-dire")
        XCTAssertEqual(fix("aujourdhui"), "aujourd'hui")
        XCTAssertEqual(fix("chefdoeuvre"), "chef-d'œuvre")
    }

    func testQuestionsAndNumbers() {
        XCTAssertEqual(fix("yatil"), "y a-t-il")
        XCTAssertEqual(fix("questce"), "qu'est-ce")
        XCTAssertEqual(fix("estce"), "est-ce")
        XCTAssertEqual(fix("vaten"), "va-t'en")
        XCTAssertEqual(fix("vingtcinq"), "vingt-cinq")
        XCTAssertEqual(fix("quatrevingtdixneuf"), "quatre-vingt-dix-neuf")
        XCTAssertEqual(fix("soixantedouze"), "soixante-douze")
        XCTAssertEqual(fix("vingtetun"), "vingt et un")
    }

    func testCaseFollowsTheTypedWord() {
        XCTAssertEqual(fix("Labas", after: nil), "Là-bas")
        XCTAssertEqual(fix("Yatil", after: nil), "Y a-t-il")
        XCTAssertNil(fix("LABAS"), "all-caps tokens are left alone")
    }

    func testReformSpellingsHyphenated() {
        XCTAssertEqual(fix("weekend"), "week-end")
        XCTAssertEqual(fix("portemonnaie"), "porte-monnaie")
        XCTAssertEqual(fix("piquenique"), "pique-nique")
    }

    func testRealWordsAndCorrectSpellingsUntouched() {
        for word in ["pardessus", "parla", "entretemps", "plateforme", "extraterrestre", "email",
                     "basketball", "estelle", "là-bas", "aujourd'hui", "peut-être", "bas", "mais"] {
            XCTAssertNil(fix(word), word)
        }
    }

    func testOtherLanguagesUntouched() {
        XCTAssertNil(ContextOverride.correction(for: "labas", after: nil, languageCode: "es"))
    }

    func testEveryEntryIsAHyphenOrApostropheFix() {
        for (key, value) in HyphenatedWords.table {
            XCTAssertNotEqual(key, value)
            XCTAssertEqual(HyphenatedWords.fold(value).replacingOccurrences(of: "'", with: ""),
                           key.replacingOccurrences(of: "'", with: ""))
        }
    }
}

/// Elisions the contraction expander's prefixes do not cover (4 Dec 2026 check).
final class ElisionTableTests: XCTestCase {
    func testLongElisions() {
        let fix = { ContextOverride.correction(for: $0, after: "et", beforePrevious: nil, languageCode: "fr") }
        XCTAssertEqual(fix("jusqua"), "jusqu'à")
        XCTAssertEqual(fix("jusqu'a"), "jusqu'à")
        XCTAssertEqual(fix("lorsquil"), "lorsqu'il")
        XCTAssertEqual(fix("puisquon"), "puisqu'on")
        XCTAssertEqual(fix("Quelquun"), "Quelqu'un")
        XCTAssertEqual(fix("presquile"), "presqu'île")
        XCTAssertNil(fix("quelqu'un"))
        XCTAssertNil(fix("jusque"))
    }
}
