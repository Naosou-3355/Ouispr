// OuisprCore/Sources/OuisprCore/Vocabulary/VocabularyFuzzyMatcher.swift
// What a term with no variant does: recognise its close spellings (lot 1.10).
import Foundation

/// Rewrites an engine word that is a close spelling of a vocabulary term into the
/// term, when the word is not itself a dictionary word.
///
/// ### Why this exists
///
/// `VocabularyReplacer` only rewrites the variants a user wrote down, so a term added
/// on its own — from the add sheet (#819) or from the keyboard's pill — changed
/// nothing. This pass is what a term alone does: `pivy` becomes `Pivi`, `ouisper`
/// becomes `Ouispr`.
///
/// ### The guards, and what each one buys
///
/// A wrong rewrite is silent and lands in the user's document, so every rule below
/// resolves toward leaving the word alone.
///
/// 1. **Never a known word.** `isKnownWord` is the app's system dictionary (the one
///    the History suggestions use) plus the words the keyboard learned. `pivot` is a
///    word, so it is never `Pivi`, whatever the distance; neither is `whisper`, which
///    is why the term `Ouispr` heard as `whisper` still needs that variant written
///    down. Without a dictionary the pass does not run at all.
/// 2. **Four letters at least**, on the word and on the term. Below that, every short
///    word is a near-spelling of something.
/// 3. **The miner's closeness rules, stricter.** Equal skeletons (`stephane` for
///    `Stéphane`) or equal phonetic keys (`pivy` for `Pivi`) at any length; an edit
///    distance (`ouisper` for `Ouispr`, one edit) only when both sides have six
///    letters or more, within `SpellingSimilarity.allowedEdits`. The miner allows an
///    edit from three letters because the user reviews every pair it proposes; this
///    pass has no reviewer.
/// 4. **A span of two or three words** (`kuber netes` for `Kubernetes`) only on equal
///    skeletons or equal phonetic keys, and only when one of its words is unknown:
///    two ordinary words side by side spell far too many things — `la marque` is not
///    `Lamarque`, and `whisper kit` stays two words unless written down as a variant.
/// 5. **Ambiguity leaves the word alone.** Two terms equally close to one word is a
///    question the pass cannot answer.
/// 6. **Nothing inside a link or an address**: a word touching `@`, `/`, `_` or a
///    domain dot is skipped.
/// 7. **Never a capitalized word mid-sentence.** The engine capitalizes names it
///    knows: `Karine` in the middle of a sentence is someone, not a misspelling of the
///    term `Carine`, and `Stefan` is not `Stéphane`. A capital only says nothing on the
///    first word and after `.`, `!`, `?` or `…`, where it is read as usual.
/// 8. **Never an elided fragment.** A piece immediately followed by an apostrophe
///    (`aujourd'`, `jusqu'`, `lorsqu'`) is half of a word, not a word.
///
/// What is written is the term exactly as the user stored it: the term is the
/// spelling they asked for, capital included, and a sentence-initial capital on the
/// misheard word says nothing about how the term is spelled.
///
/// ### Where it runs
///
/// Inside `CustomVocabulary.corrected`, after the exact pass, so one call still
/// serves the in-app dictation and the keyboard hand-off. It is idempotent: a word
/// equal to a term is never examined, and that is what every rewrite produces.
public enum VocabularyFuzzyMatcher {

    /// Letters a word and a term need before the pass compares them.
    public static let minimumLetters = 4

    /// Letters both sides need before an edit distance is allowed at all.
    public static let editDistanceMinimumLetters = 6

    /// Longest span, in words, compared with a term.
    static let maximumSpanWords = 3

    /// Whether this pass can ever recognise a spelling of `term`: enough letters, and a
    /// script that separates words with spaces. What `VocabularyEntry.hasEffect`
    /// reads for a term with no variant.
    public static func canRecognise(_ term: String) -> Bool {
        guard !term.contains(where: { VocabularyReplacer.isNonSpacedScript($0) }) else { return false }
        return SpellingSimilarity.skeleton(term).count >= minimumLetters
    }

    /// Apply the pass to `text`.
    ///
    /// - Parameter isKnownWord: whether a word is ordinary text in the user's
    ///   languages. Asked only for a word that already matched a term, so its cost
    ///   scales with the near-misses and not with the transcript.
    public static func outcome(_ text: String,
                               entries: [VocabularyEntry],
                               isKnownWord: (String) -> Bool) -> VocabularyReplacer.Outcome {
        guard !text.isEmpty else { return .unchanged(text) }
        let targets = Targets(entries
            .filter { $0.isEnabled && $0.isValid && canRecognise($0.term) }
            .map(Target.init))
        guard !targets.all.isEmpty else { return .unchanged(text) }
        let terms = Set(entries.map(\.term))

        let characters = Array(text)
        let words = Self.words(in: characters)
        guard !words.isEmpty else { return .unchanged(text) }

        var cache: [String: Bool] = [:]
        func known(_ word: String) -> Bool {
            if let hit = cache[word] { return hit }
            let answer = isKnownWord(word)
            cache[word] = answer
            return answer
        }
        let scan = Scan(words: words, characters: characters, targets: targets, terms: terms)

        var hits: [(range: Range<Int>, term: String)] = []
        var index = 0
        while index < words.count {
            if let hit = bestHit(startingAt: index, in: scan, known: known) {
                // A span that already is a term is consumed without a rewrite, so
                // none of its words is read again on its own.
                if !hit.isAlreadyTheTerm {
                    hits.append((words[index].range.lowerBound..<words[index + hit.length - 1].range.upperBound,
                                 hit.term))
                }
                index += hit.length
            } else {
                index += 1
            }
        }
        guard !hits.isEmpty else { return .unchanged(text) }

        var output = String()
        output.reserveCapacity(text.count)
        var cursor = 0
        for hit in hits {
            output.append(contentsOf: characters[cursor..<hit.range.lowerBound])
            output.append(hit.term)
            cursor = hit.range.upperBound
        }
        output.append(contentsOf: characters[cursor...])
        return VocabularyReplacer.Outcome(text: output, replacements: hits.count)
    }

    // MARK: - Matching

    /// A term prepared for comparison. Its keys come from `keyCache`: the phonetic
    /// key is a string rewrite per grapheme rule, and a 200-term vocabulary would
    /// otherwise pay for 200 of them on every dictation.
    private struct Target {
        let term: String
        let keys: SpellingSimilarity.Keys
        let letters: UInt64

        init(_ entry: VocabularyEntry) {
            term = entry.term
            keys = VocabularyFuzzyMatcher.cachedKeys(entry.term)
            letters = VocabularyFuzzyMatcher.letterMask(keys.skeleton)
        }
    }

    /// Which letters a skeleton uses, folded onto 64 bits. One edit changes at most
    /// two bits, so `popcount(a ^ b) / 2` is a lower bound on the edit distance: a
    /// filter that is never wrong and costs one instruction, run before the
    /// quadratic distance.
    static func letterMask(_ skeleton: [UInt32]) -> UInt64 {
        skeleton.reduce(0) { $0 | (1 << UInt64($1 % 64)) }
    }

    /// The targets indexed three ways, so a word costs two hash lookups and, only
    /// for a long single word, a scan of the terms of a comparable length.
    private struct Targets {
        let all: [Target]
        private let byLength: [Int: [Target]]
        private let bySkeleton: [[UInt32]: [Target]]
        private let byPhonetic: [[UInt32]: [Target]]

        init(_ targets: [Target]) {
            all = targets
            byLength = Dictionary(grouping: targets, by: { $0.keys.skeleton.count })
            bySkeleton = Dictionary(grouping: targets, by: { $0.keys.skeleton })
            byPhonetic = Dictionary(grouping: targets.filter { $0.keys.phoneticKey.count >= 3 },
                                    by: { $0.keys.phoneticKey })
        }

        /// Whether any term is within `lengthWindow` letters of `count`.
        func hasAny(near count: Int) -> Bool {
            ((count - lengthWindow)...(count + lengthWindow)).contains { byLength[$0] != nil }
        }

        /// The one term closest to `candidate`, or nil when none is close or two tie.
        /// The order is `score`'s: equal skeletons, then equal phonetic keys, then the
        /// fewest edits.
        func closest(to candidate: SpellingSimilarity.Keys, wordCount: Int) -> Target? {
            let length = candidate.skeleton.count
            guard length >= (wordCount > 1 ? 5 : minimumLetters) else { return nil }
            if let same = bySkeleton[candidate.skeleton] { return Self.unique(same) }
            if let sounds = byPhonetic[candidate.phoneticKey] { return Self.unique(sounds) }
            guard wordCount == 1, length >= editDistanceMinimumLetters else { return nil }
            var best: (distance: Int, target: Target)?
            var tied = false
            let letters = letterMask(candidate.skeleton)
            let allowed = max(1, length / 4)
            for count in (length - allowed)...(length + allowed) {
                for target in byLength[count] ?? [] {
                    guard (letters ^ target.letters).nonzeroBitCount <= 2 * allowed else { continue }
                    guard let score = score(candidate, target.keys, wordCount: 1) else { continue }
                    if let current = best {
                        if score < current.distance {
                            best = (score, target)
                            tied = false
                        } else if score == current.distance, target.term != current.target.term {
                            tied = true
                        }
                    } else {
                        best = (score, target)
                    }
                }
            }
            guard let best, !tied else { return nil }
            return best.target
        }

        /// The single term in `targets`, or nil when they name more than one.
        private static func unique(_ targets: [Target]) -> Target? {
            guard let first = targets.first, targets.allSatisfy({ $0.term == first.term }) else { return nil }
            return first
        }
    }

    /// Most letters a word and a term may differ by before the scoring refuses them.
    static let lengthWindow = 3

    private static let keyCacheLock = NSLock()
    nonisolated(unsafe) private static var keyCache: [String: SpellingSimilarity.Keys] = [:]

    /// Keys for a term or a transcript word, computed once per process: the phonetic
    /// key is most of the pass's cost, and both the terms and the everyday words of
    /// a dictation repeat. Cleared wholesale past two thousand spellings, so it
    /// stays a few hundred kilobytes at most.
    static func cachedKeys(_ term: String) -> SpellingSimilarity.Keys {
        keyCacheLock.lock()
        defer { keyCacheLock.unlock() }
        if let hit = keyCache[term] { return hit }
        if keyCache.count > 2_000 { keyCache.removeAll() }
        let keys = SpellingSimilarity.Keys(term)
        keyCache[term] = keys
        return keys
    }

    /// One transcript and one vocabulary, as the scan reads them.
    private struct Scan {
        let words: [Word]
        let characters: [Character]
        let targets: Targets
        /// Every term exactly as stored: a span equal to one is never rewritten.
        let terms: Set<String>
    }

    /// What `bestHit` found at a position.
    private struct Hit {
        /// Words the hit covers.
        let length: Int
        /// What is written in their place.
        let term: String
        /// The span already is a term: consumed, not rewritten.
        let isAlreadyTheTerm: Bool
    }

    /// The longest span starting at `start` that is a spelling of exactly one term,
    /// three words first.
    private static func bestHit(startingAt start: Int,
                                in scan: Scan,
                                known: (String) -> Bool) -> Hit? {
        let words = scan.words, characters = scan.characters, targets = scan.targets
        var length = min(maximumSpanWords, words.count - start)
        while length >= 1 {
            defer { length -= 1 }
            let span = words[start..<(start + length)]
            guard span.allSatisfy({ $0.isCandidate }) else { continue }
            if length > 1, !joinsAsOneSpan(span, characters: characters) { continue }
            guard let first = span.first, let last = span.last else { continue }
            let text = String(characters[first.range.lowerBound..<last.range.upperBound])
            if scan.terms.contains(text) { return Hit(length: length, term: text, isAlreadyTheTerm: true) }
            // The skeleton first, which is cheap: most words have no term of a
            // comparable length, and they never pay for a phonetic key.
            let skeletonLength = span.reduce(0) { $0 + $1.skeletonLength }
            guard skeletonLength >= minimumLetters else { continue }
            guard targets.hasAny(near: skeletonLength) else { continue }
            let keys = cachedKeys(text)
            guard let target = targets.closest(to: keys, wordCount: length) else { continue }
            if length == 1 {
                guard !known(text) else { continue }
            } else {
                // Two ordinary words side by side are text even when their letters
                // spell a term: `la marque` is not `Lamarque`. One must be unknown.
                guard span.contains(where: { !known($0.text) }) else { continue }
            }
            return Hit(length: length, term: target.term, isAlreadyTheTerm: false)
        }
        return nil
    }

    /// Lower is closer; nil when the two are not a pair under this pass's rules.
    static func score(_ candidate: SpellingSimilarity.Keys,
                      _ term: SpellingSimilarity.Keys,
                      wordCount: Int) -> Int? {
        let lhs = candidate.skeleton, rhs = term.skeleton
        guard lhs.count >= minimumLetters, rhs.count >= minimumLetters else { return nil }
        // A cheap length gate before any key comparison: nothing below accepts more
        // than two letters of difference.
        guard abs(lhs.count - rhs.count) <= lengthWindow else { return nil }
        if lhs == rhs { return 0 }
        if candidate.phoneticKey == term.phoneticKey, candidate.phoneticKey.count >= 3 {
            return wordCount > 1 && lhs.count < 5 ? nil : 1
        }
        guard wordCount == 1,
              lhs.count >= editDistanceMinimumLetters, rhs.count >= editDistanceMinimumLetters else { return nil }
        let allowed = max(1, min(lhs.count, rhs.count) / 4)
        guard abs(lhs.count - rhs.count) <= allowed else { return nil }
        let distance = SpellingSimilarity.editDistance(lhs, rhs, atMost: allowed)
        return distance <= allowed ? 1 + distance : nil
    }

    // MARK: - Words

    /// One run of letters and digits in the transcript.
    struct Word {
        let text: String
        /// Character offsets into the transcript.
        let range: Range<Int>
        /// Letters only, in a spaced script, and not part of a link or an address.
        let isCandidate: Bool
        /// Letters once folded, which is what the length index compares. A span's is
        /// the sum of its words', since nothing between them is a letter.
        let skeletonLength: Int
    }

    /// The words of a transcript. An apostrophe or a hyphen separates two words, so
    /// `l'ouisper` offers `ouisper` and `Whisper-Kit` can be read as one span.
    static func words(in characters: [Character]) -> [Word] {
        var words: [Word] = []
        var index = 0
        while index < characters.count {
            guard VocabularyReplacer.isWordCharacter(characters[index]) else {
                index += 1
                continue
            }
            let start = index
            while index < characters.count, VocabularyReplacer.isWordCharacter(characters[index]) {
                index += 1
            }
            let slice = characters[start..<index]
            let isCandidate = !slice.contains(where: { $0.isNumber || VocabularyReplacer.isNonSpacedScript($0) })
                && !touchesALink(start..<index, in: characters)
                && !isElided(start..<index, in: characters)
                && !(slice.first?.isUppercase == true && !isSentenceInitial(start, in: characters))
            let text = String(slice)
            words.append(Word(text: text, range: start..<index, isCandidate: isCandidate,
                              skeletonLength: isCandidate ? SpellingSimilarity.skeleton(text).count : 0))
        }
        return words
    }

    /// Whether the word is the elided half of one: `aujourd` in `aujourd'hui`.
    private static func isElided(_ range: Range<Int>, in characters: [Character]) -> Bool {
        guard range.upperBound < characters.count else { return false }
        let after = characters[range.upperBound]
        return after == "'" || after == "’"
    }

    /// Marks that end a sentence, after which a capital is the sentence's.
    private static let sentenceEnds: Set<Character> = [".", "!", "?", "…"]

    /// Whether the word at `start` opens the transcript or a sentence: nothing but
    /// spaces, quotes and opening brackets between it and the start or a `.`, `!`,
    /// `?`, `…`.
    private static func isSentenceInitial(_ start: Int, in characters: [Character]) -> Bool {
        var index = start - 1
        while index >= 0 {
            let character = characters[index]
            if sentenceEnds.contains(character) { return true }
            guard character.isWhitespace || "«»\"“”(‹›[".contains(character) else { return false }
            index -= 1
        }
        return true
    }

    /// Characters that put a word inside a link, an address or an identifier.
    private static let linkMarks: Set<Character> = ["@", "/", "_", "\\", ":", "#"]

    /// Whether the word sits inside something that is not prose: next to a link mark,
    /// or joined to another word by a dot (`ouisper.com`, `node.js`).
    private static func touchesALink(_ range: Range<Int>, in characters: [Character]) -> Bool {
        if range.lowerBound > 0 {
            let before = characters[range.lowerBound - 1]
            if linkMarks.contains(before) { return true }
            if before == ".", range.lowerBound > 1, VocabularyReplacer.isWordCharacter(characters[range.lowerBound - 2]) {
                return true
            }
        }
        if range.upperBound < characters.count {
            let after = characters[range.upperBound]
            if linkMarks.contains(after) { return true }
            if after == ".", range.upperBound + 1 < characters.count,
               VocabularyReplacer.isWordCharacter(characters[range.upperBound + 1]) {
                return true
            }
        }
        return false
    }

    /// Whether consecutive words are separated only by one space or one hyphen, so
    /// they can be one term heard in pieces. A comma or a full stop between them is a
    /// sentence boundary, not a misheard compound.
    private static func joinsAsOneSpan(_ span: ArraySlice<Word>, characters: [Character]) -> Bool {
        var previous: Word?
        for word in span {
            defer { previous = word }
            guard let previous else { continue }
            let gap = characters[previous.range.upperBound..<word.range.lowerBound]
            guard gap.count == 1, let mark = gap.first, mark == " " || mark == "-" else { return false }
        }
        return true
    }
}
