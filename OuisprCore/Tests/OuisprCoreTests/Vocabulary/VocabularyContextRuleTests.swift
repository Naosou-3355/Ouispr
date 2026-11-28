// OuisprCore/Tests/OuisprCoreTests/Vocabulary/VocabularyContextRuleTests.swift
// Conditional vocabulary rules (lot 1.12): a variant applies only near a context word.
import XCTest
@testable import OuisprCore

final class VocabularyContextRuleTests: XCTestCase {

    private func entry(_ term: String, _ variants: [String], context: [String] = []) -> VocabularyEntry {
        guard let entry = VocabularyEntry(term: term, variants: variants, contextWords: context) else {
            XCTFail("entry \(term) should be constructible")
            // Force unwrap justified: a short non-empty literal term cannot make
            // `init?` return nil; the test has already failed above.
            // swiftlint:disable:next force_unwrapping
            return VocabularyEntry(term: "fallback")!
        }
        return entry
    }

    private var cartier: VocabularyEntry {
        entry("Cartier", ["quartier"], context: ["bague", "montre", "bijou", "bracelet"])
    }

    func testTheVariantIsReplacedNextToAContextWord() {
        XCTAssertEqual(VocabularyReplacer.apply("Une bague quartier.", entries: [cartier]),
                       "Une bague Cartier.")
    }

    func testTheVariantStaysWithoutAContextWord() {
        let raw = "On se retrouve dans le quartier ce soir."
        XCTAssertEqual(VocabularyReplacer.apply(raw, entries: [cartier]), raw)
    }

    func testAContextWordAfterTheMatchCounts() {
        XCTAssertEqual(VocabularyReplacer.apply("Chez quartier, la montre est chère.", entries: [cartier]),
                       "Chez Cartier, la montre est chère.")
    }

    func testCaseAccentsAndPluralDoNotHideTheContext() {
        let accented = entry("Cartier", ["quartier"], context: ["bijou"])
        XCTAssertEqual(VocabularyReplacer.apply("Des BIJOUX de quartier", entries: [accented]),
                       "Des BIJOUX de Cartier")
        let withAccent = entry("Cartier", ["quartier"], context: ["créateur"])
        XCTAssertEqual(VocabularyReplacer.apply("Un createur comme quartier", entries: [withAccent]),
                       "Un createur comme Cartier")
    }

    func testALongerWordIsNotTheContextWord() {
        // « montrer » is not « montre ».
        let raw = "Je vais te montrer le quartier."
        XCTAssertEqual(VocabularyReplacer.apply(raw, entries: [cartier]), raw)
    }

    func testAContextWordTooFarAwayDoesNotCount() {
        let raw = "J'ai acheté une bague hier puis on a marché longtemps avant de rentrer tranquillement dans le quartier."
        XCTAssertEqual(VocabularyReplacer.apply(raw, entries: [cartier]), raw)
    }

    func testAMultiWordContextMustAppearAsASequence() {
        let rule = entry("Cartier", ["quartier"], context: ["montre de luxe"])
        XCTAssertEqual(VocabularyReplacer.apply("Une montre de luxe quartier", entries: [rule]),
                       "Une montre de luxe Cartier")
        let raw = "Une montre pas de luxe du quartier"
        XCTAssertEqual(VocabularyReplacer.apply(raw, entries: [rule]), raw)
    }

    func testAConditionalRuleNeverTouchesALink() {
        let raw = "La bague est sur quartier.fr et @quartier"
        XCTAssertEqual(VocabularyReplacer.apply(raw, entries: [cartier]), raw)
    }

    func testConditionalAndUnconditionalEntriesWorkSideBySide() {
        let entries = [entry("Kubernetes", ["cubernetes"]), cartier]
        XCTAssertEqual(VocabularyReplacer.apply("Une bague quartier et cubernetes.", entries: entries),
                       "Une bague Cartier et Kubernetes.")
        XCTAssertEqual(VocabularyReplacer.apply("Le quartier et cubernetes.", entries: entries),
                       "Le quartier et Kubernetes.")
    }

    func testTheRuleIsIdempotent() {
        let once = VocabularyReplacer.apply("Une bague quartier, une montre quartier.", entries: [cartier])
        XCTAssertEqual(once, "Une bague Cartier, une montre Cartier.")
        XCTAssertEqual(VocabularyReplacer.apply(once, entries: [cartier]), once)
    }

    func testAnEntryWithoutContextStillAppliesEverywhere() {
        let plain = entry("Kubernetes", ["cubernetes"])
        XCTAssertEqual(VocabularyReplacer.apply("On déploie sur cubernetes.", entries: [plain]),
                       "On déploie sur Kubernetes.")
    }
}
