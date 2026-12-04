import XCTest
@testable import OuisprCore

/// The confusion list Alex validated on 3 Dec 2026: each rule with a sentence it
/// fixes and the sentence its guard keeps.
final class ConfusionRulesTests: XCTestCase {

    /// A stand-in for the trie: just the words these tests look up.
    private static let words: Set<String> = [
        "demande", "demandé", "mange", "mangé", "manger", "envie", "envié", "hâte", "hâté",
        "marre", "marré", "entre", "entré", "passer", "marché", "marcher", "payé", "payer",
        "trouve", "trouvé", "pense", "pensé", "fumée", "fumer", "invité", "inviter",
        "arrivée", "arriver", "côté"
    ]

    private func fix(
        _ word: String, after previous: String?, _ beforePrevious: String? = nil,
        start: Bool = false, punctuation: Bool = false
    ) -> String? {
        ContextOverride.correction(
            for: word, after: previous, beforePrevious: beforePrevious,
            atSentenceStart: start, committedByPunctuation: punctuation,
            languageCode: "fr", isWord: { Self.words.contains($0) }
        )
    }

    private func phrase(_ context: String) -> String? {
        guard let fix = PhraseConfusion.correction(context: context, languageCode: "fr") else { return nil }
        XCTAssertTrue(context.hasSuffix(fix.original))
        return String(context.dropLast(fix.original.count)) + fix.replacement
    }

    // MARK: - Apostrophes

    func testTas() {
        XCTAssertEqual(fix("Tas", after: nil, start: true), "T'as")
        XCTAssertEqual(fix("tas", after: "mais"), "t'as")
        XCTAssertNil(fix("tas", after: "un"))
        XCTAssertNil(fix("tas", after: "énorme"))
    }

    func testTaMa() {
        XCTAssertEqual(fix("ta", after: "on"), "t'a")
        XCTAssertEqual(fix("ma", after: "il"), "m'a")
        XCTAssertEqual(fix("ma", after: "qui"), "m'a")
        XCTAssertEqual(fix("ma", after: "ne"), "m'a")
        XCTAssertNil(fix("ma", after: "avec"))
        XCTAssertNil(fix("ta", after: "est"))
    }

    func testLaParticiple() {
        XCTAssertEqual(phrase("il la vu"), "il l'a vu")
        XCTAssertEqual(phrase("Elle la aimé"), "Elle l'a aimé")
        XCTAssertEqual(phrase("on la fini"), "on l'a fini")
        XCTAssertNil(phrase("il la dit"))
        XCTAssertNil(phrase("il la fait"))
        XCTAssertNil(phrase("il la lui"))
        XCTAssertNil(phrase("il la tue"))
        XCTAssertNil(phrase("il la voit"))
        XCTAssertNil(phrase("prends la vu"))
    }

    func testSesCes() {
        XCTAssertEqual(fix("ses", after: "Elle"), "s'est")
        XCTAssertEqual(phrase("ces pas"), "c'est pas")
        XCTAssertEqual(phrase("Ces bon"), "C'est bon")
        XCTAssertNil(phrase("ces gens"))
        XCTAssertNil(phrase("ces très"))
        XCTAssertNil(fix("ses", after: "avec"))
    }

    // MARK: - Accents

    func testAIsA() {
        XCTAssertEqual(phrase("a cause"), "à cause")
        XCTAssertEqual(phrase("A demain"), "À demain")
        XCTAssertEqual(phrase("on se voit a bientôt"), "on se voit à bientôt")
        XCTAssertEqual(phrase("a peu près"), "à peu près")
        XCTAssertNil(phrase("il a demain"))
        XCTAssertNil(phrase("il a la clé"))
        XCTAssertEqual(fix("à", after: "il"), "a")
    }

    func testOu() {
        XCTAssertEqual(phrase("Ou est"), "Où est")
        XCTAssertEqual(phrase("Bon. Ou es"), "Bon. Où es")
        XCTAssertNil(phrase("Ou tu"))
        XCTAssertNil(phrase("toi ou est"))
        XCTAssertEqual(fix("ou", after: "par"), "où")
        XCTAssertEqual(fix("d'ou", after: nil), "d'où")
    }

    func testParticipleAfterAvoir() {
        XCTAssertEqual(fix("demande", after: "j'ai"), "demandé")
        XCTAssertEqual(fix("manger", after: "j'ai"), "mangé")
        XCTAssertEqual(fix("mange", after: "a", "il"), "mangé")
        XCTAssertEqual(fix("trouve", after: "avons"), "trouvé")
        XCTAssertNil(fix("envie", after: "j'ai"))
        XCTAssertNil(fix("hâte", after: "j'ai"))
        XCTAssertNil(fix("marre", after: "ai"))
        XCTAssertNil(fix("entre", after: "j'ai"))
        XCTAssertNil(fix("mange", after: "a"), "« a » alone may be « à »")
        XCTAssertNil(fix("mange", after: "a", "y"), "« il y a » is not a perfect tense")
    }

    func testInfinitive() {
        XCTAssertEqual(fix("mangé", after: "pour"), "manger")
        XCTAssertEqual(fix("payé", after: "va"), "payer")
        XCTAssertEqual(fix("mangé", after: "peux"), "manger")
        XCTAssertEqual(fix("mangé", after: "à"), "manger")
        XCTAssertNil(fix("marché", after: "de"))
        XCTAssertNil(fix("marché", after: "pour"))
        XCTAssertNil(fix("côté", after: "à"))
        XCTAssertNil(fix("invité", after: "pour"))
        XCTAssertNil(fix("fumée", after: "sans"))
        XCTAssertEqual(fix("arrivée", after: "doit"), "arriver")
    }

    // MARK: - Homophones

    func testEtIsEst() {
        XCTAssertEqual(phrase("il et parti"), "il est parti")
        XCTAssertEqual(phrase("Elle et belle"), "Elle est belle")
        XCTAssertNil(phrase("elle et moi"))
        XCTAssertNil(phrase("il et son"))
        XCTAssertNil(phrase("ça et là"))
        XCTAssertNil(phrase("elle et Paul"))
        XCTAssertNil(phrase("Paul et parti"))
    }

    func testPluralVerbs() {
        XCTAssertEqual(fix("on", after: "ils"), "ont")
        XCTAssertEqual(fix("son", after: "elles"), "sont")
        XCTAssertNil(fix("on", after: "et"))
        XCTAssertNil(fix("son", after: "avec"))
    }

    func testCeSe() {
        XCTAssertEqual(fix("ce", after: "il"), "se")
        XCTAssertEqual(fix("ce", after: "ne"), "se")
        XCTAssertNil(fix("ce", after: "est"))
        XCTAssertEqual(phrase("se que"), "ce que")
        XCTAssertEqual(phrase("Se qui"), "Ce qui")
        XCTAssertEqual(phrase("tout se qu'il"), "tout ce qu'il")
        XCTAssertNil(phrase("il se quitte"))
    }

    func testCaIsCa() {
        XCTAssertEqual(fix("ca", after: nil), "ça")
        XCTAssertEqual(fix("Ca", after: nil, start: true), "Ça")
        XCTAssertNil(fix("CA", after: "le"))
    }

    func testPeut() {
        XCTAssertEqual(fix("peu", after: "il"), "peut")
        XCTAssertEqual(fix("peu", after: "je"), "peux")
        XCTAssertEqual(fix("peu", after: "ne", "on"), "peut")
        XCTAssertEqual(fix("peut", after: "un"), "peu")
        XCTAssertNil(fix("peu", after: "un"))
        XCTAssertNil(fix("peu", after: "très"))
    }

    // MARK: - Additions

    func testTuAsTuEs() {
        XCTAssertEqual(fix("a", after: "tu"), "as")
        XCTAssertEqual(fix("est", after: "tu"), "es")
        XCTAssertEqual(fix("et", after: "Tu"), "es")
    }

    func testQuantMesNi() {
        XCTAssertEqual(phrase("quand à"), "quant à")
        XCTAssertEqual(phrase("Quand aux"), "Quant aux")
        XCTAssertEqual(phrase("mes il"), "mais il")
        XCTAssertEqual(phrase("Mes j'ai"), "Mais j'ai")
        XCTAssertNil(phrase("mes amis"))
        XCTAssertEqual(fix("ni", after: "il"), "n'y")
        XCTAssertNil(fix("ni", after: "ni"))
    }

    func testLaAtEndOfSentence() {
        XCTAssertEqual(fix("la", after: "suis", punctuation: true), "là")
        XCTAssertNil(fix("la", after: "suis"), "« je suis la reine »")
        XCTAssertNil(fix("la", after: "vois", punctuation: true))
    }

    // MARK: - Shape

    func testPhraseNeedsSingleSpaces() {
        XCTAssertNil(phrase("ces, pas"))
        XCTAssertNil(phrase("ces  pas"))
        XCTAssertNil(phrase("ces pas "), "the caret must end the word")
    }

    func testLongContextReadsOnlyItsEnd() {
        let long = String(repeating: "Bon alors je pense que tu as raison. ", count: 40)
        XCTAssertEqual(phrase(long + "ces pas"), long + "c'est pas")
        XCTAssertEqual(phrase(long + "Ou est"), long + "Où est")
    }

    func testOtherLanguagesUntouched() {
        XCTAssertNil(PhraseConfusion.correction(context: "ces pas", languageCode: "en"))
        XCTAssertNil(ContextOverride.correction(for: "ca", after: nil, languageCode: "en"))
    }
}
