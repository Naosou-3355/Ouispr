// OuisprCore/Sources/OuisprCore/Vocabulary/Learning/VocabularyLearner.swift
// Silent automatic vocabulary learning: evidence in, entries out (lot 1.11).
import Foundation

/// Turns the user's corrections of their dictations into vocabulary entries, without
/// asking.
///
/// ### The decision (Alex, 28 Nov 2026)
///
/// Learning is **silent**: no validation prompt. What protects the vocabulary instead:
/// `VocabularyLearningFilter` (a plausible spelling of the same word, never an address,
/// a number, punctuation alone or an ordinary-word swap), the threshold of two
/// concordant corrections in two different dictations (`VocabularyLearningLedger`),
/// the ignore list that keeps a cancelled pair from ever coming back, and a discreet
/// « Ouispr a appris : X → Y » the next time the app is in front, with one-tap cancel
/// in the vocabulary screen.
///
/// ### Evidence
///
/// - **The dictation collection's « Bonne version »** (`learn(fromCorrection:of:)`):
///   aligned against the sample's `raw`, the transcript after the vocabulary pass and
///   before the cleanup. `raw` rather than `engineRaw`: a word the vocabulary already
///   rewrote is not a misspelling the user still sees, and every other word of `raw`
///   is the engine's own spelling — which is what a variant must be for the replacement
///   pass, which runs on the engine's output, to fire.
/// - **A retouch in the keyboard** (`drainKeyboardInbox()`): a word of a dictation the
///   keyboard had just typed, replaced in the field (`VocabularyLearningInbox`).
///
/// Both go through `observe(_:)`, which applies the filter again with the system
/// dictionary (the keyboard has none) and counts per dictation.
///
/// ### Single writer
///
/// Runs in OuisprApp only. It writes `vocabulary.json` through `VocabularyStore`, so
/// the store's cap, duplicate rule and switch hold, and its own ledger file, which
/// nothing else writes.
///
/// ### Pro
///
/// Learning is part of what Pro adds to the vocabulary
/// (`VocabularyAvailability.suggestionsAreUnlocked`). Without it nothing is counted,
/// nothing learned; cancelling and listing what was learned stay available, as every
/// removal does.
@MainActor
public final class VocabularyLearner: ObservableObject {

    public static let shared = VocabularyLearner()

    /// What was learned, newest first, as the vocabulary screen lists it.
    @Published public private(set) var learned: [VocabularyLearnedPair]

    /// The pairs « Ouispr a appris » has not shown yet, newest first.
    public var unshownPairs: [VocabularyLearnedPair] {
        learned.filter { !$0.noticeShown }
    }

    /// Whether a word is ordinary text, for the filter's last two rules. Installed by
    /// OuisprApp with the system dictionary; nil leaves those rules to pass.
    public var isKnownWord: ((String) -> Bool)?

    nonisolated static let fileName = "vocabulary-learning.json"

    nonisolated public static var defaultFileURL: URL? {
        AppGroup.containerURL?.appendingPathComponent(fileName)
    }

    private var ledger: VocabularyLearningLedger
    private let fileURL: URL?
    private let vocabulary: VocabularyStore
    private let ignoreList: VocabularySuggestionIgnoreList
    private let inbox: VocabularyLearningInbox?
    private let isUnlocked: () -> Bool

    init(fileURL: URL? = VocabularyLearner.defaultFileURL,
         vocabulary: VocabularyStore? = nil,
         ignoreList: VocabularySuggestionIgnoreList = VocabularySuggestionIgnoreList(),
         inbox: VocabularyLearningInbox? = .appGroup,
         isUnlocked: @escaping () -> Bool = { VocabularyAvailability.suggestionsAreUnlocked }) {
        self.fileURL = fileURL
        // Resolved here, not as the default argument, which is evaluated outside the actor.
        self.vocabulary = vocabulary ?? .shared
        self.ignoreList = ignoreList
        self.inbox = inbox
        self.isUnlocked = isUnlocked
        let loaded = Self.load(from: fileURL)
        self.ledger = loaded.ledger
        self.ledgerUnreadable = loaded.unreadable
        self.learned = loaded.ledger.learned
    }

    /// The ledger file exists but could not be read (a launch before the first
    /// unlock). Nothing is counted or written until it can be: an empty ledger
    /// written over it would lose every count and every learned pair.
    private var ledgerUnreadable: Bool

    /// Whether both files this learner writes from are mirrored in memory. Re-reads
    /// whichever could not be read, so the first call after the unlock heals.
    private func canWrite() -> Bool {
        if ledgerUnreadable {
            let loaded = Self.load(from: fileURL)
            ledger = loaded.ledger
            ledgerUnreadable = loaded.unreadable
            if learned != ledger.learned { learned = ledger.learned }
        }
        return !ledgerUnreadable && vocabulary.recoverIfUnreadable()
    }

    // MARK: - Evidence

    /// Count the substitutions between a collected dictation and the « Bonne version »
    /// the user wrote for it. Returns what this learned.
    @discardableResult
    public func learn(fromCorrection correction: String, of sample: DictationSample,
                      at date: Date = Date()) -> [VocabularyLearnedPair] {
        guard isUnlocked() else { return [] }
        let dictationKey = VocabularyLearningLedger.dictationKey(for: sample.finalText)
        let alignment = VocabularyLearningAlignment.align(reference: sample.raw, text: correction)
        let observations = alignment.spans.compactMap { span in
            VocabularyLearningFilter.firstAccepted(span, isKnownWord: isKnownWord).map {
                VocabularyLearningObservation(source: $0.source, target: $0.target, dictationKey: dictationKey)
            }
        }
        return observe(observations, at: date)
    }

    /// Count what the keyboard saw the user retouch, and empty its inbox. Called when
    /// the app comes forward. Idempotent.
    @discardableResult
    public func drainKeyboardInbox(at date: Date = Date()) -> [VocabularyLearnedPair] {
        guard let inbox, canWrite() else { return [] }
        let observations = inbox.drain()
        guard isUnlocked() else { return [] }
        return observe(observations, at: date)
    }

    /// Count observations, learn what crosses the threshold. Returns what was learned.
    @discardableResult
    public func observe(_ observations: [VocabularyLearningObservation],
                        at date: Date = Date()) -> [VocabularyLearnedPair] {
        guard isUnlocked(), !observations.isEmpty, canWrite() else { return [] }
        pruneVanished()
        var newlyLearned: [VocabularyLearnedPair] = []
        for observation in Set(observations).sorted(by: Self.readingOrder) {
            let substitution = VocabularyLearningAlignment.Substitution(
                source: observation.source, target: observation.target
            )
            guard VocabularyLearningFilter.accepts(substitution, isKnownWord: isKnownWord) else { continue }
            guard !ignoreList.isLearnedIgnored(source: observation.source, target: observation.target) else {
                ledger.forget(source: observation.source, target: observation.target)
                continue
            }
            guard !isAlreadyLearned(source: observation.source) else { continue }
            guard let target = ledger.record(observation, at: date) else { continue }
            if let pair = store(source: observation.source, target: target, at: date) {
                ledger.forget(source: observation.source)
                ledger.learned.insert(pair, at: 0)
                newlyLearned.append(pair)
            }
        }
        commit()
        if !newlyLearned.isEmpty {
            PersistentLog.log(.diagnosticProbe(
                component: "VocabularyLearner", instanceID: "0", action: "learned",
                details: "pairs=\(newlyLearned.count)"
            ))
        }
        return newlyLearned
    }

    // MARK: - The vocabulary screen

    /// Undo a learned pair: its variant leaves the entry (the entry too, when learning
    /// created it and nothing else is in it), and the pair goes on the ignore list so
    /// it is never learned again.
    @discardableResult
    public func cancel(_ id: UUID) -> Bool {
        guard let pair = ledger.learned.first(where: { $0.id == id }) else { return false }
        if let entry = vocabulary.entries.first(where: { $0.id == pair.entryID }) {
            let reduced = entry.removingVariant(pair.source)
            let removed: Bool
            if pair.createdEntry, entry.origin == .learned, !reduced.hasVariants,
               entry.term == pair.target {
                removed = vocabulary.delete(id: entry.id)
            } else {
                removed = reduced == entry || vocabulary.update(reduced)
            }
            guard removed else { return false }
        }
        ignoreList.ignoreLearned(source: pair.source, target: pair.target)
        ledger.forget(source: pair.source)
        ledger.learned.removeAll { $0.id == id }
        commit()
        return true
    }

    /// Mark every pair as announced. Called once « Ouispr a appris » has been shown.
    public func markNoticesShown() {
        guard ledger.learned.contains(where: { !$0.noticeShown }) else { return }
        for index in ledger.learned.indices { ledger.learned[index].noticeShown = true }
        commit()
    }

    /// Drop the records whose variant the user has since removed by hand — a deleted
    /// entry, an edited variant, **Reset vocabulary**. Their pairs go on the ignore
    /// list as a cancel would: the user took them out, and relearning them would put
    /// back what they removed.
    public func pruneVanished() {
        // An entry missing because the vocabulary could not be read or decoded was
        // not removed by the user: taking it as removed would ignore its pair for good.
        guard canWrite(), vocabulary.fileState == .ok else { return }
        let vanished = ledger.learned.filter { pair in
            guard let entry = vocabulary.entries.first(where: { $0.id == pair.entryID }) else { return true }
            return !entry.variants.contains { $0.lowercased() == pair.source.lowercased() }
        }
        guard !vanished.isEmpty else { return }
        for pair in vanished {
            ignoreList.ignoreLearned(source: pair.source, target: pair.target)
        }
        let gone = Set(vanished.map(\.id))
        ledger.learned.removeAll { gone.contains($0.id) }
        commit()
    }

    // MARK: - Storing

    /// Whether the engine spelling already does something: it is a variant of a stored
    /// entry (learned, or written by hand). Learning it again would add nothing, and
    /// learning it toward another term would make two entries fight over it.
    private func isAlreadyLearned(source: String) -> Bool {
        let needle = source.lowercased()
        return vocabulary.entries.contains { entry in
            entry.term == source || entry.variants.contains { $0.lowercased() == needle }
        }
    }

    /// Put the pair in the vocabulary: as a variant of the stored term when there is
    /// one, as a new entry otherwise. Nil when the store refused (full, switched off)
    /// or when the target is itself another entry's variant, which the replacement
    /// pass would rewrite away.
    private func store(source: String, target: String, at date: Date) -> VocabularyLearnedPair? {
        let targetNeedle = target.lowercased()
        let targetIsAVariant = vocabulary.entries.contains { entry in
            entry.variants.contains { $0.lowercased() == targetNeedle }
        }
        guard !targetIsAVariant else { return nil }

        if let existing = vocabulary.entry(matchingTerm: target) {
            let merged = existing.addingVariants([source])
            guard merged != existing, vocabulary.update(merged) else { return nil }
            return VocabularyLearnedPair(source: source, target: existing.term, entryID: existing.id,
                                         createdEntry: false, date: date)
        }
        guard let entry = VocabularyEntry(term: target, variants: [source], dateAdded: date, origin: .learned),
              entry.hasVariants, vocabulary.add(entry) else { return nil }
        return VocabularyLearnedPair(source: source, target: entry.term, entryID: entry.id,
                                     createdEntry: true, date: date)
    }

    private static func readingOrder(_ lhs: VocabularyLearningObservation,
                                     _ rhs: VocabularyLearningObservation) -> Bool {
        (lhs.dictationKey, lhs.source, lhs.target) < (rhs.dictationKey, rhs.source, rhs.target)
    }

    // MARK: - Disk

    /// Write the ledger, then publish. A failed write keeps the counts in memory for
    /// this process; nothing in the vocabulary depends on it.
    private func commit() {
        if let fileURL, let data = try? VocabularyStore.encoder.encode(ledger) {
            try? data.write(to: fileURL, options: .atomic)
        }
        if learned != ledger.learned { learned = ledger.learned }
    }

    nonisolated static func read(from url: URL?) -> VocabularyLearningLedger {
        load(from: url).ledger
    }

    nonisolated static func load(from url: URL?) -> (ledger: VocabularyLearningLedger, unreadable: Bool) {
        guard let url else { return (VocabularyLearningLedger(), false) }
        guard let data = try? Data(contentsOf: url) else {
            return (VocabularyLearningLedger(), FileManager.default.fileExists(atPath: url.path))
        }
        return ((try? VocabularyStore.decoder.decode(VocabularyLearningLedger.self, from: data))
            ?? VocabularyLearningLedger(), false)
    }
}

extension VocabularyEntry {

    /// The same entry without one variant, compared ignoring case. Used by a cancel.
    func removingVariant(_ variant: String) -> VocabularyEntry {
        let needle = variant.lowercased()
        return VocabularyEntry(
            term: term, variants: variants.filter { $0.lowercased() != needle }, isEnabled: isEnabled,
            id: id, dateAdded: dateAdded, contextWords: contextWords, origin: origin
        ) ?? self
    }
}
