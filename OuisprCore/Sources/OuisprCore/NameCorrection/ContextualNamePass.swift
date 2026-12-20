// OuisprCore/Sources/OuisprCore/NameCorrection/ContextualNamePass.swift
// Restores a proper noun the engine heard as an ordinary word (lot 1.12).
import Foundation

/// « Une bague quartier » → « Une bague Cartier », and « le quartier latin » left alone.
///
/// ### The three steps
///
/// 1. `NameCandidateFinder`, no model: the stretches that sound like a known name,
///    never inside a link or an address.
/// 2. `NameArbiter`, the on-device model: for each candidate, the sentence as heard
///    against the sentence with the name, asked in both orders.
/// 3. The name is written only when the model chose it both times. Anything else —
///    a split answer, a refusal, no time left — keeps the word as heard.
///
/// ### Where it runs
///
/// At the top of `PolishService.polish`, before the verbal-punctuation pre-pass and
/// the polish, in whichever process polishes (the keyboard for a keyboard dictation,
/// since #361). Before the polish, so the polish sees the name in its input and
/// `PolishGrounding` does not reject it as invented.
///
/// ### Its cost
///
/// About 1.1 s per candidate on the Mac (two calls, which the on-device model runs one
/// after the other), and nothing on a dictation where no word sounds like a name. It is
/// capped twice: `maximumCandidates`, and a time budget that the caller derives from
/// the keyboard's watchdog so the polish that follows still fits in it.
public enum ContextualNamePass {

    /// What one run did. Counters only: the log never carries the user's words.
    public struct Outcome: Equatable, Sendable {
        public let text: String
        public let candidates: Int
        public let asked: Int
        public let replaced: Int
    }

    /// Candidates judged per dictation, closest first.
    public static let maximumCandidates = 2

    /// What one candidate costs, as measured (two calls, p90 1.18 s on the Mac). The
    /// pass starts a candidate only if this much budget remains.
    public static let secondsPerCandidate: TimeInterval = 1.2

    public static func run(_ text: String,
                           lexicon: [NameLexiconEntry],
                           arbiter: NameArbiter,
                           budget: TimeInterval,
                           now: () -> Date = Date.init) async -> Outcome {
        let found = NameCandidateFinder.candidates(in: text, lexicon: lexicon)
        guard !found.isEmpty, budget >= secondsPerCandidate else {
            return Outcome(text: text, candidates: found.count, asked: 0, replaced: 0)
        }
        let start = now()
        let chosen = found
            .sorted { $0.distance != $1.distance ? $0.distance < $1.distance : $0.range.lowerBound < $1.range.lowerBound }
            .prefix(maximumCandidates)

        let characters = Array(text)
        var accepted: [NameCandidate] = []
        var asked = 0
        for candidate in chosen {
            guard budget - now().timeIntervalSince(start) >= secondsPerCandidate else { break }
            asked += 1
            let sentence = sentenceRange(around: candidate.range, in: characters)
            let asHeard = String(characters[sentence]).trimmingCharacters(in: .whitespacesAndNewlines)
            let withName = (String(characters[sentence.lowerBound..<candidate.range.lowerBound])
                + candidate.entry.name
                + String(characters[candidate.range.upperBound..<sentence.upperBound]))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if await arbiter.prefersName(asHeard: asHeard, withName: withName, name: candidate.entry) == true {
                accepted.append(candidate)
            }
        }

        var output = characters
        // From the end, so earlier offsets stay valid.
        for candidate in accepted.sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) {
            output.replaceSubrange(candidate.range, with: Array(candidate.entry.name))
        }
        return Outcome(text: String(output), candidates: found.count, asked: asked, replaced: accepted.count)
    }

    // MARK: - Inside the polish

    /// Whether the pass runs for a dictation in this language. French only: the
    /// lexicon's sounds and the arbiter's prompt are French, and in English everyday
    /// words of the lexicon (« booking », « slack », « cloud ») would each cost two
    /// model calls and could come back capitalised as names (review of lot 1.12).
    /// The fixed language when the user chose one, the keyboard's otherwise.
    public static func runs(for policy: TranscriptionLanguagePolicy) -> Bool {
        if case .explicit(let language) = policy.mode { return language == .french }
        return policy.keyboardLanguage == .french
    }

    /// The pass as `PolishService.polish` runs it, before anything else reads the
    /// text: when there is a model (`arbiter` non-nil) and the polish is switched on
    /// (the pass is part of the processing the user turned on), within what the
    /// keyboard's watchdog leaves (`budget(forCharacters:)`). Logs counters, never
    /// words.
    public static func runBeforePolish(_ raw: String,
                                       arbiter: NameArbiter?,
                                       polishEnabled: Bool,
                                       languagePolicy: TranscriptionLanguagePolicy) async -> String {
        guard let arbiter, polishEnabled, runs(for: languagePolicy) else { return raw }
        let budget = budget(forCharacters: raw.count)
        // `currentEntries`, not the stored file alone: a term just added from the
        // keyboard's pill counts before the app has drained its inbox.
        let userTerms = VocabularyAvailability.isEntitled
            ? CustomVocabulary.currentEntries().filter(\.isEnabled).map(\.term)
            : []
        let start = Date()
        let outcome = await run(raw, lexicon: NameLexicon.entries(userTerms: userTerms),
                                arbiter: arbiter, budget: budget)
        if outcome.candidates > 0 {
            let elapsed = Int(Date().timeIntervalSince(start) * 1000)
            PersistentLog.log(.diagnosticProbe(
                component: "ContextualNamePass", instanceID: "polish", action: "ran",
                details: "candidates=\(outcome.candidates) asked=\(outcome.asked) "
                    + "replaced=\(outcome.replaced) ms=\(elapsed) budgetMs=\(Int(budget * 1000))"
            ))
        }
        return outcome.text
    }

    /// The time the pass may take on an input of `characters`: what the keyboard's
    /// watchdog (`PolishTimeBudget`) leaves once the polish's expected duration and
    /// #573's safety margin are set aside, capped at `maximumCandidates`. The
    /// narrowest point is around 375 characters, where the watchdog sits on its 15 s
    /// floor while the polish is already long: about 1.4 s, one candidate.
    public static func budget(forCharacters characters: Int) -> TimeInterval {
        let ceiling = PolishTimeBudget.generationCeiling(forCharacters: characters)
        let polish = Double(max(0, characters)) * SmartModeListCheck.expectedSecondsPerCharacter
        let left = ceiling - polish - SmartModeListCheck.safetyMargin
        return max(0, min(Double(maximumCandidates) * secondsPerCandidate, left))
    }

    /// The sentence holding `range`: from the previous `.`, `!`, `?`, `…` or line break
    /// to the next one, inclusive of the closing mark. The model judges one sentence,
    /// which keeps the prompt short and the context relevant.
    static func sentenceRange(around range: Range<Int>, in characters: [Character]) -> Range<Int> {
        let ends: Set<Character> = [".", "!", "?", "…", "\n"]
        var lower = range.lowerBound
        while lower > 0, !ends.contains(characters[lower - 1]) { lower -= 1 }
        var upper = range.upperBound
        while upper < characters.count, !ends.contains(characters[upper]) { upper += 1 }
        if upper < characters.count, characters[upper] != "\n" { upper += 1 }
        return lower..<upper
    }
}
