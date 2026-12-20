// OuisprCore/Sources/OuisprCore/Vocabulary/VocabularyEntry.swift
// One term the user taught Ouispr, and the shapes the engine produces instead (#80).
import Foundation

/// A canonical spelling plus zero or more variants the engine writes in its place.
///
/// ### What an entry does (#80 decision 4, amended by #536)
///
/// **Each variant triggers a replacement** to `term` on the raw transcript. That
/// works for every user, every engine and every language, because it is text and not
/// acoustics — see `VocabularyReplacer`. It is the whole of what an entry does, and
/// it is what keeps the paywall sentence honest.
///
/// It used to be half. #80 decision 7 also put `term` in the polish prompt, which is
/// what let an entry with no variants claim to protect a spelling; #536 measured that
/// claim false on device and withdrew the decision. The prompt no longer carries a
/// term list at all.
///
/// **Since lot 1.10 a term on its own does something again**, and nothing of it
/// rests on the prompt: `VocabularyFuzzyMatcher` rewrites an unknown word that is a
/// close spelling of the term (`pivy` for `Pivi`, never the dictionary word
/// `pivot`), the keyboard never autocorrects the term and offers it as a completion,
/// and the polish grounding check accepts it. See `hasEffect`.
///
/// ### Why `variants` can be empty
///
/// A user often does not know yet how Ouispr will misspell a word, so the add sheet
/// saves a term on its own, to watch (#819); entries stored before #536 have none
/// either. `init?` and `isValid` accept them; the list says what they still do
/// (recognised, protected) rather than claiming a replacement they do not make.
///
/// ### Why there is no language tag (#80 decision 9)
///
/// A term is a spelling, not a sentence: `Kubernetes` is `Kubernetes` in French and
/// in English, and asking the user which language their company's name belongs to is
/// a question with no good answer. The accepted consequence is written on the issue:
/// if #288 ever forces tagging, it is a migration on data that survives a reinstall.
///
/// ### Why `id`
///
/// The brief names four fields. The fifth is SwiftUI's: a `List` needs stable
/// identity per row, and `term` cannot supply it while the user is mid-edit on a
/// duplicate. `TranscriptionRecord` carries one for the same reason.
public struct VocabularyEntry: Codable, Identifiable, Equatable, Sendable {

    /// Longest accepted `term`, and longest accepted variant (#80 decision 10).
    ///
    /// A hundred characters is far beyond any real technical term; the limit exists
    /// so a paste accident cannot put a paragraph into the matcher, where it would
    /// cost a scan of the whole transcript per character and match nothing.
    public static let maxFieldLength = 100

    public let id: UUID

    /// The canonical spelling. What replacements emit.
    public let term: String

    /// What the engine produces instead. May be empty: the entry then replaces
    /// nothing exactly, and acts only through the fuzzy pass and the keyboard —
    /// see `hasVariants` and `hasEffect`.
    public let variants: [String]

    /// The per-entry switch (#80 decision 8). The replacement is silent, so this and
    /// the global toggle are the only two places a user can stop one.
    public let isEnabled: Bool

    public let dateAdded: Date

    /// Words that must appear near a match for a variant to apply, or empty for an
    /// unconditional replacement — which is every entry stored so far.
    ///
    /// **Stored, not yet read for matching** (lot 1.10). It exists now so the file
    /// format carries it before anything depends on it: an entry written by a build
    /// that knows the field must still decode in one that does not, and the reverse.
    /// `VocabularyReplacer` carries it on its rules and ignores it until the
    /// conditional rule is designed.
    public let contextWords: [String]

    /// Where an entry came from, or nil for one stored before lot 1.10 (which were
    /// all typed by hand or accepted from a suggestion).
    public let origin: Origin?

    /// Where an entry came from. A raw string so an unknown future value decodes as
    /// nil rather than failing the whole file — see `init(from:)`.
    public enum Origin: String, Codable, Sendable {
        /// Typed in the add sheet.
        case manual
        /// Added from the keyboard's « Ajouter au vocabulaire » pill.
        case keyboard
        /// Accepted from the History suggestions (#512), or stored by automatic
        /// learning from the user's corrections (lot 1.11, `VocabularyLearner`).
        case learned
    }

    /// Build an entry from user input, or refuse.
    ///
    /// Refuses only on the term, because the term is the entry: an empty or
    /// over-long canonical spelling has nothing to store. Variants are cleaned
    /// rather than refused — an over-long or duplicated one is dropped and the rest
    /// of the entry survives, which is what a user who pasted a stray line expects.
    ///
    /// A variant **byte-identical** to its term is dropped, and so is a variant that
    /// merely repeats another with different case.
    ///
    /// A variant that differs from its term only by case is **kept**, deliberately.
    /// `ampli` for `Ampli` is not a no-op: an engine writing a proper noun in
    /// lowercase is the commonest mangling there is, and it is the one thing a
    /// case-insensitive matcher can fix on its own. `VocabularyReplacer` treats that
    /// rule as a fixed point rather than as a cycle.
    public init?(term: String,
                 variants: [String] = [],
                 isEnabled: Bool = true,
                 id: UUID = UUID(),
                 dateAdded: Date = Date(),
                 contextWords: [String] = [],
                 origin: Origin? = nil) {
        let cleanTerm = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTerm.isEmpty, cleanTerm.count <= Self.maxFieldLength else { return nil }

        var seen = Set<String>()
        var cleanVariants: [String] = []
        for variant in variants {
            let clean = variant.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, clean.count <= Self.maxFieldLength else { continue }
            guard clean != cleanTerm else { continue }
            guard seen.insert(clean.lowercased()).inserted else { continue }
            cleanVariants.append(clean)
        }

        self.id = id
        self.term = cleanTerm
        self.variants = cleanVariants
        self.isEnabled = isEnabled
        self.dateAdded = dateAdded
        self.contextWords = Self.cleanedContextWords(contextWords)
        self.origin = origin
    }

    /// Context words trimmed, emptied ones and case duplicates dropped, by the
    /// variants' rules.
    private static func cleanedContextWords(_ words: [String]) -> [String] {
        var seen = Set<String>()
        var clean: [String] = []
        for word in words {
            let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= maxFieldLength else { continue }
            guard seen.insert(trimmed.lowercased()).inserted else { continue }
            clean.append(trimmed)
        }
        return clean
    }

    /// Whether an entry that came off disk still satisfies what `init?` enforces.
    ///
    /// `Codable` synthesises its own initialiser and cannot be routed through the
    /// failable one, so the file is the one place an invalid entry can enter — and
    /// that file lives in a container anyone with the device can edit. The store
    /// filters on this at load; nothing else has to remember to.
    ///
    /// **Rebuilt and compared rather than re-checked.** A second list of conditions
    /// beside `init?` is a list that drifts from it, and it already had: a term of
    /// three spaces passed, so did an empty variant, a duplicate differing only in
    /// case, and a variant byte-identical to its own term. Routing through the real
    /// initialiser makes the two impossible to disagree — whatever `init?` cleans or
    /// refuses, this refuses.
    public var isValid: Bool {
        let rebuilt = VocabularyEntry(
            term: term, variants: variants, isEnabled: isEnabled, id: id, dateAdded: dateAdded,
            contextWords: contextWords, origin: origin
        )
        return rebuilt == self
    }

    /// Whether this entry rewrites anything exactly: it has at least one variant.
    ///
    /// What used to be `hasEffect` (#536). Kept as its own question because three
    /// places need precisely it: the replacer's idempotence filter (only an entry
    /// with variants can emit its term exactly), a merge from History (which adds a
    /// variant or adds nothing), and the sheet footer that invites a variant.
    public var hasVariants: Bool {
        !variants.isEmpty
    }

    /// Whether this entry can change a transcript at all.
    ///
    /// Separate from `isValid` on purpose, and the separation is the whole design:
    /// `isValid` decides what may be **stored**, and the store filters on it at load,
    /// so folding this rule into it would silently delete entries.
    ///
    /// Since lot 1.10 a term alone counts: the fuzzy pass recognises close spellings
    /// of it (`VocabularyFuzzyMatcher.canRecognise`). A term too short for that pass
    /// (`AI`, `Go`) and without variants still answers `false` — the keyboard still
    /// protects it from autocorrect, which is what the list says on its row.
    public var hasEffect: Bool {
        hasVariants || VocabularyFuzzyMatcher.canRecognise(term)
    }

    /// The same entry with its switch flipped. Used by the list's per-row toggle.
    public func enabled(_ newValue: Bool) -> VocabularyEntry {
        VocabularyEntry(
            term: term, variants: variants, isEnabled: newValue, id: id, dateAdded: dateAdded,
            contextWords: contextWords, origin: origin
        ) ?? self
    }

    /// The same entry with more variants, appended after its own (#723).
    ///
    /// Used when a variant picked in History belongs to a term already stored: the
    /// user means "Ouispr also writes this one", not "make a second entry". Routed
    /// through `init?` so a variant already present, or equal to the term, is cleaned
    /// away exactly as the add sheet would clean it. The id, the date and the
    /// per-entry switch are kept: the entry is the same entry.
    public func addingVariants(_ newVariants: [String]) -> VocabularyEntry {
        VocabularyEntry(
            term: term, variants: variants + newVariants, isEnabled: isEnabled, id: id, dateAdded: dateAdded,
            contextWords: contextWords, origin: origin
        ) ?? self
    }

    /// The same entry with the term and variants the edit sheet now holds.
    ///
    /// WHY a helper rather than a fresh `init?` in the sheet: the sheet only shows
    /// the term and its variants, so building the entry from its two fields dropped
    /// everything else, and an entry Ouispr learned on its own lost its origin (and
    /// left « Appris automatiquement ») the moment it was corrected. Everything the
    /// sheet does not show is carried over: id, date, switch, context words, origin.
    public func editing(term newTerm: String, variants newVariants: [String]) -> VocabularyEntry? {
        VocabularyEntry(
            term: newTerm, variants: newVariants, isEnabled: isEnabled, id: id, dateAdded: dateAdded,
            contextWords: contextWords, origin: origin
        )
    }

    /// The variants as the add sheet writes them: one comma-separated line.
    public var variantsLine: String {
        variants.joined(separator: ", ")
    }

    /// Split a comma-separated line into candidate variants.
    ///
    /// Static and on the model rather than in the view, so the harness and the tests
    /// parse a user's line exactly the way the sheet does.
    public static func variants(fromLine line: String) -> [String] {
        line.split(separator: ",").map { String($0) }
    }
}

// MARK: - Decoding older files

extension VocabularyEntry {

    private enum CodingKeys: String, CodingKey {
        case id, term, variants, isEnabled, dateAdded, contextWords, origin
    }

    /// Decodes every file written so far: `contextWords` and `origin` arrived in
    /// lot 1.10, so a file without them reads as unconditional and of unknown origin.
    /// An `origin` this build does not know is read as nil rather than failing the
    /// entry — and with it, through `[VocabularyEntry]`, the whole vocabulary.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        term = try container.decode(String.self, forKey: .term)
        variants = try container.decode([String].self, forKey: .variants)
        isEnabled = try container.decode(Bool.self, forKey: .isEnabled)
        dateAdded = try container.decode(Date.self, forKey: .dateAdded)
        contextWords = try container.decodeIfPresent([String].self, forKey: .contextWords) ?? []
        let rawOrigin = try? container.decodeIfPresent(String.self, forKey: .origin)
        origin = rawOrigin.flatMap(Origin.init(rawValue:))
    }

    /// `contextWords` and `origin` are written only when they say something, so a
    /// vocabulary that uses neither keeps the exact shape older builds wrote.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(term, forKey: .term)
        try container.encode(variants, forKey: .variants)
        try container.encode(isEnabled, forKey: .isEnabled)
        try container.encode(dateAdded, forKey: .dateAdded)
        if !contextWords.isEmpty { try container.encode(contextWords, forKey: .contextWords) }
        try container.encodeIfPresent(origin, forKey: .origin)
    }
}
