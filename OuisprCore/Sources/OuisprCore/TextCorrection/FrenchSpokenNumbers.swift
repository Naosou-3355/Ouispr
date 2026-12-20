// FrenchSpokenNumbers.swift
// Spelled-out French numbers in a dictation written as digits:
// « vingt-quatre » → « 24 », « dix-huit heures trente » → « 18h30 ».

import Foundation

/// Turns the numbers a French dictation spelled out into digits.
///
/// WHY a deterministic pass and not the polish prompt alone: the free-polish
/// prompt already asks Apple's model for digits (rule 3 of `PolishNaturalPromptFR`),
/// but the model does it unevenly (the 4 Dec collection has « deux semaines »
/// kept in letters next to « 2 semaines »), and the model does not run at all when
/// polish is off, unavailable, out of time or refused. Alex asked on 8 Dec 2026
/// for numbers in digits, always. So the rule lives here, in plain code that is
/// instant and behaves the same every time, and runs on every finished dictation
/// through `DictationTail` (polished, raw, recovered, in-app).
///
/// WHAT stays in letters, on purpose, because a digit there would be wrong:
/// - « un » / « une » alone: they are articles far more often than numbers
///   (« un ou deux » and « une heure trente » are the exceptions handled);
/// - « neuf » alone, unless a count follows (« neuf heures ») or a plural
///   determiner precedes it (« les neuf »): « un téléphone neuf » means new;
/// - « mille fois », « mille mercis », « mille et une »;
/// - « tous les deux », « toutes les trois » (but « tous les deux jours » → 2);
/// - « à deux pas »;
/// - two numbers said back to back (« deux trois choses »), which is an
///   approximation, not a sum;
/// - the pronoun « deux » (« les deux sont partis », « nous deux », « chacun des deux »)
///   when no counted noun follows (« les deux semaines » → 2);
/// - ordinals built on a number (« vingt et unième », « cent unième »): a number
///   followed by an « …ième » word or by « et unième » is never converted half way;
/// - a bare « mille » as a vague quantity (« mille choses », « un mille »): it is
///   converted only when a unit follows (« mille euros ») or inside a larger
///   number (« deux mille vingt-six »);
/// - names and titles: a number written with a capital letter inside a sentence
///   (« Les Sept Nains »), a capitalised number followed by a capitalised word
///   (« Six Flags »), a number after a regnal first name (« Henri quatre »,
///   « Louis quatorze ») and a few known titles (« les trois mousquetaires »).
///   A closed list on purpose: a capital letter alone cannot tell « Ensuite deux
///   amis » from « Henri quatre »;
/// - anything inside a link or an address.
///
/// Formatting follows what Parakeet itself writes when it outputs digits
/// (« 14h30 », « 3000 »): no space below 10 000, a narrow no-break space between
/// thousands above (« 125 000 »), and before a percent sign (« 97 % »).
public enum FrenchSpokenNumbers {

    /// `text` with its spelled-out numbers written as digits.
    public static func digits(in text: String) -> String {
        let tokens = tokenize(text)
        guard tokens.contains(where: { $0.isWord && isNumberWord($0.text) }) else { return text }
        let rewritten = rewriteNumbers(tokens)
        return finishing(rewritten)
    }

    // MARK: - Vocabulary

    static let units: [String: Int] = [
        "un": 1, "une": 1, "deux": 2, "trois": 3, "quatre": 4,
        "cinq": 5, "six": 6, "sept": 7, "huit": 8, "neuf": 9
    ]
    static let teens: [String: Int] = [
        "dix": 10, "onze": 11, "douze": 12, "treize": 13,
        "quatorze": 14, "quinze": 15, "seize": 16
    ]
    static let tens: [String: Int] = [
        "vingt": 20, "vingts": 20, "trente": 30, "quarante": 40,
        "cinquante": 50, "soixante": 60
    ]
    static let hundreds: Set<String> = ["cent", "cents"]
    static let bigMultipliers: [String: Int] = [
        "million": 1_000_000, "millions": 1_000_000,
        "milliard": 1_000_000_000, "milliards": 1_000_000_000
    ]

    /// Words after which a lone « neuf » is a count, and after which
    /// « tous les deux » is a frequency (« tous les deux jours »).
    static let countFollowers: Set<String> = [
        "heure", "heures", "h", "minute", "minutes", "min", "seconde", "secondes",
        "jour", "jours", "semaine", "semaines", "mois", "an", "ans", "année", "années",
        "fois", "euro", "euros", "dollars", "personnes", "gens", "enfants",
        "kilos", "kg", "km", "kilomètres", "mètres", "cm", "ou", "à", "sur", "pour"
    ]
    /// Entries of `countFollowers` that are function words, not counted nouns.
    static let functionWords: Set<String> = ["ou", "à", "sur", "pour"]
    /// Units a bare « mille » may precede (« mille euros »).
    static let milleUnits: Set<String> = [
        "euro", "euros", "dollars", "kilomètres", "kilos", "mètres", "kg", "km", "cm",
        "habitants", "personnes", "ans", "mots", "pages", "pas"
    ]
    static let pluralDeterminers: Set<String> = [
        "les", "des", "ces", "mes", "tes", "ses", "nos", "vos", "leurs", "aux"
    ]
    /// Words after which « les deux » is the pronoun (« les deux sont partis »).
    static let pronounDeuxFollowers: Set<String> = [
        "sont", "ont", "est", "étaient", "avaient", "vont", "peuvent", "doivent", "veulent",
        "seront", "auront", "iront", "font", "avons", "avez", "êtes", "sommes", "pouvons",
        "pouvez", "allons", "allez", "voulons", "voulez", "devons", "devez", "étions", "étiez",
        "seraient", "auraient", "iraient", "pourraient", "ne", "n", "qui", "que", "qu",
        "se", "s", "y", "ensemble", "aussi"
    ]
    /// Words that make a following « deux » a pronoun when it ends the group.
    static let pronounDeuxBefore: Set<String> = ["les", "nous", "vous", "ces", "eux", "elles"]
    /// « chacun des deux », « l'un des deux »: the word before « des ».
    static let oneOfThemBefore: Set<String> = ["chacun", "chacune", "un", "une", "aucun", "aucune"]
    /// Regnal first names: « Henri quatre », « Louis quatorze ».
    static let regnalNames: Set<String> = [
        "henri", "louis", "charles", "philippe", "françois", "napoléon", "jean", "pie",
        "benoît", "léon", "clément", "grégoire", "édouard", "george", "richard"
    ]
    /// Nouns that make a number part of a known title (« les trois mousquetaires »).
    static let titleNouns: Set<String> = [
        "mousquetaires", "nains", "flags", "glorieuses", "fantastiques", "samouraïs"
    ]
    static let milleIdiomFollowers: Set<String> = ["fois", "merci", "mercis", "excuses", "pardons", "et"]

    static func isNumberPart(_ part: String) -> Bool {
        units[part] != nil || teens[part] != nil || tens[part] != nil
            || hundreds.contains(part) || part == "mille" || bigMultipliers[part] != nil
    }

    /// A word made only of number parts, hyphens and inner « et »
    /// (« vingt-et-un »). « deux-roues » is not one.
    static func isNumberWord(_ word: String) -> Bool {
        let parts = word.lowercased().split(separator: "-").map(String.init)
        guard let first = parts.first, let last = parts.last,
              first != "et", last != "et" else { return false }
        return parts.allSatisfy { $0 == "et" || isNumberPart($0) }
    }

    // MARK: - Tokens

    struct Token {
        let text: String
        let isWord: Bool
    }

    /// Words (letters and inner hyphens) and the gaps between them, in order.
    static func tokenize(_ text: String) -> [Token] {
        var tokens: [Token] = []
        var current = ""
        var currentIsWord = false
        let characters = Array(text)
        for (index, character) in characters.enumerated() {
            let isLetter = character.isLetter
            // A hyphen belongs to the word when letters stand on both sides of it.
            let isInnerHyphen = character == "-" && currentIsWord && !current.isEmpty
                && index + 1 < characters.count && characters[index + 1].isLetter
            let isWordCharacter = isLetter || isInnerHyphen
            if !current.isEmpty, isWordCharacter != currentIsWord {
                tokens.append(Token(text: current, isWord: currentIsWord))
                current = ""
            }
            currentIsWord = isWordCharacter
            current.append(character)
        }
        if !current.isEmpty {
            tokens.append(Token(text: current, isWord: currentIsWord))
        }
        return tokens
    }

    // MARK: - Reading a number

    enum Step: Equatable {
        case start, unit, teen, tens, hundred, et, mille, big
    }

    /// The running value of one number while its words are read, left to right.
    struct Reader {
        var total = 0
        var group = 0
        var last = Step.start
        var tensValue = 0
        var teenValue = 0
        var unitValue = 0
        var lastPart = ""
        var bigBelow = Int.max
        var sawMille = false
        var parts: [String] = []

        var value: Int { total + group }

        /// After nothing, a hundred, « mille » or « million », a new group starts.
        var isFresh: Bool { [.start, .hundred, .mille, .big].contains(last) }

        /// Reads `part` if French grammar lets it continue the number.
        mutating func read(_ part: String) -> Bool {
            let accepted: Bool
            if part == "et" {
                accepted = readEt()
            } else if let unit = FrenchSpokenNumbers.units[part] {
                accepted = readUnit(unit)
            } else if let teen = FrenchSpokenNumbers.teens[part] {
                accepted = readTeen(teen)
            } else if let ten = FrenchSpokenNumbers.tens[part] {
                accepted = readTens(ten, part: part)
            } else if FrenchSpokenNumbers.hundreds.contains(part) {
                accepted = readHundred()
            } else if part == "mille" {
                accepted = readMille()
            } else if let multiplier = FrenchSpokenNumbers.bigMultipliers[part] {
                accepted = readBig(multiplier)
            } else {
                accepted = false
            }
            if accepted {
                lastPart = part
                if part != "et" { parts.append(part) }
            }
            return accepted
        }

        /// « vingt et un », « soixante et onze »: only after twenty to sixty.
        private mutating func readEt() -> Bool {
            guard last == .tens, (20...60).contains(tensValue) else { return false }
            last = .et
            return true
        }

        private mutating func readUnit(_ unit: Int) -> Bool {
            switch last {
            case .et:
                guard unit == 1 else { return false }
            case .tens:
                // « vingt-deux », but « vingt et un » (« quatre-vingt-un » is the exception).
                guard unit != 1 || tensValue == 80 else { return false }
            case .teen:
                // « dix-sept », « soixante-dix-huit ».
                guard teenValue == 10, unit >= 7 else { return false }
            default:
                guard isFresh else { return false }
            }
            group += unit
            unitValue = unit
            last = .unit
            return true
        }

        private mutating func readTeen(_ teen: Int) -> Bool {
            switch last {
            case .et:
                guard teen == 11, tensValue == 60 else { return false }
            case .tens:
                // « soixante-dix », « quatre-vingt-douze ».
                guard tensValue == 60 || tensValue == 80 else { return false }
            default:
                guard isFresh else { return false }
            }
            group += teen
            teenValue = teen
            last = .teen
            return true
        }

        private mutating func readTens(_ ten: Int, part: String) -> Bool {
            // « quatre-vingt(s) »: the four just read becomes eighty.
            if ten == 20, last == .unit, unitValue == 4, lastPart == "quatre", group % 100 == 4 {
                group += 76
                tensValue = 80
                last = .tens
                return true
            }
            guard isFresh, part != "vingts" else { return false }
            group += ten
            tensValue = ten
            last = .tens
            return true
        }

        private mutating func readHundred() -> Bool {
            if [.start, .mille, .big].contains(last), group == 0 {
                group = 100
            } else if last == .unit, (2...9).contains(group) {
                group *= 100
            } else {
                return false
            }
            last = .hundred
            return true
        }

        private mutating func readMille() -> Bool {
            guard !sawMille, last != .mille, last != .et else { return false }
            guard group > 0 || last == .start || last == .big else { return false }
            total += max(group, 1) * 1000
            group = 0
            sawMille = true
            last = .mille
            return true
        }

        private mutating func readBig(_ multiplier: Int) -> Bool {
            guard group > 0, multiplier < bigBelow, !sawMille, last != .et else { return false }
            total += group * multiplier
            group = 0
            bigBelow = multiplier
            last = .big
            return true
        }
    }

    // MARK: - Finding the numbers

    /// One number found in the text, as a span of word indices.
    struct Found {
        let firstWord: Int
        let lastWord: Int
        let value: Int
        let parts: [String]
    }

    /// Indices into `tokens` of the words, and whether only spaces separate each
    /// word from the one before it.
    private static func words(of tokens: [Token]) -> (indices: [Int], spaceBefore: [Bool]) {
        var indices: [Int] = []
        var spaceBefore: [Bool] = []
        for (index, token) in tokens.enumerated() where token.isWord {
            let joinedBySpaces = index >= 2 && tokens[index - 2].isWord
                && tokens[index - 1].text.allSatisfy { $0 == " " }
            spaceBefore.append(joinedBySpaces)
            indices.append(index)
        }
        return (indices, spaceBefore)
    }

    static func findNumbers(in tokens: [Token]) -> [Found] {
        let (wordIndices, spaceBefore) = words(of: tokens)
        let lowered = wordIndices.map { tokens[$0].text.lowercased() }
        var found: [Found] = []
        var index = 0
        while index < lowered.count {
            guard isNumberWord(lowered[index]) else {
                index += 1
                continue
            }
            var reader = Reader()
            var lastAccepted = index - 1
            var cursor = index
            while cursor < lowered.count {
                if cursor > index, !spaceBefore[cursor] { break }
                let word = lowered[cursor]
                if word == "et" {
                    // A separate « et » joins only « vingt et un » / « soixante et onze ».
                    let next = cursor + 1 < lowered.count ? lowered[cursor + 1] : ""
                    guard ["un", "une", "onze"].contains(next), cursor + 1 < spaceBefore.count,
                          spaceBefore[cursor + 1], reader.read("et") else { break }
                    cursor += 1
                    continue
                }
                guard isNumberWord(word) else { break }
                var attempt = reader
                let parts = word.split(separator: "-").map(String.init)
                guard parts.allSatisfy({ attempt.read($0) }) else { break }
                reader = attempt
                lastAccepted = cursor
                cursor += 1
            }
            guard lastAccepted >= index else {
                index += 1
                continue
            }
            found.append(Found(firstWord: index, lastWord: lastAccepted, value: reader.value, parts: reader.parts))
            index = lastAccepted + 1
        }
        return found
    }

    // MARK: - Rewriting

    private static func rewriteNumbers(_ tokens: [Token]) -> String {
        let (wordIndices, spaceBefore) = words(of: tokens)
        let lowered = wordIndices.map { tokens[$0].text.lowercased() }
        let found = findNumbers(in: tokens)
        var replacements: [Int: (lastToken: Int, text: String)] = [:]
        for (position, number) in found.enumerated() {
            // Two numbers back to back (« deux trois choses ») stay in letters.
            let touchesPrevious = position > 0
                && found[position - 1].lastWord + 1 == number.firstWord && spaceBefore[number.firstWord]
            let touchesNext = position + 1 < found.count
                && number.lastWord + 1 == found[position + 1].firstWord && spaceBefore[found[position + 1].firstWord]
            guard !touchesPrevious, !touchesNext else { continue }
            guard !isInsideLink(tokens, from: wordIndices[number.firstWord], to: wordIndices[number.lastWord]) else { continue }
            let context = context(of: number, tokens: tokens, wordIndices: wordIndices,
                                  lowered: lowered, spaceBefore: spaceBefore)
            guard keepsDigits(number, context) else { continue }
            replacements[wordIndices[number.firstWord]] = (wordIndices[number.lastWord], formatted(number.value))
        }

        var output = ""
        var index = 0
        while index < tokens.count {
            if let replacement = replacements[index] {
                output += replacement.text
                index = replacement.lastToken + 1
            } else {
                output += tokens[index].text
                index += 1
            }
        }
        return output
    }

    /// What surrounds a number, read once so `keepsDigits` stays a pure decision.
    struct Context {
        var before: String?
        var beforeThat: String?
        var after: String?
        /// The number ends its group: nothing follows, or punctuation does.
        var endsGroup = true
        /// The words just before / after are joined to the number by spaces only.
        var beforeIsAdjacent = false
        var beforeIsCapitalized = false
        var numberIsCapitalized = false
        var numberStartsSentence = true
        var afterIsCapitalized = false
        /// « vingt et unième »: the number is followed by « et » and an « unième ».
        var followedByEtOrdinal = false
    }

    private static func context(of number: Found, tokens: [Token], wordIndices: [Int],
                                lowered: [String], spaceBefore: [Bool]) -> Context {
        func word(_ index: Int) -> String? {
            lowered.indices.contains(index) ? lowered[index] : nil
        }
        func capitalized(_ index: Int) -> Bool {
            guard wordIndices.indices.contains(index) else { return false }
            return tokens[wordIndices[index]].text.first?.isUppercase ?? false
        }
        var context = Context()
        let first = number.firstWord
        context.before = word(first - 1)
        context.beforeThat = word(first - 2)
        context.after = word(number.lastWord + 1)
        context.beforeIsAdjacent = first > 0 && spaceBefore[first]
        context.beforeIsCapitalized = context.beforeIsAdjacent && capitalized(first - 1)
        context.numberIsCapitalized = capitalized(first)
        // The gap before the number: sentence-ending punctuation or the text start.
        let firstToken = wordIndices[first]
        if firstToken >= 1 {
            context.numberStartsSentence = tokens[firstToken - 1].text.contains { ".!?…\n:".contains($0) }
        }
        let lastToken = wordIndices[number.lastWord]
        if lastToken + 1 < tokens.count {
            let gap = tokens[lastToken + 1]
            context.endsGroup = !gap.text.allSatisfy { $0 == " " } || lastToken + 2 >= tokens.count
        }
        context.followedByEtOrdinal = context.after == "et"
            && (word(number.lastWord + 2)?.hasPrefix("unième") ?? false)
        let next = number.lastWord + 1
        context.afterIsCapitalized = next < wordIndices.count && spaceBefore[next] && capitalized(next)
        return context
    }

    /// Whether a number found in the text reads better as digits in its context.
    static func keepsDigits(_ number: Found, _ context: Context) -> Bool {
        let before = context.before, beforeThat = context.beforeThat, after = context.after
        if number.parts.count == 1, let only = number.parts.first {
            switch only {
            case "un", "une":
                return false
            case "neuf":
                // « un téléphone neuf » means new.
                let isCount = after.map { countFollowers.contains($0) } ?? false
                let isCounted = before.map { pluralDeterminers.contains($0) } ?? false
                if !isCount, !isCounted { return false }
            case "mille":
                if let after, milleIdiomFollowers.contains(after) { return false }
                // A bare « mille » is a vague quantity unless a unit follows.
                if !(after.map { milleUnits.contains($0) } ?? false) { return false }
            case "cent", "cents":
                // « pour cent » after a number becomes « % » below.
                if before == "pour" { return false }
            default:
                break
            }
        }
        // « un mille »: parts « un » + « mille ».
        if number.parts == ["un", "mille"] || number.parts == ["une", "mille"] { return false }
        // Ordinals built on a number: « vingt et unième », « cent unième », « deux cent trentième ».
        if let after {
            if after.hasSuffix("ième") || after.hasSuffix("ièmes") { return false }
        }
        if context.followedByEtOrdinal { return false }
        // « tous les deux », « toutes les trois », « tous deux ».
        let afterTous = before == "tous" || before == "toutes"
            || (before == "les" && (beforeThat == "tous" || beforeThat == "toutes"))
        if afterTous, !(after.map { countFollowers.contains($0) } ?? false) { return false }
        // « à deux pas ».
        if number.value == 2, before == "à", after == "pas" { return false }
        if isPronounDeux(number, context) { return false }
        if isNameOrTitle(context) { return false }
        return true
    }

    /// « les deux sont », « nous deux », « chacun des deux »: « deux » standing for people or things.
    private static func isPronounDeux(_ number: Found, _ context: Context) -> Bool {
        guard number.parts == ["deux"], let before = context.before else { return false }
        let isPronounContext = pronounDeuxBefore.contains(before)
            || (before == "des" && context.beforeThat.map { oneOfThemBefore.contains($0) } ?? false)
        guard isPronounContext else { return false }
        return context.endsGroup || (context.after.map { pronounDeuxFollowers.contains($0) } ?? true)
    }

    /// Names and titles in which a number is part of the name (see the type documentation).
    private static func isNameOrTitle(_ context: Context) -> Bool {
        // « Les Sept Nains »: a capitalised number inside a sentence.
        if context.numberIsCapitalized, !context.numberStartsSentence { return true }
        // « Six Flags »: a capitalised number followed by a capitalised word.
        if context.numberIsCapitalized, context.afterIsCapitalized { return true }
        // « Henri quatre »: a regnal name right before, unless a unit follows (« Louis quatre fois »).
        if context.beforeIsCapitalized, let before = context.before, regnalNames.contains(before),
           !(context.after.map { countFollowers.contains($0) && !functionWords.contains($0) } ?? false) { return true }
        // « les trois mousquetaires ».
        if let after = context.after, titleNouns.contains(after) { return true }
        return false
    }

    /// The whitespace-free chunk around a number looks like a link or an address.
    private static func isInsideLink(_ tokens: [Token], from first: Int, to last: Int) -> Bool {
        let before = tokens[..<first].map(\.text).joined()
        let after = tokens[(last + 1)...].map(\.text).joined()
        let chunk = String(before.reversed().prefix { !$0.isWhitespace }.reversed())
            + tokens[first...last].map(\.text).joined()
            + String(after.prefix { !$0.isWhitespace })
        return chunk.contains("/") || chunk.contains("@") || chunk.lowercased().contains("www")
            || chunk.range(of: #"\.[A-Za-z]"#, options: .regularExpression) != nil
    }

    /// Narrow no-break space, the French separator for thousands and before « % ».
    static let narrowSpace = "\u{202F}"

    static func formatted(_ value: Int) -> String {
        let digits = String(value)
        guard value >= 10_000 else { return digits }
        var groups: [String] = []
        var rest = Substring(digits)
        while !rest.isEmpty {
            groups.insert(String(rest.suffix(3)), at: 0)
            rest = rest.dropLast(3)
        }
        return groups.joined(separator: narrowSpace)
    }

    // MARK: - Times, percentages, « un ou deux »

    /// What a number followed by one of these counts (« 5 jours »), so « heures 5 »
    /// before it is a quantity and not minutes (« huit heures cinq jours par semaine »).
    private static let quantityUnits = "(?i:minutes?|min|secondes?|jours?|fois|personnes?|ans?|années?|mois"
        + "|semaines?|euros?|dollars?|enfants|gens|heures?|kilos?|kg|km|kilomètres?|mètres?|cm|%)"

    /// Rewrites that need the digits already in place.
    static func finishing(_ text: String) -> String {
        var text = text
        // « 18 heures 30 » → « 18h30 » (not « 2 heures 10 minutes »).
        text = replacing(#"\b(\d{1,2}) heures? (\d{1,2})\b(?! ?\#(quantityUnits))"#, in: text) { groups in
            guard let hour = Int(groups[1]), let minute = Int(groups[2]), hour <= 24, (1...59).contains(minute) else { return nil }
            return "\(hour)h" + String(format: "%02d", minute)
        }
        // « 18 heures et demie » → « 18h30 ».
        text = replacing(#"\b(\d{1,2}) heures? et (demie|quart)\b"#, in: text) { groups in
            guard let hour = Int(groups[1]), hour <= 24 else { return nil }
            return "\(hour)h" + (groups[2] == "demie" ? "30" : "15")
        }
        // « une heure trente » → « 1h30 ».
        text = replacing(#"\b[Uu]ne heure (\d{1,2})\b(?! ?\#(quantityUnits))"#, in: text) { groups in
            guard let minute = Int(groups[1]), (1...59).contains(minute) else { return nil }
            return "1h" + String(format: "%02d", minute)
        }
        // « à huit heures » → « à 8h », the form Parakeet writes (« à 11h »).
        text = replacing(#"\b([Àà]|[Vv]ers|[Aa]vant|[Aa]près|[Dd]ès) (\d{1,2}) heures?\b"#, in: text) { groups in
            guard let hour = Int(groups[2]), hour <= 24 else { return nil }
            return "\(groups[1]) \(hour)h"
        }
        // « 97 pour cent » → « 97 % ».
        text = replacing(#"\b(\d+) pour cent\b"#, in: text) { groups in
            "\(groups[1])\(narrowSpace)%"
        }
        // « un ou deux » → « 1 ou 2 », once the other side is a digit.
        text = replacing(#"\b([Uu]ne?) (ou|à) (\d+)\b"#, in: text) { groups in
            "1 \(groups[2]) \(groups[3])"
        }
        return text
    }

    /// Replaces each match of `pattern`; `transform` gets the capture groups
    /// (index 0 is the whole match) and returns nil to leave a match as it is.
    private static func replacing(_ pattern: String, in text: String,
                                  transform: ([String]) -> String?) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let source = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: source.length))
        guard !matches.isEmpty else { return text }
        let output = NSMutableString(string: text)
        for match in matches.reversed() {
            let groups = (0..<match.numberOfRanges).map { index -> String in
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : source.substring(with: range)
            }
            if let replacement = transform(groups) {
                output.replaceCharacters(in: match.range, with: replacement)
            }
        }
        return output as String
    }
}
