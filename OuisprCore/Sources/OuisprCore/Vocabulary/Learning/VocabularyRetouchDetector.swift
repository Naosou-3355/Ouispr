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
    public static func observations(dictated: String, dictationKey: String,
                                    before: String?, after: String?) -> [VocabularyLearningObservation]? {
        let context = (before ?? "") + (after ?? "")
        guard !context.isEmpty else { return nil }
        let alignment = VocabularyLearningAlignment.align(reference: dictated, text: context, textHasFreeEnds: true)
        guard (1...maximumDictationWords).contains(alignment.referenceCount),
              alignment.matched >= minimumMatchedWords,
              Double(alignment.matched) / Double(alignment.referenceCount) >= minimumMatchedShare else { return nil }
        return alignment.spans.compactMap { span in
            VocabularyLearningFilter.firstAccepted(span, isKnownWord: nil).map {
                VocabularyLearningObservation(source: $0.source, target: $0.target, dictationKey: dictationKey)
            }
        }
    }

    /// Whether a dictation is worth watching at all: enough words to anchor, few enough
    /// to fit in the host's context.
    public static func canWatch(_ dictated: String) -> Bool {
        let count = VocabularyLearningAlignment.tokens(in: dictated).count
        return count >= minimumMatchedWords + 1 && count <= maximumDictationWords
    }
}
