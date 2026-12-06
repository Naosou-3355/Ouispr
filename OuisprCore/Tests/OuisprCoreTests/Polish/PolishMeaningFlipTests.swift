// OuisprCore/Tests/OuisprCoreTests/Polish/PolishMeaningFlipTests.swift
import XCTest
@testable import OuisprCore

/// The meaning-flip check: the two collected dictations it exists for, the corpus
/// cases it also catches, what it must let through, where it runs, and what it costs.
final class PolishMeaningFlipTests: XCTestCase {

    private func flips(_ raw: String, _ polished: String, language: String? = "fr") -> [PolishMeaningFlip.Flip] {
        PolishMeaningFlip.flips(polished: polished, raw: raw, languageCode: language)
    }

    // MARK: - The two collected dictations (2026-11-26, Alex's iPhone, verbatim)

    private let contrastRaw = "Pourquoi est-ce qu'on a toujours ce problème de lien dans le premier message "
        + "et non dans un autre message ?"
    private let contrastPolished = "Pourquoi est-ce qu'on a toujours ce problème de lien dans un autre message ?"

    func testContrastTurnedAroundIsRefused() {
        XCTAssertEqual(flips(contrastRaw, contrastPolished), [.contrastReversed(cue: "et non")])
    }

    private let swapRaw = "Salut, je vous avais parlé d'un truc qui permet de s'effacer sur internet de supprimer "
        + "notre presence via un service qui automatically the truck, c'est plutôt pas mal. After the Black "
        + "Friday, we had a promos, that's what I attended. coup je nous ai fait un compte famille On en "
        + "parlera quand je reviens, mais j'ai payé, vous pouvez toujours faire un compte avec ce lien-là."
    private let swapPolished = "Salut, je vous avais parlé d’un truc qui permet de s’effacer sur internet pour "
        + "supprimer notre présence via un service qui désactive automatiquement le truc, c’est plutôt pas mal. "
        + "Après le Black Friday, nous avons eu des promos, c’est ce que j’ai attendu. Coup, il nous a fait un "
        + "compte famille. On en parlera quand je reviendrai, mais j’ai payé, vous pouvez toujours faire un "
        + "compte avec ce lien-là."

    func testSubjectSwapIsRefused() {
        XCTAssertEqual(flips(swapRaw, swapPolished), [.subjectSwap(verb: "fait")])
    }

    // MARK: - Corpus outputs it also catches (docs/research/)

    /// `587-structured-rewrite/capture-r1-device.json`, Rédigé.
    func testSecondPersonTakingOverIsRefused() {
        XCTAssertEqual(flips("Je te laisse analyser et me dire ce que tu en penses.",
                             "Tu me laisse analyser et me dire ce que tu en penses."),
                       [.subjectSwap(verb: "laisse")])
    }

    /// `570-structured-fidelity/capture-device.json`, Rédigé.
    func testThirdPersonTakingOverIsRefused() {
        XCTAssertEqual(flips("Tu verras c'est j'en ai fait une dizaine qui sont faits après le dernier message.",
                             "Tu verras, c'est qu'il en a fait une dizaine qui sont faits après le dernier message."),
                       [.subjectSwap(verb: "fait")])
    }

    // MARK: - What passes

    func testRegisterLiftsPass() {
        XCTAssertEqual(flips("T'as vu le message ? On a fini le dossier, j'ai pas vérifié.",
                             "Tu as vu le message ? Nous avons fini le dossier, je n'ai pas vérifié."), [])
        XCTAssertEqual(flips("Faut que tu viennes.", "Il faut que tu viennes."), [])
    }

    func testFormalSecondPersonPasses() {
        XCTAssertEqual(flips("Tu peux me rappeler demain ?", "Vous pouvez me rappeler demain ?"), [])
    }

    /// `571-summary/r2-fr.json`: an adverb where the verb would be is not a verb.
    func testAdverbIsNotAVerb() {
        XCTAssertEqual(flips("Je pense qu'on a quasiment tout noté.", "J'ai quasiment noté tous ses retours."), [])
    }

    func testObjectPronounIsNotTheSubject() {
        XCTAssertEqual(flips("Je t'ai cherché partout.", "Je t’ai cherché partout."), [])
        XCTAssertEqual(flips("Il nous a appelés hier.", "Il nous a appelés hier."), [])
    }

    func testSelfCorrectionStillDropsTheFirstVersion() {
        XCTAssertEqual(flips("On se voit samedi enfin non mercredi devant la boulangerie.",
                             "On se voit mercredi devant la boulangerie."), [])
    }

    func testContrastKeptPasses() {
        XCTAssertEqual(flips("J'ai un courtier en énergie mais pas en assurance.",
                             "J'ai un courtier en énergie, mais pas en assurance."), [])
        XCTAssertEqual(flips(contrastRaw, "Pourquoi est-ce qu'on a toujours ce problème de lien dans le premier "
                             + "message, et non dans un autre message ?"), [])
    }

    func testOtherLanguagesPassUntested() {
        XCTAssertEqual(flips(contrastRaw, contrastPolished, language: "en"), [])
        XCTAssertEqual(flips(contrastRaw, contrastPolished, language: nil), [])
    }

    // MARK: - Through the pipeline

    func testNaturalRefusesAndKeepsTheSpeakersWords() async {
        let job = PolishJob(task: .natural, promptLanguage: .french, languageAgnosticPath: false)
        let result = await PolishPipeline.transform(
            preprocessed: contrastRaw, engine: CannedOutputEngine(output: contrastPolished), job: job
        )
        XCTAssertEqual(result.outcome, .rejectedGuardrail)
        XCTAssertEqual(result.rejectedCheck, .meaningFlip)
        let inserted = PolishPipeline.resolvedOutput(result, preprocessed: contrastRaw, job: job)
        XCTAssertEqual(inserted.map { $0.contains("premier message") }, true)
    }

    func testRepairAndStructuredRefuse() async {
        for task in [PolishTask.repair, .smart(SmartModeCatalogue.structured)] {
            let result = await PolishPipeline.transform(
                preprocessed: "Je te laisse analyser et me dire ce que tu en penses.",
                engine: CannedOutputEngine(output: "Tu me laisse analyser et me dire ce que tu en penses."),
                job: PolishJob(task: task, promptLanguage: .french, languageAgnosticPath: false)
            )
            XCTAssertEqual(result.rejectedCheck, .meaningFlip, "\(task)")
        }
    }

    func testCondensingModesDoNotRunTheCheck() {
        for mode in [SmartModeCatalogue.notes, SmartModeCatalogue.summary] {
            XCTAssertFalse(mode.contract.refusesMeaningFlip, mode.id)
        }
        XCTAssertTrue(PolishAcceptanceContract.natural.refusesMeaningFlip)
        XCTAssertTrue(PolishAcceptanceContract.auto.refusesMeaningFlip)
        XCTAssertTrue(PolishAcceptanceContract.repair.refusesMeaningFlip)
        XCTAssertTrue(SmartModeCatalogue.structured.contract.refusesMeaningFlip)
        XCTAssertTrue(SmartModeCatalogue.message.contract.refusesMeaningFlip)
    }

    func testContractWithoutTheFieldDecodesWithTheCheckOff() throws {
        let json = #"{"minimumLengthRatio":0.5,"maximumLengthRatio":2,"outputLanguage":"sameAsInput"}"#
        let decoded = try JSONDecoder().decode(PolishAcceptanceContract.self, from: Data(json.utf8))
        XCTAssertFalse(decoded.refusesMeaningFlip)
        let roundTripped = try JSONDecoder().decode(
            PolishAcceptanceContract.self, from: JSONEncoder().encode(PolishAcceptanceContract.natural)
        )
        XCTAssertTrue(roundTripped.refusesMeaningFlip)
    }

    func testCheckWireValue() {
        XCTAssertEqual(PolishGuardrail.Check.meaningFlip.rawValue, "meaningFlip")
    }

    // MARK: - Cost

    /// The check must cost nothing a person can feel. A 3 400-character dictation —
    /// longer than any collected one — is read 200 times and the mean printed.
    /// Measured on the Mac in a debug build (2026-12-04): 5.4 ms, most of it the
    /// shared word folding; the 3 542-pair replay averaged 0.63 ms per dictation.
    /// The bound is 15 ms, against a polish call of about 700 ms: it fails on a
    /// change that makes the check quadratic, not on a slow test machine.
    func testCostIsNegligible() {
        let raw = String(repeating: swapRaw + " ", count: 9)
        let polished = String(repeating: swapPolished + " ", count: 9)
        let runs = 200
        let start = Date()
        for _ in 0..<runs { _ = PolishMeaningFlip.flips(polished: polished, raw: raw, languageCode: "fr") }
        let meanMs = Date().timeIntervalSince(start) * 1000 / Double(runs)
        print("PolishMeaningFlip mean cost on \(raw.count) characters: \(String(format: "%.3f", meanMs)) ms")
        XCTAssertLessThan(meanMs, 15.0)
    }
}

/// Returns a fixed string whatever it is handed.
private struct CannedOutputEngine: PolishEngineProtocol {
    let identifier = "canned-output"
    let output: String

    func polish(raw: String, targetLanguage: SupportedLanguage, task: PolishTask) async throws -> String {
        output
    }
}
