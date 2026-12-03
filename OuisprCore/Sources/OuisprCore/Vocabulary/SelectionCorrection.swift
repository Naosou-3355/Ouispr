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
    ///   - selection: the host's selection as it is. The strip replaces the whole
    ///     selection, so it is offered only when the selection is the term itself:
    ///     `teh,` would otherwise lose its comma.
    ///   - before: the host's text before the selection, as far as it gives it.
    ///   - after: the host's text after the selection.
    ///   - isAddressField: the field is for a URL or an e-mail address.
    ///   - spellCheck: the keyboard's checker, asked once.
    /// - Returns: nil unless `term` is a single word, outside any link, e-mail
    ///   address or path, and the checker proposes a different, non-empty text for it.
    public static func proposal(for term: String,
                                selection: String,
                                before: String? = nil,
                                after: String? = nil,
                                isAddressField: Bool = false,
                                spellCheck: (String) -> String?) -> String? {
        guard !term.isEmpty, selection == term, !isAddressField,
              term.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              // WHY the neighbours: a double-tap stops at `.` and `/`, so `exmaple`
              // can be selected inside `https://www.exmaple.com`. The token the word
              // sits in is what decides, not the word alone.
              !LinkLikeToken.isAtCursor(context: enclosingToken(of: term, before: before, after: after))
        else { return nil }
        guard let correction = spellCheck(term)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !correction.isEmpty,
              correction != term
        else { return nil }
        return correction
    }

    /// The run of non-space characters the selection sits in.
    static func enclosingToken(of term: String, before: String?, after: String?) -> String {
        let head = LinkLikeToken.trailingToken(of: before ?? "")
        let tail = (after ?? "").prefix { !$0.isWhitespace }
        return head + term + tail
    }
}
