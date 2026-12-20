// ContextOverride.swift
// Real words that are wrong after a given word: « elle ses » for « elle s'est »,
// « il à » for « il a », « tu a » for « tu as », « j'ai mange » for « j'ai mangé ».

import Foundation

/// Corrections that depend on the words before, for confusions where both spellings
/// are dictionary words, so the spell checker alone never sees a mistake.
///
/// WHY a short table and not a grammar: each pair below is wrong in practically every
/// sentence it appears in (a subject pronoun is followed by a verb, never by the
/// possessive « ses » or the preposition « à »). A wider rule would need a parser the
/// keyboard does not have. Alex typed « Elle ses explosée » on 30 nov. 2026 (retour 8);
/// the list was widened on 3 Dec 2026 from the confusions Alex validated, each with
/// the guard that keeps its known false positives out (« un tas de », « j'ai envie »).
///
/// Only the word being committed is changed here. Confusions that are only visible
/// from the word AFTER (« ces pas » → « c'est pas ») live in `PhraseConfusion`.
public enum ContextOverride {

    /// Subject pronouns after which a verb is expected.
    static let frenchSubjects: Set<String> = ["il", "elle", "on", "ça", "ca", "qui", "ils", "elles"]

    /// Third-person singular subjects (« il ma dit », « il peu »).
    static let singularSubjects: Set<String> = ["il", "elle", "on", "ça", "ca", "qui"]

    /// Every subject pronoun, for « il ni a » → « il n'y a ».
    static let allSubjects: Set<String> = [
        "je", "tu", "il", "elle", "on", "nous", "vous", "ils", "elles", "ça", "ca"
    ]

    /// The replacement for `word` after `previousWord`, or nil. French only.
    public static func correction(for word: String, after previousWord: String?, languageCode: String) -> String? {
        correction(for: word, after: previousWord, beforePrevious: nil, languageCode: languageCode)
    }

    /// The replacement for `word`, or nil. French only.
    ///
    /// - Parameters:
    ///   - beforePrevious: the word before `previousWord` (« il » in « il ne peu »).
    ///   - atSentenceStart: the word opens a sentence (« Tas vu ? »).
    ///   - committedByPunctuation: a punctuation mark or a return, not a space, ends
    ///     the word (« je suis la. »).
    ///   - isWord: whether a spelling is in the dictionary.
    public static func correction(
        for word: String,
        after previousWord: String?,
        beforePrevious: String?,
        atSentenceStart: Bool = false,
        committedByPunctuation: Bool = false,
        languageCode: String,
        isWord: (String) -> Bool = { _ in false }
    ) -> String? {
        guard languageCode == "fr" else { return nil }
        let lowered = word.lowercased()
        // « CA » (chiffre d'affaires) and other all-caps tokens are left alone.
        if word.count > 1, word == word.uppercased(), word != lowered { return nil }
        let previous = previousWord?.lowercased()
        let neighbours = FrenchConfusion.Neighbours(
            previous: previous,
            beforePrevious: beforePrevious?.lowercased(),
            atSentenceStart: atSentenceStart || previous == nil,
            committedByPunctuation: committedByPunctuation
        )
        let replacement = FrenchConfusion.replacement(lowered: lowered, around: neighbours, isWord: isWord)
        guard let replacement, replacement != lowered else { return nil }
        return matchingCase(replacement, of: word)
    }

    /// `replacement` with the first letter in upper case when `original`'s is.
    static func matchingCase(_ replacement: String, of original: String) -> String {
        guard original.first?.isUppercase == true else { return replacement }
        return replacement.prefix(1).uppercased() + replacement.dropFirst()
    }
}

/// The French rules, on lower-cased words.
enum FrenchConfusion {

    /// What surrounds the word being committed, lower-cased.
    struct Neighbours {
        let previous: String?
        let beforePrevious: String?
        let atSentenceStart: Bool
        let committedByPunctuation: Bool
    }

    static func replacement(lowered word: String, around neighbours: Neighbours, isWord: (String) -> Bool) -> String? {
        if let fixed = noContext(word) { return fixed }
        if let fixed = HyphenatedWords.replacement(for: word) { return fixed }
        if word == "tas" { return tas(previous: neighbours.previous, atSentenceStart: neighbours.atSentenceStart) }
        guard let previous = neighbours.previous else { return nil }
        let beforePrevious = neighbours.beforePrevious
        if let fixed = afterSubject(word, previous: previous, beforePrevious: beforePrevious) { return fixed }
        if word == "la", neighbours.committedByPunctuation, laIsThere.contains(previous) { return "là" }
        if word == "ou", previous == "par" { return "où" }
        if let fixed = pastParticiple(word, previous: previous, beforePrevious: beforePrevious, isWord: isWord) {
            return fixed
        }
        return infinitive(word, previous: previous, isWord: isWord)
    }

    // MARK: - Without context

    /// Spellings that are never right: « ca », « d'ou », « jusqu'ou ».
    static func noContext(_ word: String) -> String? {
        switch word {
        case "ca": return "ça"
        case "d'ou": return "d'où"
        case "jusqu'ou": return "jusqu'où"
        default: return nil
        }
    }

    // MARK: - « tas » → « t'as »

    /// Words after which « tas » is the verb: a sentence opener or a conjunction,
    /// never a determiner (« un tas de », « le tas »).
    static let tasOpeners: Set<String> = [
        "mais", "et", "si", "quand", "que", "pourquoi", "comment", "alors", "donc",
        "bah", "ben", "ouais", "oui", "non", "ok", "toi", "là", "parce", "puisque", "où"
    ]

    static func tas(previous: String?, atSentenceStart: Bool) -> String? {
        if atSentenceStart { return "t'as" }
        guard let previous, tasOpeners.contains(previous) else { return nil }
        return "t'as"
    }

    // MARK: - After a subject pronoun

    static func afterSubject(_ word: String, previous: String, beforePrevious: String?) -> String? {
        let plural = previous == "ils" || previous == "elles"
        switch word {
        case "ses", "ces":
            // « ils ses » → « ils se sont » would need two words: leave the plural alone.
            return ContextOverride.frenchSubjects.contains(previous) && !plural ? "s'est" : nil
        case "à":
            guard ContextOverride.frenchSubjects.contains(previous) else { return nil }
            return plural ? "ont" : "a"
        case "ma", "ta":
            guard ContextOverride.singularSubjects.contains(previous) || previous == "ne" else { return nil }
            return word == "ma" ? "m'a" : "t'a"
        case "on":
            return plural ? "ont" : nil
        case "son":
            return plural ? "sont" : nil
        case "ce":
            let subjects: Set<String> = ["il", "elle", "on", "ils", "elles", "ça", "ca", "ne"]
            return subjects.contains(previous) ? "se" : nil
        case "peu", "peux", "peut":
            return peut(word, previous: previous, beforePrevious: beforePrevious)
        case "a":
            return previous == "tu" ? "as" : nil
        case "est", "et":
            return previous == "tu" ? "es" : nil
        case "ni":
            return ContextOverride.allSubjects.contains(previous) ? "n'y" : nil
        default:
            return nil
        }
    }

    /// « il peu » → « il peut », « je peu » → « je peux », « un peut » → « un peu ».
    static func peut(_ word: String, previous: String, beforePrevious: String?) -> String? {
        if previous == "un" { return word == "peu" ? nil : "peu" }
        guard word == "peu" else { return nil }
        let subject = previous == "ne" ? beforePrevious : previous
        guard let subject else { return nil }
        if subject == "je" || subject == "tu" { return "peux" }
        return ContextOverride.singularSubjects.contains(subject) ? "peut" : nil
    }

    // MARK: - « je suis la. » → « là »

    /// A « la » right before a punctuation mark after these is the adverb.
    static let laIsThere: Set<String> = [
        "suis", "es", "est", "sommes", "êtes", "sont", "étais", "était", "étions", "étiez",
        "étaient", "serai", "seras", "sera", "serons", "serez", "seront", "reste", "restes",
        "par", "t'es", "c'est"
    ]

    // MARK: - « j'ai mange » → « j'ai mangé »

    /// Forms of « avoir » that are never anything else.
    static let avoir: Set<String> = [
        "ai", "avons", "avez", "ont", "avais", "avait", "avions", "aviez", "avaient",
        "aurai", "auras", "aura", "aurons", "aurez", "auront",
        "aurais", "aurait", "aurions", "auriez", "auraient"
    ]

    /// Words after « avoir » that are not past participles although their « -é »
    /// spelling is a word: « j'ai envie » must not become « envié » (Alex's list,
    /// 3 Dec 2026), « j'ai entre 10 et 20 » not « entré ».
    static let afterAvoirKept: Set<String> = [
        "envie", "hâte", "marre", "honte", "peur", "faim", "soif", "besoin", "confiance",
        "raison", "tort", "horreur", "idée", "sommeil", "chaud", "froid", "mal", "lieu",
        "entre", "contre", "comme", "force", "classe", "cesse", "affaire", "tendance",
        "conscience", "place", "peine", "chance", "rendez", "rendez-vous", "même", "presque",
        "encore", "juste", "toute", "cette", "notre", "votre", "autre", "quelque", "personne",
        "rien", "type", "genre", "style", "mode", "cours", "accès", "droit", "part", "beau",
        "pire", "plupart", "fois", "tête", "carte", "école", "voiture", "maison", "famille",
        "femme", "fille", "frère", "père", "mère", "chose", "année", "semaine", "heure",
        "minute", "seconde", "nouvelle", "nouvelles", "grande", "belle", "bonne", "longue",
        "libre", "propre", "simple", "sage", "vite", "droite", "gauche", "liste", "date",
        "photo", "page", "ligne", "porte", "table", "chambre", "visite", "plume", "rose"
    ]

    static func pastParticiple(
        _ word: String, previous: String, beforePrevious: String?, isWord: (String) -> Bool
    ) -> String? {
        // « j'ai », « t'as », « l'a »: the token keeps its elision.
        let elided = previous.contains("'")
        let bare = previous.split(separator: "'").last.map(String.init) ?? previous
        let isAvoir: Bool
        switch bare {
        case "a":
            // « a » alone is also « à » typed without its accent: trust it only after
            // a subject, or with its elided object (« il l'a »).
            let subjects: Set<String> = ["il", "elle", "on", "ça", "ca", "qui"]
            isAvoir = elided || beforePrevious.map { subjects.contains($0) } == true
        case "as":
            isAvoir = elided || beforePrevious == "tu"
        default:
            isAvoir = avoir.contains(bare)
        }
        guard isAvoir, word.count >= 4, !word.contains("'"), !afterAvoirKept.contains(word),
              isWord(word) else { return nil }
        let stem: Substring
        if word.hasSuffix("er") || word.hasSuffix("ez") || word.hasSuffix("es") {
            stem = word.dropLast(2)
        } else if word.hasSuffix("e") {
            stem = word.dropLast()
        } else {
            return nil
        }
        let participle = String(stem) + "é"
        return isWord(participle) ? participle : nil
    }

    // MARK: - « pour mangé » → « pour manger »

    /// Verbs followed by an infinitive: any « -é, -ée, -és, -ées » after them is one.
    static let beforeInfinitive: Set<String> = [
        "va", "vais", "vas", "allons", "allez", "vont", "aller", "allait", "allais",
        "peux", "peut", "pouvons", "pouvez", "peuvent", "pourrais", "pourrait",
        "veux", "veut", "voulons", "voulez", "veulent", "voudrais", "voudrait",
        "dois", "doit", "devons", "devez", "doivent", "devrais", "devrait",
        "faut", "fallait", "faudrait"
    ]

    /// Prepositions followed by an infinitive or a noun: only « -é » is turned into
    /// « -er », and the nouns that share it are kept. « de » was dropped from the
    /// first list (« étude de marché » → « marcher »).
    static let prepositions: Set<String> = ["pour", "sans", "à"]

    /// Nouns in « -é » whose « -er » spelling is also a verb.
    static let nounsInE: Set<String> = [
        "marché", "côté", "été", "passé", "invité", "employé", "salarié", "blessé",
        "retraité", "associé", "marié", "accusé", "condamné", "délégué", "réfugié",
        "fiancé", "allié", "député", "curé", "pavé", "pâté", "arrêté", "degré", "congé",
        "procédé", "résumé", "comité", "doigté", "abonné", "aîné"
    ]

    static func infinitive(_ word: String, previous: String, isWord: (String) -> Bool) -> String? {
        let strong = beforeInfinitive.contains(previous)
        guard strong || prepositions.contains(previous) else { return nil }
        let endings = strong ? ["ées", "ée", "és", "é"] : ["é"]
        guard let ending = endings.first(where: { word.hasSuffix($0) }), word.count >= 4,
              !nounsInE.contains(word) else { return nil }
        let candidate = String(word.dropLast(ending.count)) + "er"
        return isWord(candidate) ? candidate : nil
    }
}
