// OuisprCore/Sources/OuisprCore/TextCorrection/VocabularyCompletions.swift
// The user's vocabulary terms as keyboard completions (lot 1.10).
import Foundation

/// Offers a vocabulary term in the suggestion bar while the user types its start.
///
/// The `LearnedWordCompletions` rule, for the terms the user wrote down: tap-only
/// (ADR 0004 — the bar offers, it never applies), at most one term, and it takes the
/// first slot. Unlike a learned word, a term keeps its own casing: `Ouispr` is the
/// spelling the user asked for, so `oui` offers `Ouispr`, not `ouispr`.
public enum VocabularyCompletions {

    /// Letters typed before a term is offered. One letter would offer a term on
    /// almost every word.
    public static let minimumPrefix = 2

    /// `completions` with the best term for `typedPrefix` in front, at most `limit`.
    ///
    /// The best term is the shortest one-word term that strictly extends the prefix,
    /// ignoring case and diacritics; ties go to alphabetical order so the bar does
    /// not depend on the file's order. Multi-word terms are not offered: a completion
    /// replaces one word.
    public static func merge(typedPrefix: String,
                             terms: [String],
                             completions: [String],
                             limit: Int = 3) -> [String] {
        guard limit > 0 else { return [] }
        guard let term = bestTerm(for: typedPrefix, in: terms) else {
            return Array(completions.prefix(limit))
        }
        let folded = SpellingSimilarity.fold(term)
        // Lazy: the system list can hold hundreds of words, and only the first few
        // that differ from the term are ever shown.
        let rest = completions.lazy.filter { SpellingSimilarity.fold($0) != folded }.prefix(limit - 1)
        return [term] + rest
    }

    static func bestTerm(for typedPrefix: String, in terms: [String]) -> String? {
        let prefix = SpellingSimilarity.fold(typedPrefix)
        guard prefix.count >= minimumPrefix else { return nil }
        var best: String?
        for term in terms where !term.contains(where: { $0.isWhitespace }) {
            let folded = SpellingSimilarity.fold(term)
            guard folded.count > prefix.count, folded.hasPrefix(prefix) else { continue }
            if let current = best, (current.count, current) <= (term.count, term) { continue }
            best = term
        }
        return best
    }
}
