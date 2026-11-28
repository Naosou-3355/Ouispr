// OuisprCore/Sources/OuisprCore/NameCorrection/NameArbiter.swift
// The model call that decides between the word heard and the name it may be (lot 1.12).
import Foundation

/// Decides, for one sentence, whether the speaker meant the name.
public protocol NameArbiter: Sendable {
    /// `true` when the model holds that `withName` is what was said, `false` when it
    /// keeps `asHeard`, nil when it could not answer (refusal, unavailable model).
    /// A nil is treated exactly like `false`: the word stays.
    func prefersName(asHeard: String, withName: String, name: NameLexiconEntry) async -> Bool?
}

#if canImport(FoundationModels)
import FoundationModels

/// The Apple on-device model, asked to pick between two whole sentences.
///
/// ### Why two sentences and not « is this word the name? »
///
/// Measured on the Mac on 28 Nov 2026, same model as the iPhone, greedy decoding:
/// asked yes or no, the model found 1 name in 10 — it answers « the word » almost
/// always. Shown the two versions of the sentence and asked which one makes sense, it
/// scored 18/20, then 143/150 over 31 names it had never been shown, once each pair
/// was asked **in both orders** and the name kept only when it won both. The double
/// question is what removed the false corrections: the model leans towards whichever
/// sentence comes first, and a choice that only follows the position flips when the
/// order does.
///
/// The four worked examples are balanced two and two between the positions for the
/// same reason, and none of them uses a name of `NameLexicon.builtIn`.
@available(iOS 26.0, macOS 26.0, *)
public struct AppleFoundationModelsNameArbiter: NameArbiter {

    @Generable
    struct Choice {
        @Guide(description: "La lettre de la phrase que l'orateur a le plus probablement prononcée", .anyOf(["A", "B"]))
        let answer: String
    }

    static let instructions = """
    Une reconnaissance vocale française a pu confondre un mot avec un nom propre qui se \
    prononce presque pareil. Voici deux versions d'une même phrase. Choisis celle qui a \
    le plus de sens.

    Exemples :
    A : « Il a offert du chocolat lin. » B : « Il a offert du chocolat Lindt. » (Lindt : marque de chocolat) → B
    A : « Le Lindt est un tissu léger. » B : « Le lin est un tissu léger. » (Lindt : marque de chocolat) → B
    A : « On a loué une voiture chez Hertz. » B : « On a loué une voiture chez herse. » (Hertz : loueur de voitures) → A
    A : « Le paysan passe la herse dans le champ. » B : « Le paysan passe la Hertz dans le champ. » (Hertz : loueur de voitures) → A
    """

    public init() {}

    public func prefersName(asHeard: String, withName: String, name: NameLexiconEntry) async -> Bool? {
        guard let first = await pick(a: asHeard, b: withName, name: name) else { return nil }
        guard first == "B" else { return false }
        // Asked again with the order swapped: the name must win from both positions.
        guard let second = await pick(a: withName, b: asHeard, name: name) else { return nil }
        return second == "A"
    }

    private func pick(a: String, b: String, name: NameLexiconEntry) async -> String? {
        // One session per question: a session keeps its transcript, and the second
        // question must not see the first answer.
        let session = LanguageModelSession(instructions: Self.instructions)
        let prompt = "A : « \(a) » B : « \(b) » (\(name.name) : \(name.hint))"
        AppleFMCallCounter.recordCall()
        do {
            let response = try await session.respond(
                to: prompt, generating: Choice.self, options: GenerationOptions(sampling: .greedy)
            )
            return response.content.answer
        } catch {
            return nil
        }
    }
}
#endif
