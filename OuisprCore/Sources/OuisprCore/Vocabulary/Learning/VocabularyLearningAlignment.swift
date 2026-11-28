// OuisprCore/Sources/OuisprCore/Vocabulary/Learning/VocabularyLearningAlignment.swift
// Which words of a dictation the user replaced, word by word (automatic learning, lot 1.11).
import Foundation

/// A word-level alignment between what Ouispr wrote and what the user turned it into,
/// and the replaced spans it implies.
///
/// ### What it compares
///
/// Words, not characters: a Levenshtein distance whose symbols are tokens. Two tokens
/// match when they are equal **ignoring case**; sentence marks and quotes around a word
/// are not part of it (`ObservedVariant.surroundingMarks`), so a comma the user added
/// or a full stop the polish removed never makes a word "replaced". An elision is its
/// own token (`l'` + `ouispeur`), so a corrected word after an article is the word
/// alone.
///
/// ### What it returns
///
/// A **span** is a maximal run of operations that are not an exact match: substituted
/// tokens, inserted ones, deleted ones, and tokens equal only once case is ignored
/// (`ouispr` → `Ouispr`). A span with words on both sides becomes a `Substitution`, its
/// two texts cut from the original strings so inner punctuation and apostrophes stay as
/// written (see `Span` for the trimmed alternative). A span with words on one side only — a word added, a filler removed — says
/// nothing about how a word is spelled and is dropped. Whether a substitution is worth
/// learning is `VocabularyLearningFilter`'s question, not this one's.
///
/// ### Free ends, for the keyboard
///
/// The keyboard compares a dictation with the text around the caret, which also holds
/// whatever was in the field before the dictation and whatever the user typed after it.
/// `textHasFreeEnds` makes the text's leading and trailing words free (a semi-global
/// alignment), so only the words aligned with the dictation's own can ever appear in a
/// substitution.
public enum VocabularyLearningAlignment {

    /// One replaced span: what Ouispr wrote, what the user wrote instead.
    public struct Substitution: Codable, Equatable, Hashable, Sendable {
        public let source: String
        public let target: String

        public init(source: String, target: String) {
            self.source = source
            self.target = target
        }
    }

    /// One replaced span, as one or two candidate substitutions: the whole span first,
    /// then — when the span starts or ends with a word added or dropped — the span
    /// without those words. A caller keeps the first one its filter accepts.
    public struct Span: Equatable, Sendable {
        public let alternatives: [Substitution]
    }

    /// The outcome of one alignment.
    public struct Alignment: Equatable, Sendable {
        /// Spans replaced on both sides, in reading order.
        public let spans: [Span]

        /// The whole span of each, in reading order.
        public var substitutions: [Substitution] { spans.compactMap(\.alternatives.first) }
        /// Tokens of the reference matched (ignoring case) by a token of the text.
        public let matched: Int
        /// Substitutions, insertions and deletions inside the aligned region.
        public let edits: Int
        /// Tokens in the reference.
        public let referenceCount: Int

    }

    /// A word of a text: its range in that text, its matching key, and the spelling
    /// keys that price a substitution.
    struct Token {
        let range: Range<String.Index>
        let key: String
        let spelling: SpellingSimilarity.Keys
    }

    /// Longest reference, and longest text, aligned at all. The matrix is their product;
    /// past these the alignment is not worth its cost and nothing is learned.
    static let maximumReferenceTokens = 400
    static let maximumTextTokens = 800

    /// The substitutions that turn `engine` into `corrected`, both texts aligned whole.
    public static func substitutions(engine: String, corrected: String) -> [Substitution] {
        align(reference: engine, text: corrected).substitutions
    }

    /// Align `reference` (what Ouispr wrote) with `text` (what the user has now).
    public static func align(reference: String, text: String, textHasFreeEnds: Bool = false) -> Alignment {
        let left = tokens(in: reference)
        let right = tokens(in: text)
        guard !left.isEmpty, !right.isEmpty,
              left.count <= maximumReferenceTokens, right.count <= maximumTextTokens else {
            return Alignment(spans: [], matched: 0, edits: 0, referenceCount: left.count)
        }
        let operations = backtrace(left, right, freeEnds: textHasFreeEnds)
        return spans(operations, left: left, right: right, reference: reference, text: text)
    }

    // MARK: - Tokens

    /// The words of `text`: whitespace-separated, split after an elision's apostrophe,
    /// trimmed of surrounding marks; a piece with no letter or digit is not a word.
    static func tokens(in text: String) -> [Token] {
        var result: [Token] = []
        var start: String.Index?
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            let next = text.index(after: index)
            if character.isWhitespace {
                if let pieceStart = start { appendPiece(pieceStart..<index, of: text, to: &result) }
                start = nil
            } else {
                if start == nil { start = index }
                // `l'ouispeur`: the elided article ends at its apostrophe.
                if isApostrophe(character), next < text.endIndex, text[next].isLetter, let pieceStart = start {
                    appendPiece(pieceStart..<next, of: text, to: &result)
                    start = next
                }
            }
            index = next
        }
        if let pieceStart = start { appendPiece(pieceStart..<text.endIndex, of: text, to: &result) }
        return result
    }

    private static func isApostrophe(_ character: Character) -> Bool {
        character == "'" || character == "’"
    }

    private static func isMark(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { ObservedVariant.surroundingMarks.contains($0) }
    }

    private static func appendPiece(_ range: Range<String.Index>, of text: String, to result: inout [Token]) {
        var lower = range.lowerBound
        var upper = range.upperBound
        while lower < upper, isMark(text[lower]) { lower = text.index(after: lower) }
        while lower < upper, isMark(text[text.index(before: upper)]) { upper = text.index(before: upper) }
        guard lower < upper else { return }
        let word = text[lower..<upper]
        guard word.contains(where: { $0.isLetter || $0.isNumber }) else { return }
        // The phonetic key is most of a token's cost, and the keyboard re-aligns the
        // same words on every keystroke: the fuzzy pass's process-wide cache.
        result.append(Token(range: lower..<upper, key: word.lowercased(),
                            spelling: VocabularyFuzzyMatcher.cachedKeys(String(word))))
    }

    // MARK: - Alignment

    enum Operation: Equatable {
        /// Equal ignoring case.
        case match(Int, Int)
        case substitute(Int, Int)
        /// A reference token with nothing in the text.
        case delete(Int)
        /// A text token with nothing in the reference.
        case insert(Int)
    }

    /// What replacing one token by another costs: 1 between two spellings of one word
    /// (`SpellingSimilarity.spanScore`), 2 — a deletion plus an insertion — otherwise.
    /// So `euh ouispeur` → `Ouispr` pairs `ouispeur` with `Ouispr` and drops `euh`,
    /// where a flat cost would tie and could pair the filler instead.
    private static func substitutionCost(_ lhs: Token, _ rhs: Token) -> Int {
        if lhs.key == rhs.key { return 0 }
        return SpellingSimilarity.spanScore(lhs.spelling, canonical: rhs.spelling, wordCount: 1) == nil ? 2 : 1
    }

    /// The cheapest edit script, in reading order. With `freeEnds`, text tokens before
    /// and after the aligned region cost nothing and are left out of the script.
    static func backtrace(_ left: [Token], _ right: [Token], freeEnds: Bool) -> [Operation] {
        let rows = left.count, columns = right.count
        let width = columns + 1
        var cost = [Int](repeating: 0, count: (rows + 1) * width)
        for column in 0...columns { cost[column] = freeEnds ? 0 : column }
        for row in 1...rows {
            cost[row * width] = row
            for column in 1...columns {
                let diagonal = cost[(row - 1) * width + column - 1] + substitutionCost(left[row - 1], right[column - 1])
                let up = cost[(row - 1) * width + column] + 1
                let leftCost = cost[row * width + column - 1] + 1
                cost[row * width + column] = min(diagonal, up, leftCost)
            }
        }

        var row = rows
        var column = columns
        if freeEnds {
            // The cheapest place for the reference to end; the latest on a tie, so a
            // replaced last word (`ouispeur` → `Ouispr`, cost 1) is read as replaced
            // rather than as deleted with the new word left over as trailing text.
            var best = 0
            for candidate in 0...columns where cost[rows * width + candidate] <= cost[rows * width + best] {
                best = candidate
            }
            column = best
        }

        var operations: [Operation] = []
        while row > 0 || column > 0 {
            if freeEnds, row == 0 { break }
            let here = cost[row * width + column]
            if row > 0, column > 0 {
                let substitution = substitutionCost(left[row - 1], right[column - 1])
                if here == cost[(row - 1) * width + column - 1] + substitution {
                    operations.append(substitution == 0 ? .match(row - 1, column - 1) : .substitute(row - 1, column - 1))
                    row -= 1
                    column -= 1
                    continue
                }
            }
            if row > 0, here == cost[(row - 1) * width + column] + 1 {
                operations.append(.delete(row - 1))
                row -= 1
            } else {
                operations.append(.insert(column - 1))
                column -= 1
            }
        }
        return operations.reversed()
    }

    /// Group the script into spans and cut each span's two texts.
    private static func spans(_ operations: [Operation],
                              left: [Token], right: [Token],
                              reference: String, text: String) -> Alignment {
        var spans: [Span] = []
        var matched = 0
        var edits = 0
        var current: [Operation] = []

        func cut(_ part: ArraySlice<Operation>) -> Substitution? {
            var lefts: [Int] = [], rights: [Int] = []
            for operation in part {
                switch operation {
                case let .match(lhs, rhs), let .substitute(lhs, rhs):
                    lefts.append(lhs)
                    rights.append(rhs)
                case let .delete(lhs): lefts.append(lhs)
                case let .insert(rhs): rights.append(rhs)
                }
            }
            guard let leftFirst = lefts.first, let leftLast = lefts.last,
                  let rightFirst = rights.first, let rightLast = rights.last else { return nil }
            return Substitution(
                source: String(reference[left[leftFirst].range.lowerBound..<left[leftLast].range.upperBound]),
                target: String(text[right[rightFirst].range.lowerBound..<right[rightLast].range.upperBound])
            )
        }

        func flush() {
            defer { current.removeAll() }
            guard let full = cut(current[...]) else { return }
            var alternatives = [full]
            // The span without the words added or dropped at its edges: `ouispeur` →
            // `Ouispr` inside `euh ouispeur` → `Ouispr`, when the whole span is not a
            // spelling of anything.
            let paired: (Operation) -> Bool = {
                switch $0 {
                case .match, .substitute: return true
                case .delete, .insert: return false
                }
            }
            if let first = current.firstIndex(where: paired), let last = current.lastIndex(where: paired),
               let core = cut(current[first...last]), core != full {
                alternatives.append(core)
            }
            spans.append(Span(alternatives: alternatives))
        }

        for operation in operations {
            switch operation {
            case let .match(lhs, rhs):
                matched += 1
                if reference[left[lhs].range] == text[right[rhs].range] {
                    flush()
                } else {
                    // Equal once case is ignored: a case fix, part of the span.
                    current.append(operation)
                }
            case .substitute, .delete, .insert:
                edits += 1
                current.append(operation)
            }
        }
        flush()
        return Alignment(spans: spans, matched: matched, edits: edits, referenceCount: left.count)
    }
}
