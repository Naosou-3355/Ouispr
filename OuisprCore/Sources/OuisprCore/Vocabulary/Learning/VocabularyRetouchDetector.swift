// OuisprCore/Sources/OuisprCore/Vocabulary/Learning/VocabularyRetouchDetector.swift
// What the keyboard may report after the user retouched a dictation it typed (lot 1.11).
import Foundation

/// Compares a dictation the keyboard just inserted with the text now around the caret,
/// and returns the words of the dictation the user replaced.
///
/// ### Only the dictation's own words
///
/// The privacy rule of PR 16 is that the keyboard stores nothing the user types. This
/// is the one exception, and it is as narrow as the alignment can make it: the field's
/// text is aligned with the dictation with free ends (`textHasFreeEnds`), so the text
/// before and after the dictation is never part of a span, and a span is reported only
/// when it has dictation words on one side and passes `VocabularyLearningFilter` — a
/// spelling of those same words. Anything else the user typed is read, compared, and
/// forgotten.
///
/// ### When the field no longer holds the dictation
///
/// The answer is nil — not an empty list — when fewer than `minimumMatchedWords`, or
/// less than `minimumMatchedShare` of the dictation's words, are still in place: the
/// field was cleared, sent, or rewritten, or the dictation was too short to anchor (a
/// one-word dictation could align with any word nearby). The keyboard then closes the
/// window and keeps what it last reported.
public enum VocabularyRetouchDetector {

    /// Dictation words that must still be in place for the comparison to count.
    public static let minimumMatchedWords = 2

    /// Share of the dictation's words that must still be in place.
    public static let minimumMatchedShare = 0.6

    /// Longest dictation watched, in words. The host gives the keyboard a bounded
    /// context around the caret; past this a dictation rarely fits in it.
    public static let maximumDictationWords = 60

    /// The observations the field's text implies for `dictated`, or nil when the field
    /// no longer holds the dictation.
    ///
    /// - Parameters:
    ///   - before: `documentContextBeforeInput`.
    ///   - after: `documentContextAfterInput`.
    ///   - isKnownWord: the keyboard's dictionary, when it has one, so a pair the app
    ///     would refuse (a dictionary word on the engine's side) is never written.
    public static func observations(dictated: String, dictationKey: String,
                                    before: String?, after: String?,
                                    isKnownWord: ((String) -> Bool)? = nil) -> [VocabularyLearningObservation]? {
        let context = trimmedContext(dictated: dictated, before: before, after: after)
        guard !context.isEmpty else { return nil }
        let alignment = VocabularyLearningAlignment.align(reference: dictated, text: context, textHasFreeEnds: true)
        guard (1...maximumDictationWords).contains(alignment.referenceCount),
              alignment.matched >= minimumMatchedWords,
              Double(alignment.matched) / Double(alignment.referenceCount) >= minimumMatchedShare else { return nil }
        return alignment.spans.compactMap { span in
            VocabularyLearningFilter.firstAccepted(span, isKnownWord: isKnownWord).map {
                VocabularyLearningObservation(source: $0.source, target: $0.target, dictationKey: dictationKey)
            }
        }
    }

    /// Words kept on each side of the caret beyond the dictation's own count: room for
    /// a word the user split in two while correcting.
    static let contextSlackWords = 4

    /// The host's context cut to the words that can hold the dictation: the last
    /// `n + slack` words before the caret and the first `n + slack` after it, `n` the
    /// dictation's word count. The dictation can sit wholly on either side of the caret,
    /// so each side keeps `n`; the window is then about twice the dictation, however
    /// long the field is — what bounds the alignment's cost per keystroke.
    static func trimmedContext(dictated: String, before: String?, after: String?) -> String {
        let budget = VocabularyLearningAlignment.tokens(in: dictated).count + contextSlackWords
        return String(lastWords(budget, of: before ?? "")) + String(firstWords(budget, of: after ?? ""))
    }

    /// The end of `text` holding its last `count` whitespace-separated words, read from
    /// the end so a long field is not walked whole.
    static func lastWords(_ count: Int, of text: String) -> Substring {
        var words = 0
        var inWord = false
        var index = text.endIndex
        while index > text.startIndex {
            let previous = text.index(before: index)
            if text[previous].isWhitespace {
                if inWord {
                    words += 1
                    if words == count { return text[index...] }
                }
                inWord = false
            } else {
                inWord = true
            }
            index = previous
        }
        return text[...]
    }

    /// The start of `text` holding its first `count` whitespace-separated words.
    static func firstWords(_ count: Int, of text: String) -> Substring {
        var words = 0
        var inWord = false
        var index = text.startIndex
        while index < text.endIndex {
            if text[index].isWhitespace {
                if inWord {
                    words += 1
                    if words == count { return text[..<index] }
                }
                inWord = false
            } else {
                inWord = true
            }
            index = text.index(after: index)
        }
        return text[...]
    }

    /// Whether a dictation is worth watching at all: enough words to anchor, few enough
    /// to fit in the host's context.
    public static func canWatch(_ dictated: String) -> Bool {
        let count = VocabularyLearningAlignment.tokens(in: dictated).count
        return count >= minimumMatchedWords + 1 && count <= maximumDictationWords
    }
}
