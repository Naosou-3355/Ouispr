// ContextOverride.swift
// Real words that are wrong after a given word: « elle ses » for « elle s'est »,
// « il à » for « il a ».

import Foundation

/// Corrections that depend on the previous word, for confusions where both spellings
/// are dictionary words, so the spell checker alone never sees a mistake.
///
/// WHY a short table and not a grammar: each pair below is wrong in practically every
/// sentence it appears in (a subject pronoun is followed by a verb, never by the
/// possessive « ses » or the preposition « à »). A wider rule would need a parser the
/// keyboard does not have. Alex typed « Elle ses explosée » on 30 nov. 2026 (retour 8).
public enum ContextOverride {

    /// Subject pronouns after which a verb is expected.
    static let frenchSubjects: Set<String> = ["il", "elle", "on", "ça", "ca", "qui", "ils", "elles"]

    /// The replacement for `word` after `previousWord`, or nil. French only.
    public static func correction(for word: String, after previousWord: String?, languageCode: String) -> String? {
        guard languageCode == "fr", let previous = previousWord?.lowercased(),
              frenchSubjects.contains(previous) else { return nil }
        let replacement: String
        switch word.lowercased() {
        case "ses", "ces": replacement = "s'est"
        case "à": replacement = previous == "ils" || previous == "elles" ? "ont" : "a"
        default: return nil
        }
        // « ils ses » → « ils se sont » would need two words: leave the plural alone.
        if replacement == "s'est", previous == "ils" || previous == "elles" { return nil }
        return word.first?.isUppercase == true ? replacement.prefix(1).uppercased() + replacement.dropFirst() : replacement
    }
}
