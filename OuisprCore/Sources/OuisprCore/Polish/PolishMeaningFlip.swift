// OuisprCore/Sources/OuisprCore/Polish/PolishMeaningFlip.swift
// Did the polish change WHO does something, or turn a contrast around?
import Foundation

/// Two meaning changes no other guardrail sees, each refused outright.
///
/// ### Why a new check
///
/// Replaying Alex's collected dictations (2026-11-27 collection, 114 dictations, see
/// `ouispr/transcription/` in the project files) found two delivered polishes that
/// read fine and said something else:
///
/// | dictated | delivered |
/// |---|---|
/// | `ce problème de lien dans le premier message et non dans un autre message` | `ce problème de lien dans un autre message` |
/// | `je nous ai fait un compte famille` | `il nous a fait un compte famille` |
///
/// The first is a contrast read as a retraction: `X et non Y` keeps X and rejects Y,
/// and the output kept Y. The second moves the action to someone else. Both are worse
/// than any typo, because nothing on screen looks wrong. `PolishLostWords` cannot hold
/// either: it reads short input only, a lost word around a contrast can pass as a
/// grammar word, and a changed subject loses no content word at all.
///
/// ### The two questions
///
/// 1. **Subject swap.** For each verb the dictation and the output share, which
///    persons say it — the subject pronoun leading its clitic chain (`je nous ai`
///    → `je`). If both texts name persons for the verb and none of them agree, the
///    output changed who acts. Register is tolerated: `on` and `nous` are one person,
///    and so are `tu` and `vous`, and the third person is one class whatever its
///    gender or number, because Parakeet mishears `il` and `elle`.
/// 2. **Contrast turned around.** Around a contrast cue (`et non`, `et pas`,
///    `mais pas`, `non pas`), the output dropped the cue, dropped a content word the
///    speaker affirmed before it, and kept a content word the speaker rejected after
///    it.
///
/// ### Measured before shipping
///
/// On every French (raw, output) pair in `docs/research/` (3 542 pairs, every mode)
/// plus the 114 collected dictations and the 300 rows of the Nov 19 bench: both
/// collected cases caught, and every other hit on a mode that runs the check is a
/// genuine change of person (`je te laisse analyser` → `tu me laisse analyser`,
/// `j'en ai fait une dizaine` → `il en a fait une dizaine`). The modes that condense
/// on purpose (List, Notes, Summary) do not run it: there, a summary in the first
/// person of a dictation said with `on` is the transformation, not a defect.
///
/// ### Cost
///
/// Two passes over the word keys `PolishLostWords` already computes the same way: no
/// model call, no `NaturalLanguage` pass. Measured by `PolishMeaningFlipTests`.
///
/// ### French only
///
/// The pronoun and cue lists are French. Every other language passes untested.
public enum PolishMeaningFlip {

    /// What changed, for the log line and the tests.
    public enum Flip: Equatable, Sendable {
        /// `verb` is said by `dictated` persons in the dictation and by `delivered`
        /// persons in the output, and the two sets share none.
        case subjectSwap(verb: String)
        /// The output dropped the contrast cue and the side the speaker affirmed.
        case contrastReversed(cue: String)
    }

    /// Whether the output keeps who does what and which side of a contrast holds.
    public static func accepts(polished: String, raw: String, languageCode: String?) -> Bool {
        flips(polished: polished, raw: raw, languageCode: languageCode).isEmpty
    }

    /// Every flip found, in dictation order. Empty when the output passes, including
    /// every language the check does not read.
    public static func flips(polished: String, raw: String, languageCode: String?) -> [Flip] {
        guard languageCode == "fr" else { return [] }
        let input = PolishLostWords.keys(in: raw)
        let output = PolishLostWords.keys(in: polished)
        return subjectSwaps(input: input, output: output) + reversedContrasts(input: input, output: output)
    }

    // MARK: - Subject swap

    /// Subject pronoun → person class. See the type's doc for the merges.
    static let personOfSubject: [String: Int] = [
        "je": 1, "j": 1,
        "tu": 2, "t": 2, "vous": 2,
        "il": 3, "elle": 3, "ils": 3, "elles": 3,
        "on": 4, "nous": 4
    ]

    /// Words that may sit between a subject and its verb: object clitics, the
    /// negation's `ne`, and the auxiliaries of the compound tenses.
    private static let chainWords: Set<String> = {
        let clitics = ["me", "m", "te", "t", "se", "s", "nous", "vous", "le", "la", "les", "l",
                       "lui", "leur", "y", "en", "ne", "n"]
        let auxiliaries = ["ai", "as", "a", "avons", "avez", "ont", "avais", "avait", "avions", "aviez",
                           "avaient", "aurai", "auras", "aura", "aurons", "aurez", "auront", "suis", "es",
                           "est", "sommes", "etes", "sont", "etais", "etait", "etions", "etiez", "etaient",
                           "serai", "seras", "sera", "serons", "serez", "seront"]
        return Set(clitics + auxiliaries).union(personOfSubject.keys)
    }()

    /// Words that follow a pronoun without being its verb (`on a une issue`).
    private static let nonVerbs: Set<String> = [
        "une", "des", "les", "aux", "cet", "ces", "cette", "mon", "ton", "son", "mes", "tes", "ses",
        "nos", "vos", "leur", "leurs", "pas", "plus", "jamais", "rien", "que", "qui", "quoi", "dont",
        "tout", "tous", "toute", "toutes", "bien", "tres", "deja", "aussi", "encore"
    ]

    /// How many words back from a verb its subject may sit: `je ne te l'ai` is four.
    static let maximumChainLength = 4

    /// For each word of three letters or more that a subject pronoun leads, the person
    /// classes that lead it.
    static func persons(in keys: [String]) -> [String: Set<Int>] {
        var persons: [String: Set<Int>] = [:]
        for (index, word) in keys.enumerated() {
            // An adverb in `-ment` sits where a verb would (`on a quasiment tout noté`)
            // and says nothing about who acts: skipped, as the replay found it.
            guard word.count >= 3, !chainWords.contains(word), !nonVerbs.contains(word),
                  !word.hasSuffix("ment"), !word.allSatisfy(\.isNumber) else { continue }
            var subject: Int?
            var position = index - 1
            var steps = 0
            // The leftmost subject of the chain is the one that acts: in `je nous ai
            // fait`, `nous` is the object.
            while position >= 0, steps < maximumChainLength, chainWords.contains(keys[position]) {
                if let person = personOfSubject[keys[position]] { subject = person }
                position -= 1
                steps += 1
            }
            if let subject { persons[word, default: []].insert(subject) }
        }
        return persons
    }

    private static func subjectSwaps(input: [String], output: [String]) -> [Flip] {
        let dictated = persons(in: input)
        let delivered = persons(in: output)
        return dictated.keys.sorted().compactMap { verb in
            guard let said = dictated[verb], let written = delivered[verb],
                  said.isDisjoint(with: written) else { return nil }
            return .subjectSwap(verb: verb)
        }
    }

    // MARK: - Contrast turned around

    /// Cues that oppose what precedes them to what follows. Not the self-correction
    /// cues of rule 10 (`enfin non`, `ou plutôt`): there, dropping the first side is
    /// the polish doing its job.
    static let contrastCues: [[String]] = [["et", "non"], ["et", "pas"], ["mais", "pas"], ["non", "pas"]]

    /// How many words on each side of a cue are read.
    static let contrastWindowWords = 6

    /// Words too common to tell which side of a contrast survived.
    private static let contrastStopWords: Set<String> = [
        "le", "la", "les", "un", "une", "des", "du", "de", "au", "aux", "à", "et", "ou", "mais", "donc",
        "que", "qu", "qui", "ce", "ca", "cet", "cette", "ces", "se", "si", "je", "tu", "il", "elle", "on",
        "nous", "vous", "ils", "elles", "me", "te", "lui", "en", "ne", "est", "sont", "ai", "as", "a",
        "pour", "par", "sur", "dans", "avec", "sans", "chez", "l", "d", "j", "n", "s", "t", "c", "m", "y",
        "non", "pas"
    ]

    private static func reversedContrasts(input: [String], output: [String]) -> [Flip] {
        let outputCounts = output.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        let inputCounts = input.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        func isContent(_ word: String) -> Bool { word.count > 2 && !contrastStopWords.contains(word) }
        var flips: [Flip] = []
        for index in input.indices {
            for cue in contrastCues where index + cue.count <= input.count
                && input[index..<(index + cue.count)].elementsEqual(cue) {
                guard !contains(cue, in: output) else { continue }
                let affirmed = input[max(0, index - contrastWindowWords)..<index].filter(isContent)
                let afterCue = index + cue.count
                let rejected = input[afterCue..<min(input.count, afterCue + contrastWindowWords)].filter(isContent)
                let affirmedLost = affirmed.contains { (outputCounts[$0] ?? 0) < (inputCounts[$0] ?? 0) }
                let rejectedKept = rejected.contains { (outputCounts[$0] ?? 0) > 0 }
                if affirmedLost && rejectedKept {
                    flips.append(.contrastReversed(cue: cue.joined(separator: " ")))
                }
            }
        }
        return flips
    }

    private static func contains(_ phrase: [String], in keys: [String]) -> Bool {
        guard keys.count >= phrase.count else { return false }
        return (0...(keys.count - phrase.count)).contains { keys[$0..<($0 + phrase.count)].elementsEqual(phrase) }
    }
}
