// HyphenatedWords.swift
// French words with a hyphen that are typed in one go: « labas » → « là-bas »,
// « peutetre » → « peut-être », « dismoi » → « dis-moi », « yatil » → « y a-t-il ».

import Foundation

/// The hyphenated French words the keyboard restores when they are typed joined,
/// with or without their accents.
///
/// WHY a closed list: a joined form is replaced only when it is not itself a word.
/// Every entry was checked on 4 Dec 2026 against the keyboard's dictionary
/// (`fr_frequency.json` + `tools/dictionaries/fr_weak.json`, accents folded) and
/// against the macOS French spell checker; the joined forms that are real words
/// were left out (« pardessus », « parla », « entretemps », « plateforme »,
/// « extraterrestre », « email », « basketball », « baseball », and « estelle »
/// for the first name). Alex chose on 4 Dec 2026 to hyphenate the forms the 1990
/// reform allows joined (« weekend », « portemonnaie », « piquenique »…) anyway.
enum HyphenatedWords {

    /// The replacement for a lower-cased typed word, or nil.
    static func replacement(for lowered: String) -> String? {
        guard lowered.count >= 4, !lowered.contains("-") else { return nil }
        return table[fold(lowered)]
    }

    /// A spelling reduced to what a hurried typist enters: no accent, no hyphen,
    /// no space, « œ » as « oe », a typographic apostrophe as a plain one.
    static func fold(_ text: String) -> String {
        text.replacingOccurrences(of: "œ", with: "oe")
            .replacingOccurrences(of: "’", with: "'")
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "fr"))
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
    }

    /// Folded typed form → correct spelling. Each entry is reachable with its
    /// apostrophes typed or left out (« cestadire », « c'estadire »).
    static let table: [String: String] = {
        var table: [String: String] = [:]
        for word in words + numbers {
            let key = fold(word)
            // A spelling that folds to itself (« aujourd'hui ») is already right.
            for typed in [key, key.replacingOccurrences(of: "'", with: "")] where typed != word {
                table[typed] = word
            }
        }
        return table
    }()

    static let words: [String] = places + pronouns + questions + imperatives + family + nouns + reform + elisions

    static let places = [
        "peut-être", "là-bas", "là-haut", "là-dedans", "là-dessus", "là-dessous", "ici-bas",
        "au-dessus", "au-dessous", "au-delà", "au-dehors", "par-delà", "par-derrière", "par-ci",
        "c'est-à-dire", "vis-à-vis", "sur-le-champ", "jusque-là", "avant-hier", "après-demain",
        "après-midi", "soi-disant", "grand-chose", "ci-joint", "ci-dessous", "ci-dessus",
        "aujourd'hui"
    ]

    static let pronouns = [
        "moi-même", "toi-même", "lui-même", "elle-même", "soi-même", "nous-même", "nous-mêmes",
        "vous-même", "vous-mêmes", "eux-mêmes", "elles-mêmes", "celui-ci", "celui-là", "celle-ci",
        "celle-là", "ceux-ci", "ceux-là", "celles-ci", "celles-là", "quelques-uns", "quelques-unes"
    ]

    static let questions = [
        "est-ce", "est-ce que", "qu'est-ce", "qu'est-ce que", "n'est-ce", "n'est-ce pas",
        "a-t-il", "a-t-elle", "a-t-on", "y a-t-il", "va-t-il", "va-t-elle", "va-t-on", "est-il",
        "est-on", "peut-il", "peut-on", "doit-on", "faut-il", "sont-ils", "ont-ils", "ai-je",
        "suis-je", "puis-je", "dois-je", "as-tu", "es-tu", "peux-tu", "veux-tu", "sais-tu",
        "fais-tu", "viens-tu", "vas-tu", "avez-vous", "êtes-vous", "pouvez-vous", "voulez-vous",
        "savez-vous", "pourrais-tu", "pourriez-vous", "voudrais-tu", "voudriez-vous", "aurais-tu"
    ]

    static let imperatives = [
        "dis-moi", "dites-moi", "donne-moi", "donnez-moi", "laisse-moi", "laissez-moi",
        "excuse-moi", "excusez-moi", "attends-moi", "écoute-moi", "écoutez-moi", "regarde-moi",
        "appelle-moi", "rappelle-moi", "envoie-moi", "crois-moi", "aide-moi", "aidez-moi",
        "montre-moi", "dis-lui", "dis-leur", "dis-le", "fais-le", "prends-le", "vas-y", "allez-y",
        "allons-y", "va-t'en"
    ]

    static let family = [
        "grand-père", "grand-mère", "grands-pères", "grands-mères", "grands-parents", "petit-fils",
        "petite-fille", "petits-enfants", "beau-père", "belle-mère", "beau-frère", "belle-sœur",
        "beaux-parents", "demi-frère", "demi-sœur", "arrière-grand-père", "arrière-grand-mère"
    ]

    static let nouns = [
        "rendez-vous", "arc-en-ciel", "rez-de-chaussée", "sous-sol", "petit-déjeuner", "demi-heure",
        "demi-tour", "t-shirt", "t-shirts", "aller-retour", "centre-ville", "grille-pain",
        "casse-tête", "sèche-cheveux", "lave-vaisselle", "lave-linge", "chef-d'œuvre", "bien-être",
        "savoir-faire", "compte-rendu", "va-et-vient", "tête-à-tête", "sang-froid", "sous-titres",
        "science-fiction", "mi-temps", "nord-est", "nord-ouest", "sud-est", "sud-ouest",
        "couvre-feu", "coffre-fort", "garde-robe", "gratte-ciel", "pare-brise", "pare-chocs",
        "procès-verbal", "ex-femme", "ex-mari", "post-it"
    ]

    /// Joined spellings the 1990 reform accepts, hyphenated by Alex's choice.
    static let reform = [
        "week-end", "week-ends", "porte-monnaie", "porte-clés", "pique-nique", "hot-dog",
        "ping-pong", "haut-parleur", "micro-ondes", "faire-part", "passe-temps", "cache-cache",
        "chauve-souris"
    ]

    /// Elisions whose prefix the contraction expander does not know (it splits
    /// c', d', j', l', m', n', s', t' and qu' only): « jusqua » → « jusqu'à ».
    static let elisions = [
        "jusqu'à", "jusqu'au", "jusqu'aux", "jusqu'ici", "jusqu'alors", "jusqu'en",
        "lorsqu'il", "lorsqu'elle", "lorsqu'on", "lorsqu'ils", "lorsqu'elles",
        "puisqu'il", "puisqu'elle", "puisqu'on", "puisqu'ils", "puisqu'elles",
        "quoiqu'il", "quelqu'un", "quelqu'une", "presqu'île"
    ]

    /// Compound numbers from dix-sept to quatre-vingt-dix-neuf, the hyphens of the
    /// traditional spelling (« vingt et un » keeps its spaces).
    static let numbers: [String] = {
        let units = ["deux", "trois", "quatre", "cinq", "six", "sept", "huit", "neuf"]
        let teens = ["dix", "onze", "douze", "treize", "quatorze", "quinze", "seize",
                     "dix-sept", "dix-huit", "dix-neuf"]
        var numbers = ["dix-sept", "dix-huit", "dix-neuf", "quatre-vingts", "quatre-vingt"]
        for tens in ["vingt", "trente", "quarante", "cinquante", "soixante"] {
            numbers += units.map { "\(tens)-\($0)" }
            numbers.append("\(tens) et un")
        }
        numbers += teens.filter { $0 != "onze" }.map { "soixante-\($0)" }
        numbers.append("soixante et onze")
        numbers += (["un"] + units + teens).map { "quatre-vingt-\($0)" }
        return numbers
    }()
}
