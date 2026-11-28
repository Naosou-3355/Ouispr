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
    /// How strong the match is, lower first: 0 for a different spelling with the
    /// same sound (`quartier`), 1 for the name's own letters written another way
    /// (`le clerc`, `notion`), 2 for one sound apart (`cloud`). Lower is tried first.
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
/// - **Not already the name**: only a stretch written exactly as the name is left
///   alone. `le clerc`, `long champ` or a lowercase `notion` are the shapes Parakeet
///   produces for `Leclerc`, `Longchamp` and `Notion`, so they are candidates — which
///   is also why the lexicon leaves out names that are everyday words (`Orange`,
///   `Total`): each would cost a model call on every dictation that uses the word.
/// - The same **phonetic key** as the name (`SpellingSimilarity.phoneticKey`, which
///   makes `quartier` and `Cartier` both `kartier`), or one edit apart when they
///   **start and end** with the same sound and the longer has at least four (`klud`
///   for `cloud` and `klod` for `Claude`, `apel` for `appel` and `apl` for `Apple`,
///   `lakot` for `la côte` and `lakost` for `Lacoste`). Two keys of three sounds get
///   no slack: at that length one edit reaches half the dictionary. The same last
///   sound is what keeps `appli` from passing for `Apple` (measured on the Mac
///   bench, 28 Nov 2026).
/// - **Every word counts.** A stretch of several words is dropped when the same
///   stretch without its first or its last word already sounds like the name: that
///   word is a neighbour, and replacing the stretch would swallow it (`cloud de`
///   would become `Claude`, `notion le` would become `Notion`; both seen on the Mac).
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
                // The same stretch without its first or its last word: if either
                // already sounds like the name, that word is a neighbour, not part
                // of the name (`cloud de` for `Claude`, `notion le` for `Notion`).
                let trimmedKeys = length > 1 ? [
                    SpellingSimilarity.phoneticKey(String(characters[span[start + 1].range.lowerBound..<range.upperBound])),
                    SpellingSimilarity.phoneticKey(String(characters[range.lowerBound..<span[start + length - 2].range.upperBound]))
                ] : []
                for name in names where spoken != name.entry.name {
                    guard let edits = Self.distance(key, name.key) else { continue }
                    if trimmedKeys.contains(where: { Self.distance($0, name.key) != nil }) { continue }
                    // Rank: a new spelling of the sound, then the name's own letters
                    // written another way, then one sound apart.
                    let rank = edits > 0 ? 2 : (name.skeleton == skeleton ? 1 : 0)
                    if best == nil || rank < (best?.distance ?? .max) {
                        best = NameCandidate(range: range, spoken: spoken, entry: name.entry, distance: rank)
                    }
                    if rank == 0 { break }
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
              lhs.first == rhs.first, lhs.last == rhs.last,
              abs(lhs.count - rhs.count) <= 1 else { return nil }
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
