// OuisprCore/Sources/OuisprCore/Vocabulary/Learning/VocabularyLearningLedger.swift
// The counts behind automatic learning, and what it learned (lot 1.11).
import Foundation

/// One piece of evidence: in one dictation, the user replaced `source` (what Ouispr
/// wrote) with `target`.
public struct VocabularyLearningObservation: Codable, Equatable, Hashable, Sendable {
    public let source: String
    public let target: String
    /// Which dictation it came from: `VocabularyLearningLedger.dictationKey(for:)` of
    /// the dictation's text. Never the text itself.
    public let dictationKey: String

    public init(source: String, target: String, dictationKey: String) {
        self.source = source
        self.target = target
        self.dictationKey = dictationKey
    }
}

/// A pair automatic learning stored, kept so the vocabulary screen can list it and
/// cancel it in one tap, and so the app can say once that it learned it.
public struct VocabularyLearnedPair: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    /// The engine's spelling, stored as a variant.
    public let source: String
    /// The user's spelling: the entry's term.
    public let target: String
    /// The entry the variant went into.
    public let entryID: UUID
    /// Whether learning created that entry, rather than adding a variant to a term the
    /// user already had. A cancel deletes only an entry learning created.
    public let createdEntry: Bool
    public let date: Date
    /// Whether « Ouispr a appris » has been shown for it.
    public var noticeShown: Bool

    public init(id: UUID = UUID(), source: String, target: String, entryID: UUID,
                createdEntry: Bool, date: Date = Date(), noticeShown: Bool = false) {
        self.id = id
        self.source = source
        self.target = target
        self.entryID = entryID
        self.createdEntry = createdEntry
        self.date = date
        self.noticeShown = noticeShown
    }
}

/// How many dictations said what, per engine spelling, and the pairs learned so far.
///
/// ### The threshold
///
/// A pair is learned once **`requiredDictations` different dictations** carry the same
/// correction of the same engine spelling. One correction can be a typo of the user's
/// own; the same one twice, in two dictations, is a decision. Two observations from one
/// dictation (the same word corrected twice in one text, or the keyboard and the
/// dictation collection both reporting it) are one: evidence is counted per dictation.
///
/// ### Conflicts
///
/// The engine spelling is the key, compared ignoring case (the replacement pass matches
/// that way). When the user corrected it into different spellings, a target is learned
/// only when it reaches the threshold **and** has strictly more dictations than every
/// other target: `pivy` → `Pivi` once and `pivy` → `Pivy` once learns nothing until
/// one of them is seen again.
///
/// ### What it never stores
///
/// The dictated text. A dictation is a short hash of its letters, enough to tell two
/// dictations apart and to recognise the same one from the keyboard and from the
/// collection; the spellings are the replaced words only.
public struct VocabularyLearningLedger: Codable, Equatable, Sendable {

    /// Different dictations a correction needs before it is learned.
    public static let requiredDictations = 2

    /// Engine spellings counted at most; the least recently seen goes first.
    static let maximumCandidates = 300

    /// Dictations remembered per target. Past the threshold more say nothing new.
    static let maximumDictationsPerTarget = 8

    /// The evidence for one engine spelling.
    struct Candidate: Codable, Equatable, Sendable {
        /// Target spelling → the dictations that carried it.
        var targets: [String: [String]]
        var lastSeen: Date
    }

    /// Keyed by `sourceKey(_:)`.
    var candidates: [String: Candidate] = [:]

    /// Newest first.
    public internal(set) var learned: [VocabularyLearnedPair] = []

    public init() {}

    /// How an engine spelling is compared.
    static func sourceKey(_ source: String) -> String {
        source.lowercased()
    }

    /// A short, stable name for a dictation: FNV-1a over its folded letters and digits,
    /// so the keyboard's styled insert and the collection's text of the same dictation
    /// agree, and the text cannot be read back.
    public static func dictationKey(for text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in SpellingSimilarity.skeleton(text).utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return String(hash, radix: 16)
    }

    /// Count one observation. Returns the target to learn when this observation makes
    /// one cross the threshold and dominate, nil otherwise.
    mutating func record(_ observation: VocabularyLearningObservation, at date: Date) -> String? {
        let key = Self.sourceKey(observation.source)
        var candidate = candidates[key] ?? Candidate(targets: [:], lastSeen: date)
        var dictations = candidate.targets[observation.target] ?? []
        if !dictations.contains(observation.dictationKey) {
            dictations.append(observation.dictationKey)
            if dictations.count > Self.maximumDictationsPerTarget { dictations.removeFirst() }
        }
        candidate.targets[observation.target] = dictations
        candidate.lastSeen = date
        candidates[key] = candidate
        trim()

        let count = dictations.count
        guard count >= Self.requiredDictations else { return nil }
        let dominates = candidate.targets.allSatisfy { $0.key == observation.target || $0.value.count < count }
        return dominates ? observation.target : nil
    }

    /// Stop counting an engine spelling: it was learned, or its pair cancelled.
    mutating func forget(source: String) {
        candidates[Self.sourceKey(source)] = nil
    }

    /// Stop counting one target of an engine spelling: its pair is on the ignore list.
    mutating func forget(source: String, target: String) {
        let key = Self.sourceKey(source)
        candidates[key]?.targets[target] = nil
        if candidates[key]?.targets.isEmpty == true { candidates[key] = nil }
    }

    private mutating func trim() {
        guard candidates.count > Self.maximumCandidates else { return }
        let oldest = candidates.sorted { $0.value.lastSeen < $1.value.lastSeen }
            .prefix(candidates.count - Self.maximumCandidates)
        for (key, _) in oldest { candidates[key] = nil }
    }
}
