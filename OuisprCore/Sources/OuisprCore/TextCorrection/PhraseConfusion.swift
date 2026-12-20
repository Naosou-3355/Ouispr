// PhraseConfusion.swift
// Confusions only the NEXT word reveals: « ces pas » → « c'est pas », « il la vu »
// → « il l'a vu ». The word already committed is rewritten with the one being
// committed.

import Foundation

/// Rewrites the last two or three words when the last one shows that an earlier one,
/// a real word, was the wrong one.
///
/// WHY a separate pass from `ContextOverride`: these rules change a word the user has
/// already moved past, so the keyboard replaces the whole phrase in one edit, through
/// the same boundary-checked delete as any autocorrection (`AutocorrectCountingSite`),
/// with one Undo for the phrase. The suggestion bar never previews them: tapping a
/// preview replaces only the word being typed.
///
/// Every rule is a closed list on both sides (Alex's validation, 3 Dec 2026): « ces »
/// becomes « c'est » only before « pas », « un », « bien »…, never before a noun.
public enum PhraseConfusion {

    /// A phrase to replace at the end of the context.
    public struct Fix: Equatable {
        /// The exact text at the end of the context that is replaced.
        public let original: String
        /// What replaces it.
        public let replacement: String
    }

    /// A word of the context, with whether a sentence starts at it.
    struct Token {
        let text: String
        let lowered: String
        let atSentenceStart: Bool
    }

    /// The phrase to rewrite at the end of `context`, or nil. French only.
    ///
    /// Nil unless the context ends with a word (the caret right after it) and the
    /// words it uses are separated by exactly one space: a comma or a line between
    /// them means another clause, and the replaced text must be what was typed.
    public static func correction(context: String?, languageCode: String) -> Fix? {
        guard languageCode == "fr", let context, !context.isEmpty else { return nil }
        let tokens = lastTokens(of: context, count: 4)
        guard tokens.count >= 2 else { return nil }

        for (length, rule) in rules {
            guard tokens.count >= length else { continue }
            let phrase = Array(tokens.suffix(length))
            let before = tokens.dropLast(length).last
            guard let replacement = rule(phrase, before) else { continue }
            let original = phrase.map(\.text).joined(separator: " ")
            guard context.hasSuffix(original) else { continue }
            let cased = ContextOverride.matchingCase(replacement, of: original)
            guard cased != original else { continue }
            return Fix(original: original, replacement: cased)
        }
        return nil
    }

    /// Characters read from the end of the context: four words and their spaces.
    static let tailLength = 96

    /// The last `count` words that sit one space apart, ending at the caret.
    static func lastTokens(of context: String, count: Int) -> [Token] {
        // Only the tail is read: this runs at every space, and the whole context can
        // be thousands of characters. A word cut by the tail's start is dropped.
        let tail = context.suffix(Self.tailLength)
        var found: [(text: String, range: Range<String.Index>)] = []
        context.enumerateSubstrings(in: tail.startIndex..., options: .byWords) { sub, range, _, _ in
            guard let sub else { return }
            found.append((sub, range))
            if found.count > count { found.removeFirst() }
        }
        if tail.startIndex != context.startIndex, let first = found.first,
           first.range.lowerBound == tail.startIndex {
            found.removeFirst()
        }
        guard let last = found.last, last.range.upperBound == context.endIndex else { return [] }

        // Keep only the run of words joined by single spaces that reaches the caret.
        var run: [(text: String, range: Range<String.Index>)] = [last]
        for item in found.dropLast().reversed() {
            guard let next = run.first, context[item.range.upperBound..<next.range.lowerBound] == " "
            else { break }
            run.insert(item, at: 0)
        }
        return run.map { item in
            let before = context[..<item.range.lowerBound].trimmingCharacters(in: .whitespaces)
            let opens = before.isEmpty || before.last.map { ".!?…\n".contains($0) } == true
            return Token(text: item.text, lowered: item.text.lowercased(), atSentenceStart: opens)
        }
    }

    // MARK: - Rules

    typealias Rule = (_ phrase: [Token], _ before: Token?) -> String?

    /// Longest phrases first, so « a peu près » wins over « peu près ».
    static let rules: [(Int, Rule)] = [
        (3, aPeuPres),
        (2, laParticiple),
        (2, cesIsCEst),
        (2, etIsEst),
        (2, aIsA),
        (2, ouAtQuestion),
        (2, seQue),
        (2, quantA),
        (2, mesIsMais)
    ]

    /// Subjects of a third-person singular verb, elision removed (« qu'il » → « il »).
    static let subjects: Set<String> = ["il", "elle", "on", "ça", "ca", "qui"]

    static func bare(_ token: Token?) -> String? {
        guard let token else { return nil }
        return token.lowered.split(separator: "'").last.map(String.init) ?? token.lowered
    }

    /// « a peu près » → « à peu près ».
    static let aPeuPres: Rule = { phrase, before in
        guard phrase.map(\.lowered) == ["a", "peu", "près"],
              bare(before).map({ subjects.contains($0) }) != true else { return nil }
        return "à peu près"
    }

    /// Past participles « il la vu » can take, beyond the regular « -é », « -i ».
    static let irregularParticiples: Set<String> = [
        "vu", "vue", "lu", "lue", "eu", "eue", "connu", "connue", "reçu", "reçue",
        "perdu", "perdue", "entendu", "entendue", "attendu", "attendue", "rendu", "rendue",
        "prévenu", "prévenue", "revu", "revue", "déçu", "déçue", "bu", "su", "pu", "voulu",
        "voulue", "battu", "battue", "vendu", "vendue", "tenu", "tenue", "retenu", "retenue",
        "mordu", "mordue", "cru", "crue", "ouvert", "ouverte", "offert", "offerte",
        "couvert", "couverte", "découvert", "découverte", "appris", "apprise", "compris",
        "comprise", "surpris", "surprise", "vécu", "vécue", "convaincu", "convaincue"
    ]

    /// Participles left out on Alex's list: « il la dit » is the present tense too.
    static let ambiguousParticiples: Set<String> = [
        "dit", "dite", "fait", "faite", "écrit", "écrite", "mis", "mise", "pris", "prise"
    ]

    /// « il la vu » → « il l'a vu ».
    ///
    /// A regular participle is recognised by spelling only where no present tense can
    /// share it: « -é », « -ée » (« il la aimée »), and « -i » when « -it » is the
    /// present (« fini » / « finit »), which rules out « il la lui donne ».
    static let laParticiple: Rule = { phrase, before in
        guard phrase[0].lowered == "la", let subject = bare(before), subjects.contains(subject) else {
            return nil
        }
        let participle = phrase[1].lowered
        guard !ambiguousParticiples.contains(participle) else { return nil }
        let isParticiple = irregularParticiples.contains(participle)
            || participle.hasSuffix("é") || participle.hasSuffix("ée")
            || (participle.hasSuffix("i") && participle.count >= 4 && iIsParticiple(participle))
        return isParticiple ? "l'a " + phrase[1].text : nil
    }

    /// The « -i » participles of second- and third-group verbs. A closed list rather
    /// than a dictionary lookup keeps « il la merci » or « il la lundi » out.
    static func iIsParticiple(_ word: String) -> Bool {
        let common: Set<String> = [
            "fini", "finie", "choisi", "choisie", "suivi", "suivie", "servi", "servie",
            "senti", "sentie", "trahi", "trahie", "puni", "punie", "saisi", "saisie",
            "réussi", "réussie", "ravi", "ravie", "nourri", "nourrie", "guéri", "guérie",
            "averti", "avertie", "accueilli", "accueillie", "cueilli", "cueillie",
            "poursuivi", "poursuivie", "envahi", "envahie", "remplie", "rempli",
            "dormi", "menti", "parti", "partie", "sorti", "sortie", "fui"
        ]
        return common.contains(word)
    }

    /// What follows « c'est » and never « ces »: a determiner, a pronoun, an adjective
    /// in the singular. A noun after « ces » keeps it, and so do the adverbs that can
    /// open a plural noun phrase (« ces très beaux jours », « ces tout petits »).
    static let afterCEst: Set<String> = [
        "pas", "un", "une", "le", "la", "ça", "ca", "moi", "toi", "lui", "nous", "vous", "eux",
        "quoi", "comme", "juste", "pour", "sur", "fini", "génial", "normal", "nul", "mieux",
        "possible", "dommage", "clair", "sûr", "super", "cool", "bon", "bien", "vrai", "à",
        "en", "ici", "là", "ce", "cela", "exactement", "top", "grave", "ouf", "sympa", "mort",
        "fou", "simple", "important", "parti", "pareil", "mal", "chiant", "dur", "long",
        "loin", "bizarre", "drôle", "incroyable", "magnifique", "parfait", "gentil",
        "beau", "chaud", "froid", "facile", "difficile", "rien", "quand", "qui",
        "quel", "quelle", "elle", "n'importe", "peut-être", "bientôt"
    ]

    /// « ces pas » → « c'est pas ». The subject case (« il ses ») is `ContextOverride`'s.
    static let cesIsCEst: Rule = { phrase, before in
        guard phrase[0].lowered == "ces", afterCEst.contains(phrase[1].lowered) else { return nil }
        // « il ces » was already turned into « s'est » when « ces » was committed.
        if let subject = bare(before), subjects.contains(subject) { return nil }
        return "c'est " + phrase[1].text
    }

    /// Words after which « et » stays the conjunction: « elle et moi », « il et son
    /// frère », « ça et là », numbers, determiners.
    static let afterEtKept: Set<String> = [
        "moi", "toi", "lui", "elle", "eux", "nous", "vous", "ils", "elles", "je", "tu", "il",
        "on", "son", "sa", "ses", "mon", "ma", "mes", "ton", "ta", "tes", "notre", "votre",
        "nos", "vos", "leur", "leurs", "le", "la", "les", "l'", "un", "une", "des", "du", "de",
        "d'", "puis", "après", "ensuite", "alors", "donc", "là", "deux", "trois", "quatre",
        "cinq", "six", "sept", "huit", "neuf", "dix", "plusieurs", "tous", "toutes", "tout",
        "toute", "ce", "cette", "ces", "cet", "mais", "ou", "si", "quand", "comme", "sans",
        "avec", "pour", "par", "à", "au", "aux", "en", "dans", "sur", "chez", "aussi", "ça"
    ]

    /// « il et parti » → « il est parti ».
    static let etIsEst: Rule = { phrase, before in
        guard phrase[0].lowered == "et", let subject = bare(before),
              ["il", "elle", "on", "ça", "ca", "ce"].contains(subject) else { return nil }
        let next = phrase[1]
        guard !afterEtKept.contains(next.lowered),
              !next.lowered.contains("'") || next.lowered.hasPrefix("qu"),
              next.text.first?.isUppercase != true,
              next.text.first?.isNumber != true else { return nil }
        return "est " + next.text
    }

    /// « a cause » → « à cause ». Never after a subject: « il a demain un rendez-vous ».
    static let aIsA: Rule = { phrase, before in
        let locutions: Set<String> = ["cause", "partir", "côté", "demain", "bientôt"]
        guard phrase[0].lowered == "a", locutions.contains(phrase[1].lowered) else { return nil }
        if let subject = bare(before), subjects.contains(subject) || ["ils", "elles", "y", "tu"].contains(subject) {
            return nil
        }
        return "à " + phrase[1].text
    }

    /// « Ou est » → « Où est », at the start of a question only: « Ou tu viens, ou tu
    /// pars » keeps its « ou ».
    static let ouAtQuestion: Rule = { phrase, _ in
        let verbs: Set<String> = [
            "est", "es", "sont", "va", "vas", "vont", "allez", "allons", "êtes", "étais",
            "était", "étaient", "sommes", "habite", "habites", "habitez", "t'es", "ça", "ca"
        ]
        guard phrase[0].lowered == "ou", phrase[0].atSentenceStart,
              verbs.contains(phrase[1].lowered) else { return nil }
        return "où " + phrase[1].text
    }

    /// « se que » → « ce que », « se qui » → « ce qui ».
    static let seQue: Rule = { phrase, _ in
        let next = phrase[1].lowered
        guard phrase[0].lowered == "se", next == "que" || next == "qui" || next.hasPrefix("qu'")
        else { return nil }
        return "ce " + phrase[1].text
    }

    /// « quand à » → « quant à », and « quand au(x) ».
    static let quantA: Rule = { phrase, _ in
        guard phrase[0].lowered == "quand", ["à", "au", "aux"].contains(phrase[1].lowered) else { return nil }
        return "quant " + phrase[1].text
    }

    /// « mes il » → « mais il ». A possessive is never followed by a subject pronoun.
    static let mesIsMais: Rule = { phrase, _ in
        let next = phrase[1].lowered
        let pronouns: Set<String> = [
            "je", "tu", "il", "elle", "on", "nous", "vous", "ils", "elles", "ça", "ca",
            "si", "quand", "non", "oui"
        ]
        let elided = ["j'", "c'", "qu'", "t'", "s'", "n'"].contains { next.hasPrefix($0) }
        guard phrase[0].lowered == "mes", pronouns.contains(next) || elided else { return nil }
        return "mais " + phrase[1].text
    }
}
