// FrenchQuotes.swift
// The « " » key writes French quotation marks: « with a no-break space after it
// when a quote opens, a no-break space and » when it closes.

import Foundation

/// What the « " » key writes in French text, from the characters before the cursor.
///
/// WHY context and not alternation: a keyboard extension cannot see the whole
/// document, and a stored "open/closed" flag goes wrong the moment the user moves
/// the cursor. The text before the cursor answers it: a quote opens at a word
/// boundary, and closes only after a « the same paragraph has not closed yet.
/// Anything else (a digit, as in 15", a link, a code-like token) keeps the plain
/// straight quote, so the key never writes French marks where they would be wrong.
public enum FrenchQuotes {

    /// The no-break space French typography puts inside « ».
    public static let space: Character = "\u{00A0}"
    public static let opening = "«\u{00A0}"
    public static let closing = "\u{00A0}»"

    /// What to write in place of a typed « " ».
    public struct Edit: Equatable {
        /// Characters to delete before the cursor first: the ordinary space typed
        /// before a closing quote (« mot " » → « mot » »).
        public let deleteBefore: Int
        public let text: String
    }

    /// Only the end of the context is read; a paragraph rarely holds an open quote
    /// further back, and the read stays a few microseconds long.
    static let tailLength = 300

    /// The French marks for a « " » typed after `context`, or nil to keep « " ».
    public static func edit(context: String?, languageCode: String) -> Edit? {
        guard languageCode == "fr" else { return nil }
        let context = context ?? ""
        guard !LinkLikeToken.isAtCursor(context: context) else { return nil }
        let paragraph = currentParagraph(of: context)
        guard let last = paragraph.last else { return Edit(deleteBefore: 0, text: opening) }
        let open = isOpen(paragraph)
        if last == " " || last == space {
            if open {
                // « il a dit « bonjour " » : the space the user typed becomes the no-break one.
                return Edit(deleteBefore: 1, text: closing)
            }
            return Edit(deleteBefore: 0, text: opening)
        }
        if opensAfter.contains(last) { return Edit(deleteBefore: 0, text: opening) }
        if open, !last.isNumber { return Edit(deleteBefore: 0, text: closing) }
        return nil
    }

    /// Characters a quote can open right after, without a space (« (« oui ») »).
    static let opensAfter: Set<Character> = ["(", "[", "{", "—", "–", "'", "’", "\t"]

    /// The text after the last line break, limited to `tailLength` characters.
    static func currentParagraph(of context: String) -> Substring {
        let tail = context.suffix(tailLength)
        guard let lineBreak = tail.lastIndex(where: \.isNewline) else { return tail }
        return tail[tail.index(after: lineBreak)...]
    }

    /// Whether the paragraph has a « not yet closed by a ».
    static func isOpen(_ paragraph: Substring) -> Bool {
        var depth = 0
        for character in paragraph {
            if character == "«" { depth += 1 } else if character == "»" { depth = max(0, depth - 1) }
        }
        return depth > 0
    }
}
