// OuisprCore/Sources/OuisprCore/Vocabulary/VocabularySelectionCandidate.swift
// Whether text selected in any app is worth offering to the vocabulary (lot 1.10).
import Foundation

/// The rule behind the keyboard's « Ajouter au vocabulaire + » pill: what a selection
/// must look like before the toolbar offers to store it.
///
/// ### Why so narrow
///
/// The pill appears in every app, on every selection, under the user's thumb. A pill
/// that offered a paragraph, a phone number or a link would be noise most of the time
/// it shows, so it offers only what reads as a term: one to three words, forty
/// characters at most, with letters in it. It never offers a password field's
/// content, text that spans lines, a link, an e-mail address or a handle, a number,
/// or a term already in the vocabulary.
///
/// The selection is cleaned the way `ObservedVariant` cleans one — sentence marks and
/// quotes dropped at either end, case kept — because a drag that took the comma after
/// a word still meant the word, and the case is the spelling the user wants.
public enum VocabularySelectionCandidate {

    /// Longest term the pill offers, in characters, once cleaned.
    public static let maximumLength = 40

    /// Most words the pill offers.
    public static let maximumWords = 3

    /// The term the pill would store for this selection, or nil for no pill.
    ///
    /// - Parameters:
    ///   - selection: `UITextDocumentProxy.selectedText`, or nil when nothing is
    ///     selected.
    ///   - isSecure: whether the host field is a secure entry. Its text is never read
    ///     into the vocabulary, whatever it looks like.
    ///   - existingTerms: every term the vocabulary already holds, pending keyboard
    ///     adds included. Compared ignoring case.
    public static func term(fromSelection selection: String?,
                            isSecure: Bool,
                            existingTerms: [String]) -> String? {
        guard !isSecure, let selection, !selection.isEmpty else { return nil }
        // Checked before cleaning: a selection that crosses a line is a passage, not a
        // term, even when cleaning would have joined it.
        guard !selection.contains(where: { $0.isNewline }) else { return nil }

        let trimmed = selection.trimmingCharacters(in: ObservedVariant.surroundingMarks.union(.whitespaces))
        let words = trimmed.split(whereSeparator: { $0.isWhitespace })
        guard (1...maximumWords).contains(words.count) else { return nil }
        let term = words.joined(separator: " ")
        guard term.count <= maximumLength else { return nil }

        let letters = term.filter(\.isLetter).count
        let digits = term.filter(\.isNumber).count
        // Two characters at least with a letter in them, and more letters than
        // digits: `C++` and `COVID-19` are terms, `a`, `12h30` and `2026` are not.
        guard term.count >= 2, letters >= 1, letters > digits else { return nil }
        guard !looksLikeAnAddress(term) else { return nil }

        let lowered = term.lowercased()
        guard !existingTerms.contains(where: { $0.lowercased() == lowered }) else { return nil }
        return term
    }

    /// A link, an e-mail address or a handle: an `@`, a scheme, `www.`, or a dotted
    /// name ending in a known top-level domain.
    ///
    /// The domain list is short on purpose. `Node.js` and `Vue.js` are terms, and a
    /// rule that refused every `name.ext` would refuse them.
    static func looksLikeAnAddress(_ text: String) -> Bool {
        let lowered = text.lowercased()
        if lowered.contains("@") || lowered.contains("://") || lowered.hasPrefix("www.") { return true }
        guard !lowered.contains(" "), let dot = lowered.lastIndex(of: ".") else { return false }
        let suffix = lowered[lowered.index(after: dot)...]
        let rest = suffix.split(separator: "/", maxSplits: 1).first.map(String.init) ?? ""
        return topLevelDomains.contains(rest) && dot != lowered.startIndex
    }

    /// The top-level domains a pasted address most often ends in.
    private static let topLevelDomains: Set<String> = [
        "com", "fr", "org", "net", "io", "app", "dev", "co", "uk", "de", "es", "it", "eu",
        "be", "ch", "ca", "us", "info", "biz", "me", "ai", "gouv", "edu", "gov"
    ]
}
