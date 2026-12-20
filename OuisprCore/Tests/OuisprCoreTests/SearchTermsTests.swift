// OuisprCore/Tests/OuisprCoreTests/SearchTermsTests.swift
// The History search engine, step 1 (study of 25 Nov 2026): several words in any
// order, plurals and conjugations, typos only when nothing else is found, highlights.
import XCTest
@testable import OuisprCore

final class SearchTermsTests: XCTestCase {

    private func record(_ text: String) -> TranscriptionRecord {
        TranscriptionRecord(text: text, language: "fr", durationSeconds: 3, sttProvider: "PK")
    }

    private func finds(_ text: String, _ query: String) -> Bool {
        TranscriptionSearch.matches(record(text), query: query)
    }

    // MARK: - Several words

    func testWordsInAnyOrder() {
        XCTAssertTrue(finds("Rappeler le plombier demain matin", "demain plombier"))
    }

    func testEveryWordMustBeFound() {
        XCTAssertFalse(finds("Rappeler le plombier demain matin", "plombier facture"))
    }

    func testWordsAcrossAnApostropheAndAHyphen() {
        XCTAssertTrue(finds("Rendez-vous à l'école", "vous ecole"))
    }

    func testRepeatedQueryWordCountsOnce() {
        XCTAssertTrue(finds("le devis", "devis devis"))
    }

    // MARK: - Plurals and conjugations

    func testPluralQueryFindsSingular() {
        XCTAssertTrue(finds("Envoyer la facture à Paul", "factures"))
    }

    func testSingularQueryFindsPlural() {
        XCTAssertTrue(finds("Classer les factures", "facture"))
    }

    func testParticipleFindsInfinitive() {
        XCTAssertTrue(finds("Il faut appeler le garage", "appelé"))
    }

    func testFeminineFindsMasculine() {
        XCTAssertTrue(finds("un rendez-vous important", "importante"))
    }

    func testShortWordsKeepTheirIdentity() {
        XCTAssertEqual(FrenchStem.stem("les"), "les")
        XCTAssertEqual(FrenchStem.stem("ses"), "ses")
    }

    // MARK: - Typos

    func testTypoFoundWhenNothingElseIs() {
        XCTAssertTrue(finds("Rappeler le plombier", "plombeir"))
    }

    func testTypoInAWordBeingTyped() {
        XCTAssertTrue(finds("Rappeler le plombier", "plonbi"))
    }

    func testTypoNotForgivenInShortWords() {
        XCTAssertFalse(finds("le chat dort", "chut"))
    }

    func testFirstLetterIsNeverATypo() {
        XCTAssertFalse(finds("une bonne raison", "maison"))
    }

    /// A query typed right is not diluted by near-spellings of other words.
    func testTyposOnlyWhenTheStrictPassFindsNothing() {
        let records = [record("acheter une maison"), record("la maizon du village")]
        XCTAssertEqual(TranscriptionSearch.filter(records, query: "maison").map(\.text), ["acheter une maison"])
        XCTAssertEqual(TranscriptionSearch.filter([record("la maizon du village")], query: "maison").count, 1,
                       "alone, the near-spelling is found")
    }

    func testEditDistance() {
        func distance(_ a: String, _ b: String) -> Int {
            SearchTerms.editDistance(Array(a.unicodeScalars), Array(b.unicodeScalars), limit: 3)
        }
        XCTAssertEqual(distance("plombier", "plombier"), 0)
        XCTAssertEqual(distance("plombier", "plombeir"), 1, "a swap is one edit")
        XCTAssertEqual(distance("plombier", "plombie"), 1)
        XCTAssertEqual(distance("plombier", "blombiez"), 2)
        XCTAssertEqual(distance("abc", "xyzuvw"), 4, "past the limit reads as limit + 1")
    }

    // MARK: - Highlights

    func testHighlightsTheWordsFound() {
        let text = "Rappeler le Plombier pour les factures"
        let words = SearchTerms(query: "plombier facture").highlights(in: text).map { String(text[$0]) }
        XCTAssertEqual(words, ["Plombier", "factures"])
    }

    func testNoHighlightForAnEmptyQuery() {
        XCTAssertTrue(SearchTerms(query: "  ").highlights(in: "Rappeler le plombier").isEmpty)
    }

    func testHighlightsAccentedWords() {
        let text = "à l'école"
        XCTAssertEqual(SearchTerms(query: "ecole").highlights(in: text).map { String(text[$0]) }, ["école"])
    }

    // MARK: - Listing

    func testListingSaysWhenTyposWereForgiven() {
        let cache = HistoryListingCache()
        let records = [record("Rappeler le plombier")]
        let strict = cache.listing(for: records, query: "plombier", now: Date(), windowDays: 7, unlimited: true)
        XCTAssertFalse(strict.tolerant)
        let tolerant = cache.listing(for: records, query: "plombeir", now: Date(), windowDays: 7, unlimited: true)
        XCTAssertTrue(tolerant.tolerant)
        XCTAssertEqual(tolerant.sections.flatMap(\.items).count, 1)
    }

    /// The audit of 3 Dec 2026 measured the old search at about 1 ms per keystroke
    /// on 1,000 records once cached. The word search must stay in that range: a
    /// generous ceiling here, to catch an order-of-magnitude regression, not to time.
    func testThousandsOfRecordsSearchQuickly() {
        let words = ["rappeler", "plombier", "facture", "école", "demain", "réunion", "budget",
                     "maman", "anniversaire", "voiture", "garage", "rendez-vous", "projet", "client"]
        let records = (0..<3_000).map { index in
            record((0..<30).map { words[($0 * 7 + index) % words.count] }.joined(separator: " ") + " n\(index)")
        }
        let cache = HistoryListingCache()
        _ = cache.listing(for: records, query: "", now: Date(), windowDays: 7, unlimited: true)
        let start = Date()
        for query in ["r", "re", "reu", "reun", "reuni", "reunio", "reunion", "reunion bud", "reunion budgte"] {
            _ = cache.listing(for: records, query: query, now: Date(), windowDays: 7, unlimited: true)
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 2.0)
    }
}

final class SemanticHistoryIndexTests: XCTestCase {

    func testCosineDistance() {
        XCTAssertEqual(SemanticHistoryIndex.cosineDistance([1, 0], [1, 0]), 0, accuracy: 1e-9)
        XCTAssertEqual(SemanticHistoryIndex.cosineDistance([1, 0], [0, 1]), 1, accuracy: 1e-9)
        XCTAssertEqual(SemanticHistoryIndex.cosineDistance([1, 0], [-1, 0]), 2, accuracy: 1e-9)
        XCTAssertEqual(SemanticHistoryIndex.cosineDistance([], []), 2)
        XCTAssertEqual(SemanticHistoryIndex.cosineDistance([0, 0], [1, 0]), 2)
    }

    func testLanguageOfAnAutoDetectedDictation() {
        XCTAssertEqual(SemanticHistoryIndex.language(forCode: "fr", text: ""), .french)
        XCTAssertEqual(SemanticHistoryIndex.language(forCode: "auto", text: ""), .french)
        XCTAssertEqual(SemanticHistoryIndex.language(forCode: "auto",
                                                     text: "Please call the plumber tomorrow morning about the invoice"),
                       .english)
    }

    func testShortQueryFindsNothing() async {
        let record = TranscriptionRecord(text: "Acheter un livre", language: "fr", durationSeconds: 3, sttProvider: "PK")
        let found = await SemanticHistoryIndex().nearest(to: "liv", in: [record])
        XCTAssertTrue(found.isEmpty)
    }

    /// Runs only where the system has the French sentence model (a Mac set up in
    /// French has it; the CI runner may not). Without it the index must find nothing,
    /// never fail.
    func testMeaningFindsADictationWithoutTheQueryWords() async throws {
        let index = SemanticHistoryIndex()
        let gift = TranscriptionRecord(text: "Acheter un livre pour l'anniversaire de ma mère",
                                       language: "fr", durationSeconds: 3, sttProvider: "PK")
        let car = TranscriptionRecord(text: "Faire la vidange de la voiture au garage",
                                      language: "fr", durationSeconds: 3, sttProvider: "PK")
        guard await index.isAvailable(languageCode: "fr") else {
            let found = await index.nearest(to: "cadeau pour maman", in: [gift, car])
            XCTAssertTrue(found.isEmpty)
            throw XCTSkip("No French sentence embedding on this machine.")
        }
        let found = await index.nearest(to: "cadeau pour maman", in: [gift, car], limit: 1, maxDistance: 2)
        XCTAssertEqual(found, [gift.id])
    }
}
