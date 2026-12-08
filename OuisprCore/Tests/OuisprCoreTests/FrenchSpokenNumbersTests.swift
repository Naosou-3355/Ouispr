// OuisprCore/Tests/OuisprCoreTests/FrenchSpokenNumbersTests.swift
// Spelled-out French numbers written as digits (Alex, 8 Dec 2026). The sentences
// come from Alex's own dictations (collections of 27 Nov and 4 Dec 2026).

import XCTest
@testable import OuisprCore

final class FrenchSpokenNumbersTests: XCTestCase {

    private func digits(_ text: String) -> String {
        FrenchSpokenNumbers.digits(in: text)
    }

    private let narrow = "\u{202F}"

    // MARK: - Numbers

    func testSimpleNumbers() {
        XCTAssertEqual(digits("Le clavier met deux secondes à apparaître"), "Le clavier met 2 secondes à apparaître")
        XCTAssertEqual(digits("ils n'ont pas répondu depuis dix jours"), "ils n'ont pas répondu depuis 10 jours")
        XCTAssertEqual(digits("Deux semaines de retard"), "2 semaines de retard")
        XCTAssertEqual(digits("GTA six, comment supprimer"), "GTA 6, comment supprimer")
    }

    func testCompoundNumbers() {
        XCTAssertEqual(digits("dix-sept"), "17")
        XCTAssertEqual(digits("vingt-quatre"), "24")
        XCTAssertEqual(digits("vingt et un"), "21")
        XCTAssertEqual(digits("vingt-et-un"), "21")
        XCTAssertEqual(digits("soixante et onze ans"), "71 ans")
        XCTAssertEqual(digits("soixante-dix-neuf"), "79")
        XCTAssertEqual(digits("quatre-vingts"), "80")
        XCTAssertEqual(digits("quatre-vingt-un"), "81")
        XCTAssertEqual(digits("quatre-vingt-dix-sept"), "97")
        XCTAssertEqual(digits("quatre vingt dix"), "90")
    }

    func testHundredsAndThousands() {
        XCTAssertEqual(digits("cent euros"), "100 euros")
        XCTAssertEqual(digits("deux cents"), "200")
        XCTAssertEqual(digits("trois mille euros"), "3000 euros")
        XCTAssertEqual(digits("deux mille vingt-six"), "2026")
        XCTAssertEqual(digits("cent vingt-cinq mille"), "125\(narrow)000")
        XCTAssertEqual(digits("un million deux cent mille"), "1\(narrow)200\(narrow)000")
    }

    func testNumbersJoinedByWordsStaySeparate() {
        XCTAssertEqual(digits("trois ou quatre tickets"), "3 ou 4 tickets")
        XCTAssertEqual(digits("de trois à cinq personnes"), "de 3 à 5 personnes")
        XCTAssertEqual(digits("trois et quatre"), "3 et 4")
        XCTAssertEqual(digits("un ou deux"), "1 ou 2")
    }

    // MARK: - Times and percentages

    func testTimes() {
        XCTAssertEqual(digits("on se retrouve à dix-huit heures trente"), "on se retrouve à 18h30")
        XCTAssertEqual(digits("c'est vingt heures, vingt heures quinze"), "c'est 20 heures, 20h15")
        XCTAssertEqual(digits("sois là avant huit heures."), "sois là avant 8h.")
        XCTAssertEqual(digits("à neuf heures"), "à 9h")
        XCTAssertEqual(digits("huit heures cinq"), "8h05")
        XCTAssertEqual(digits("dix-huit heures et demie"), "18h30")
        XCTAssertEqual(digits("une heure trente"), "1h30")
        XCTAssertEqual(digits("deux heures de route"), "2 heures de route")
        XCTAssertEqual(digits("deux heures dix minutes"), "2 heures 10 minutes")
    }

    func testPercentages() {
        XCTAssertEqual(digits("quatre-vingt-dix-sept pour cent"), "97\(narrow)%")
        XCTAssertEqual(digits("cent pour cent"), "100\(narrow)%")
        XCTAssertEqual(digits("90 pour cent du temps"), "90\(narrow)% du temps")
    }

    // MARK: - What stays in letters

    func testArticlesStayInLetters() {
        XCTAssertEqual(digits("un plan B"), "un plan B")
        XCTAssertEqual(digits("une idée"), "une idée")
        XCTAssertEqual(digits("un à un"), "un à un")
    }

    func testNeufMeaningNewStaysInLetters() {
        XCTAssertEqual(digits("un téléphone neuf que j'ai"), "un téléphone neuf que j'ai")
        XCTAssertEqual(digits("quoi de neuf ?"), "quoi de neuf ?")
        XCTAssertEqual(digits("les neuf personnes"), "les 9 personnes")
        XCTAssertEqual(digits("neuf jours"), "9 jours")
    }

    func testIdiomsStayInLetters() {
        XCTAssertEqual(digits("un petit verre tous les trois ?"), "un petit verre tous les trois ?")
        XCTAssertEqual(digits("tous les deux"), "tous les deux")
        XCTAssertEqual(digits("une fois tous les deux jours"), "une fois tous les 2 jours")
        XCTAssertEqual(digits("mille fois merci"), "mille fois merci")
        XCTAssertEqual(digits("c'est à deux pas"), "c'est à deux pas")
    }

    func testNumbersBackToBackStayInLetters() {
        XCTAssertEqual(digits("deux trois choses"), "deux trois choses")
    }

    func testWordsThatOnlyContainANumberAreLeftAlone() {
        XCTAssertEqual(digits("un deux-roues"), "un deux-roues")
        XCTAssertEqual(digits("le deuxième"), "le deuxième")
        XCTAssertEqual(digits("Ils ont centralisé"), "Ils ont centralisé")
    }

    func testLinksAreLeftAlone() {
        XCTAssertEqual(digits("va sur trois.fr"), "va sur trois.fr")
        XCTAssertEqual(digits("écris à deux@exemple.com"), "écris à deux@exemple.com")
    }

    func testTextWithoutNumbersIsUnchanged() {
        let text = "Bonjour, je voulais te dire merci."
        XCTAssertEqual(digits(text), text)
    }

    // MARK: - Through DictationTail

    private func policy(_ keyboard: SupportedLanguage, mode: TranscriptionLanguageMode = .followKeyboard) -> TranscriptionLanguagePolicy {
        TranscriptionLanguagePolicy(mode: mode, keyboardLanguage: keyboard, engine: .parakeet,
                                    modelIdentifier: "parakeet")
    }

    func testFrenchDictationGetsDigitsAndTheTail() {
        XCTAssertEqual(DictationTail.apply("Il reste deux trucs", policy: policy(.french)), "Il reste 2 trucs. ")
    }

    func testEnglishDictationIsLeftAlone() {
        XCTAssertEqual(DictationTail.apply("I have six cats", policy: policy(.english)), "I have six cats. ")
    }
}
