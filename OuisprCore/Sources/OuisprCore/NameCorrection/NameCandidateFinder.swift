// OuisprCore/Sources/OuisprCore/NameCorrection/NameCandidateFinder.swift
// Which words of a transcript sound like a known name (lot 1.12). No model here.
import Foundation

/// A stretch of the transcript that sounds like a known name, for the model to judge.
public struct NameCandidate: Equatable, Sendable {
    /// Character offsets of the stretch in the transcript.
    public let range: Range<Int>
    /// The stretch as the engine wrote it: `quartier`.
    public let spoken: String
    /// The name it may stand for.
    public let entry: NameLexiconEntry
    /// 0 when the phonetic keys are equal, 1 when they are one edit apart. Lower is
    /// tried first.
    public let distance: Int
}

/// Finds the stretches worth asking the model about. Deterministic and cheap: it runs
/// on every dictation, and only what it returns costs a model call.
///
/// ### What makes a candidate
///
/// - One to three words, joined by a single space or hyphen, none of them in a link,
///   an address or an identifier (`VocabularyFuzzyMatcher.words`, the same rule the
///   fuzzy vocabulary step applies: Alex's rule that a URL is never corrected).
/// - **Not already the name**: a stretch whose letters are the name's letters is
///   left alone. `orange` stays a candidate for nothing, which is why the lexicon
///   leaves such names out.
/// - The same **phonetic key** as the name (`SpellingSimilarity.phoneticKey`, which
///   makes `quartier` and `Cartier` both `kartier`), or one edit apart when they
///   start with the same sound and the longer has at least four (`klud` for `cloud`
///   and `klod` for `Claude`, `apel` for `appel` and `apl` for `Apple`). Two keys of
///   three sounds get no slack: at that length one edit reaches half the dictionary.
public enum NameCandidateFinder {

    /// The longest stretch compared, in words: `louis vuitton` is two, `van cleef
    /// et arpels` would be four and is not worth the false matches.
    static let maximumSpanWords = 3

    /// Sounds the longer key needs before one edit of slack is allowed.
    static let minimumKeyForSlack = 4

    /// Sounds a key needs to be compared at all.
    static let minimumKey = 3

    public static func candidates(in text: String, lexicon: [NameLexiconEntry]) -> [NameCandidate] {
        guard !text.isEmpty, !lexicon.isEmpty else { return [] }
        let characters = Array(text)
        let words = VocabularyFuzzyMatcher.words(in: characters)
        guard !words.isEmpty else { return [] }

        let names = lexicon.map { entry in
            (entry: entry, key: SpellingSimilarity.phoneticKey(entry.name),
             skeleton: SpellingSimilarity.skeleton(entry.name))
        }.filter { $0.key.count >= minimumKey }

        var found: [NameCandidate] = []
        var covered = Set<Int>()
        for start in words.indices {
            for length in 1...maximumSpanWords where start + length <= words.count {
                let span = words[start..<(start + length)]
                guard span.allSatisfy(\.isCandidate), joinsAsOneSpan(span, characters: characters) else { break }
                guard let first = span.first, let last = span.last else { continue }
                let range = first.range.lowerBound..<last.range.upperBound
                let spoken = String(characters[range])
                let key = SpellingSimilarity.phoneticKey(spoken)
                let skeleton = SpellingSimilarity.skeleton(spoken)
                guard key.count >= minimumKey else { continue }
                var best: NameCandidate?
                for name in names where name.skeleton != skeleton {
                    guard let distance = distance(key, name.key) else { continue }
                    if best == nil || distance < (best?.distance ?? .max) {
                        best = NameCandidate(range: range, spoken: spoken, entry: name.entry, distance: distance)
                    }
                    if distance == 0 { break }
                }
                if let best { found.append(best) }
            }
        }
        // One candidate per stretch of text: overlapping ones keep the closest, then
        // the longest. Order of the result is the order of the transcript.
        found.sort {
            if $0.distance != $1.distance { return $0.distance < $1.distance }
            return $0.range.count > $1.range.count
        }
        var kept: [NameCandidate] = []
        for candidate in found where !candidate.range.contains(where: covered.contains) {
            kept.append(candidate)
            covered.formUnion(candidate.range)
        }
        return kept.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// 0 for equal keys, 1 for one edit under the slack rule, nil otherwise.
    static func distance(_ lhs: String, _ rhs: String) -> Int? {
        if lhs == rhs { return 0 }
        guard min(lhs.count, rhs.count) >= minimumKey, max(lhs.count, rhs.count) >= minimumKeyForSlack,
              lhs.first == rhs.first, abs(lhs.count - rhs.count) <= 1 else { return nil }
        return SpellingSimilarity.editDistance(lhs, rhs, atMost: 1) <= 1 ? 1 : nil
    }

    /// Words joined by exactly one space or hyphen, as the fuzzy step requires.
    private static func joinsAsOneSpan(_ span: ArraySlice<VocabularyFuzzyMatcher.Word>,
                                       characters: [Character]) -> Bool {
        var previous: VocabularyFuzzyMatcher.Word?
        for word in span {
            defer { previous = word }
            guard let previous else { continue }
            let gap = characters[previous.range.upperBound..<word.range.lowerBound]
            guard gap.count == 1, let mark = gap.first, mark == " " || mark == "-" else { return false }
        }
        return true
    }
}
