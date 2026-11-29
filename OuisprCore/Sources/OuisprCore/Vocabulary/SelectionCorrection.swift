// OuisprCore/Sources/OuisprCore/Vocabulary/SelectionCorrection.swift
// Whether a selected word gets the three-cell strip: keep, correct, memorize (lot 1.0).
import Foundation

/// The rule for offering a correction on a selected word.
///
/// WHY pure and here: the spell checker lives in the keyboard, which has no test
/// bundle. The keyboard hands its answer in; what counts as "a correction worth three
/// cells" is decided and tested here.
public enum SelectionCorrection {

    /// The correction to offer for `term`, or nil.
    ///
    /// - Parameters:
    ///   - term: what `VocabularySelectionCandidate` kept from the selection. It has
    ///     already refused passwords, links, e-mail addresses, paths and known terms.
    ///   - spellCheck: the keyboard's checker, asked once.
    /// - Returns: nil unless `term` is a single word and the checker proposes a
    ///   different, non-empty text for it.
    public static func proposal(for term: String, spellCheck: (String) -> String?) -> String? {
        guard !term.isEmpty,
              term.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              !LinkLikeToken.isAtCursor(context: term)
        else { return nil }
        guard let correction = spellCheck(term)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !correction.isEmpty,
              correction != term
        else { return nil }
        return correction
    }
}
