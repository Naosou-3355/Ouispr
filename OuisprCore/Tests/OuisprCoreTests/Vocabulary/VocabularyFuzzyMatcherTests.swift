// OuisprCore/Tests/OuisprCoreTests/Vocabulary/VocabularyFuzzyMatcherTests.swift
// What a term alone does: its close spellings, never a dictionary word (lot 1.10).
import XCTest
@testable import OuisprCore

final class VocabularyFuzzyMatcherTests: XCTestCase {

    /// A stand-in dictionary: the French and English words these tests use.
    private let dictionary: Set<String> = [
        "whisper", "pivot", "pivots", "le", "la", "les", "de", "et", "un", "une", "sur", "avec",
        "on", "a", "parlé", "projet", "j'utilise", "utilise", "pour", "dicter", "mes", "notes",
        "her", "kit", "cloud", "code", "envoie", "à", "demain", "matin", "rendez-vous", "ce",
        "texte", "est", "écrit", "avec", "bonjour", "merci", "ouvre", "l'app", "app", "pivoine"
    ]

    private func isKnown(_ word: String) -> Bool {
        dictionary.contains(word.lowercased())
    }

    private func entry(_ term: String, _ variants: [String] = []) -> VocabularyEntry {
        guard let entry = VocabularyEntry(term: term, variants: variants) else {
            preconditionFailure("test entry should be valid: \(term)")
        }
        return entry
    }

    private func fix(_ text: String, _ terms: [String]) -> String {
        VocabularyFuzzyMatcher.outcome(text, entries: terms.map { entry($0) }, isKnownWord: isKnown).text
    }

    // MARK: - Ouispr

    /// `ouisper` is one edit from `Ouispr` and no dictionary word: rewritten.
    /// `whisper` is an English word: kept — the user writes that variant down if
    /// Ouispr hears it that way (documented on `VocabularyFuzzyMatcher`).
    /// `wispeur` is three edits away and shares no phonetic key: kept.
    func testOuisprIsRecognisedOnlyFromItsUnknownCloseSpellings() {
        XCTAssertEqual(fix("j'utilise ouisper pour dicter", ["Ouispr"]), "j'utilise Ouispr pour dicter")
        XCTAssertEqual(fix("Ouisper pour dicter", ["Ouispr"]), "Ouispr pour dicter")
        XCTAssertEqual(fix("j'utilise whisper pour dicter", ["Ouispr"]), "j'utilise whisper pour dicter")
        XCTAssertEqual(fix("j'utilise wispeur", ["Ouispr"]), "j'utilise wispeur")
    }

    // MARK: - Pivi

    func testPivyBecomesPiviAndPivotNeverDoes() {
        XCTAssertEqual(fix("on a parlé de pivy et du pivot", ["Pivi"]), "on a parlé de Pivi et du pivot")
        // Even a dictionary that did not know `pivot` would not pair it: four letters
        // allow no edit distance at all.
        XCTAssertEqual(
            VocabularyFuzzyMatcher.outcome("pivot", entries: [entry("Pivi")], isKnownWord: { _ in false }).text,
            "pivot"
        )
        XCTAssertEqual(fix("pivo", ["Pivi"]), "pivo", "one edit at four letters is too loose")
    }

    // MARK: - Proper nouns and elisions

    func testACapitalizedWordMidSentenceIsAName() {
        XCTAssertEqual(fix("on a parlé avec Karine demain", ["Carine"]), "on a parlé avec Karine demain")
        XCTAssertEqual(fix("on a parlé avec Stefan demain", ["Stéphane"]), "on a parlé avec Stefan demain")
        XCTAssertEqual(fix("on a parlé de Pivy et du pivot", ["Pivi"]), "on a parlé de Pivy et du pivot")
    }

    func testASentenceInitialCapitalIsReadAsUsual() {
        XCTAssertEqual(fix("Pivy est écrit", ["Pivi"]), "Pivi est écrit")
        XCTAssertEqual(fix("on a parlé. Pivy est écrit", ["Pivi"]), "on a parlé. Pivi est écrit")
        XCTAssertEqual(fix("on a parlé ! « Pivy est écrit", ["Pivi"]), "on a parlé ! « Pivi est écrit")
        XCTAssertEqual(fix("on a parlé de pivy", ["Pivi"]), "on a parlé de Pivi")
    }

    func testAnElidedFragmentIsNeverRewritten() {
        // A term spelled like the elided half must not replace it.
        XCTAssertEqual(fix("aujourd'hui et jusqu'à demain", ["Aujourdh", "Jusque"]),
                       "aujourd'hui et jusqu'à demain")
        XCTAssertEqual(fix("lorsqu'on dicte", ["Lorsque"]), "lorsqu'on dicte")
    }

    func testCaseAndDiacriticsAloneAreRecognised() {
        XCTAssertEqual(fix("bonjour stephane", ["Stéphane"]), "bonjour Stéphane")
        XCTAssertEqual(fix("merci pivi", ["Pivi"]), "merci Pivi")
    }

    // MARK: - Spans

    func testATermHeardAsTwoWordsIsJoinedWhenOneOfThemIsUnknown() {
        XCTAssertEqual(fix("avec kuber netes sur mac", ["Kubernetes"]), "avec Kubernetes sur mac")
        XCTAssertEqual(fix("avec kuber-netes", ["Kubernetes"]), "avec Kubernetes")
    }

    /// Two dictionary words are text, even when their letters spell the term.
    func testTwoKnownWordsAreNeverJoined() {
        XCTAssertEqual(fix("her mes notes", ["Hermès"]), "her mes notes")
        XCTAssertEqual(fix("avec whisper kit", ["WhisperKit"]), "avec whisper kit")
    }

    func testASentenceBoundaryIsNeverJoined() {
        XCTAssertEqual(fix("kuber, netes", ["Kubernetes"]), "kuber, netes")
    }

    // MARK: - Guards

    func testShortTermsAreNeverRecognised() {
        XCTAssertFalse(VocabularyFuzzyMatcher.canRecognise("AI"))
        XCTAssertFalse(VocabularyFuzzyMatcher.canRecognise("Go!"))
        XCTAssertTrue(VocabularyFuzzyMatcher.canRecognise("Pivi"))
        XCTAssertFalse(VocabularyFuzzyMatcher.canRecognise("東京都庁"))
        XCTAssertEqual(fix("ia", ["AI"]), "ia")
    }

    func testTwoEquallyCloseTermsLeaveTheWordAlone() {
        XCTAssertEqual(fix("pivy", ["Pivi", "Pivie"]), "pivy")
    }

    func testLinksAddressesAndNumbersAreLeftAlone() {
        XCTAssertEqual(fix("ouisper.com et pivy@mail.fr", ["Ouispr", "Pivi"]), "ouisper.com et pivy@mail.fr")
        XCTAssertEqual(fix("pivy2", ["Pivi"]), "pivy2")
    }

    func testDisabledEntriesAreIgnored() {
        let off = entry("Pivi").enabled(false)
        XCTAssertEqual(VocabularyFuzzyMatcher.outcome("pivy", entries: [off], isKnownWord: isKnown).text, "pivy")
    }

    func testThePassIsIdempotentAndCountsItsRewrites() {
        let once = VocabularyFuzzyMatcher.outcome("pivy et ouisper", entries: [entry("Pivi"), entry("Ouispr")],
                                                  isKnownWord: isKnown)
        XCTAssertEqual(once.text, "Pivi et Ouispr")
        XCTAssertEqual(once.replacements, 2)
        let twice = VocabularyFuzzyMatcher.outcome(once.text, entries: [entry("Pivi"), entry("Ouispr")],
                                                   isKnownWord: isKnown)
        XCTAssertEqual(twice, VocabularyReplacer.Outcome(text: once.text, replacements: 0))
    }

    /// The dictionary is asked only about words that already matched a term.
    func testTheDictionaryIsAskedOnlyAboutNearMisses() {
        var asked: [String] = []
        _ = VocabularyFuzzyMatcher.outcome("envoie le texte à pivy demain matin",
                                           entries: [entry("Pivi")],
                                           isKnownWord: { asked.append($0); return false })
        XCTAssertEqual(asked, ["pivy"])
    }

    // MARK: - Through CustomVocabulary

    func testTheExactPassRunsFirstAndTheFuzzyPassOnlyWithADictionary() {
        let entries = [entry("Ouispr", ["whisper"]), entry("Pivi")]
        XCTAssertEqual(CustomVocabulary.corrected("whisper et pivy", entries: entries), "Ouispr et pivy")
        XCTAssertEqual(
            CustomVocabulary.corrected("whisper et pivy", entries: entries, isKnownWord: isKnown),
            "Ouispr et Pivi"
        )
    }

    // MARK: - Cost

    /// 200 entries and a 60-word transcript, the cap and a long dictation, every
    /// term the same length (the worst case for the length index).
    ///
    /// Three figures. **First**: nothing cached, the first dictation after launch.
    /// **Steady**: the vocabulary's keys cached (they are kept per process) and the
    /// transcript's words all new, which is every later dictation. **Repeat**: the
    /// same transcript again. The bar is 5 ms on the steady figure, the one a user
    /// pays on each dictation.
    func testThePassIsNegligibleOnAFullVocabulary() {
        let syllables = ["ka", "lo", "mi", "ra", "tu", "ve", "zo", "ni", "pe", "su"]
        var entries: [VocabularyEntry] = []
        var index = 0
        while entries.count < 200 {
            let parts = [syllables[index % 10], syllables[(index / 10) % 10], syllables[(index / 100) % 10]]
            let term = "X\(parts.joined())q"
            if let made = VocabularyEntry(term: term) { entries.append(made) }
            index += 1
        }
        // Sixty distinct invented words per transcript, none shared between the two,
        // so nothing of the second is in the cache when it is measured.
        func transcript(_ prefix: String) -> String {
            let words: [String] = (0..<60).map { number in
                let first = syllables[number % 10]
                let second = syllables[(number / 10) % 10]
                return "\(prefix)\(first)\(second)eur"
            }
            return words.joined(separator: " ") + ", et pivy aussi."
        }
        let first = transcript("mot"), second = transcript("bal")

        // The process's first string folding pays a one-time ICU set-up that the
        // app has long paid before any dictation; spend it on unrelated text.
        _ = VocabularyFuzzyMatcher.outcome("préchauffage du moteur", entries: [entry("Zéphyrine")],
                                           isKnownWord: isKnown)

        func milliseconds(_ text: String, runs: Int = 1) -> Double {
            let start = Date()
            for _ in 0..<runs { _ = VocabularyFuzzyMatcher.outcome(text, entries: entries, isKnownWord: isKnown) }
            return Date().timeIntervalSince(start) / Double(runs) * 1000
        }
        let firstPass = milliseconds(first)
        let steady = milliseconds(second)
        let repeated = milliseconds(second, runs: 20)
        print("[VocabularyFuzzyMatcher] 200 entries, 63 words: "
              + String(format: "first %.2f ms, steady %.2f ms, repeat %.2f ms", firstPass, steady, repeated))
        // The 5 ms bar is for the optimised build the app ships (measured with
        // `swift test -c release -Xswiftc -enable-testing`); an unoptimised test build
        // runs this several times slower, so it gets a looser guard that still
        // catches a quadratic regression.
        #if DEBUG
        XCTAssertLessThan(steady, 25)
        XCTAssertLessThan(repeated, 15)
        #else
        XCTAssertLessThan(steady, 5)
        XCTAssertLessThan(repeated, 5)
        #endif
    }
}
