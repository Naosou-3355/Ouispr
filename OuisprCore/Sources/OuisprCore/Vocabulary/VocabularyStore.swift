// OuisprCore/Sources/OuisprCore/Vocabulary/VocabularyStore.swift
// The user's vocabulary: one JSON file in the App Group (#80 decision 10).
import Foundation
import SwiftUI

/// Every term the user taught Ouispr, newest first.
///
/// ### Why a file and not App Group `UserDefaults` (#80 decision 10)
///
/// #428 is the reason, and it is worth stating in full because the alternative looks
/// cheaper: `ouispr.modelLoadState = "loading"` stuck in shared `UserDefaults` locked
/// the whole app six launches running, and reinstalling did not clear it — the App
/// Group container survives a reinstall, measured on 2026-08-26 across six
/// reinstalls and a TestFlight build. A corrupted vocabulary would survive exactly
/// the same way, and a user with no way out. A file is inspectable, removable in one
/// action, and **Reset vocabulary** is that action.
///
/// The shape is `TranscriptionHistoryStore`'s, deliberately: same container, same
/// load-once/write-whole discipline, same atomic write, same injectable URL for
/// tests. Two files with the same lifecycle should not have two implementations.
///
/// ### Single writer
///
/// Every mutation below runs in OuisprApp, which is the only process with a
/// vocabulary screen. The keyboard extension **reads** — the replacement pass runs
/// wherever the dictation lands — and never writes, which is what lets this file
/// skip `NSFileCoordinator`, exactly as the history does. A second writer arriving
/// later has to revisit this paragraph, not just add a call.
///
/// The keyboard's « Ajouter au vocabulaire » pill (lot 1.10) is not one: it drops a
/// request in `VocabularyKeyboardInbox`, and this store applies it in
/// `drainKeyboardInbox`, so every write to the file still happens here.
///
/// ### The entitlement gates growth, never removal
///
/// `add` refuses without the Pro entitlement, on the model of
/// `TranscriptionHistoryStore.append`. `delete`, `update` and `resetAll` are
/// ungated: a lapsed subscription must not imprison data the user can no longer see.
@MainActor
public final class VocabularyStore: ObservableObject {

    /// The app-wide store. A singleton for the reason `TranscriptionHistoryStore` is
    /// one: the in-memory copy IS the truth, so two instances would silently
    /// overwrite each other's writes.
    public static let shared = VocabularyStore()

    /// Newest first, the order the list renders directly.
    @Published public private(set) var entries: [VocabularyEntry]

    /// Maximum number of entries (#80 decision 10).
    ///
    /// WHY a refusal and not an eviction, which is what the history does: a
    /// transcription that falls off the end of a log is a record the user is not
    /// looking for, but a vocabulary term that vanished would stop correcting text
    /// with nothing on screen to say why. The 201st add is refused and the sheet
    /// says so.
    public static let maxEntries = 200

    /// `nonisolated` so `defaultFileURL`, which is itself nonisolated because it is
    /// the default argument of `init`, can name it.
    nonisolated static let fileName = "vocabulary.json"

    /// Where the entries live, or nil when the App Group container is unreachable —
    /// which on device means the entitlement is broken and nothing else works either.
    ///
    /// `nonisolated` so it can be the default argument of `init`, which runs before
    /// the instance exists and therefore outside the actor.
    nonisolated public static var defaultFileURL: URL? {
        AppGroup.containerURL?.appendingPathComponent(fileName)
    }

    private let fileURL: URL?

    /// The Pro gate, read at each call rather than captured once: an entitlement can
    /// lapse while the process lives.
    private let isEntitled: () -> Bool

    /// - Parameters:
    ///   - fileURL: the backing file. Defaults to the App Group container; the tests
    ///     pass a temporary path so they exercise the real read/write path without a
    ///     shared container.
    ///   - isEntitled: injected so the tests can drive both directions. Nobody can be
    ///     a subscriber on a device until #279 opens the paywall, so a gate reachable
    ///     only through `FeatureGate` would be a gate only one half of which anyone
    ///     could exercise.
    init(fileURL: URL? = VocabularyStore.defaultFileURL,
         isEntitled: @escaping () -> Bool = { VocabularyAvailability.isEntitled }) {
        self.fileURL = fileURL
        self.isEntitled = isEntitled
        let loaded = Self.load(from: fileURL)
        self.entries = loaded.entries
        self.fileState = loaded.state
    }

    /// How the last read of the file went.
    ///
    /// WHY (review of lot 1.11): the app can launch before the first unlock, when the
    /// App Group file exists but cannot be read. Reading that as an empty vocabulary
    /// let the next write (a pill add drained from the keyboard, a learned pair)
    /// replace every stored entry with one. While the file is `.unreadable` the store
    /// re-reads before any write and refuses the write if it still cannot read; a
    /// `.corrupt` file keeps the old behaviour (an empty list the user can reset), but
    /// tells the learner not to take the missing entries as removed by the user.
    public enum FileState: Equatable, Sendable {
        /// Read and decoded, or no file yet.
        case ok
        /// The file exists but could not be read (data protection before first unlock).
        case unreadable
        /// The file was read but did not decode.
        case corrupt
    }

    public private(set) var fileState: FileState

    /// Re-read the file when the last read could not, so a launch before the first
    /// unlock heals on the next call. Returns whether the store now mirrors the file.
    @discardableResult
    public func recoverIfUnreadable() -> Bool {
        if fileState == .unreadable { reload() }
        return fileState != .unreadable
    }

    // MARK: - Reading

    public var count: Int { entries.count }

    public var isEmpty: Bool { entries.isEmpty }

    public var isFull: Bool { entries.count >= Self.maxEntries }

    // MARK: - Writing

    /// Store a term, or refuse.
    ///
    /// Refused without the entitlement, at the cap, and when the term duplicates one
    /// already stored — two entries claiming the same canonical spelling would make
    /// the list unreadable and buy nothing the variants of one entry do not.
    @discardableResult
    public func add(_ entry: VocabularyEntry) -> Bool {
        guard isEntitled(), !isFull else { return false }
        guard !contains(term: entry.term) else { return false }
        var candidate = entries
        candidate.insert(entry, at: 0)
        return commit(candidate)
    }

    /// Whether a canonical spelling is already stored, ignoring case.
    /// `excluding` skips one entry, so the edit sheet does not collide with itself.
    public func contains(term: String, excluding id: UUID? = nil) -> Bool {
        let needle = term.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return entries.contains { $0.id != id && $0.term.lowercased() == needle }
    }

    /// The stored entry whose canonical spelling is `term`, ignoring case, by the
    /// same rule as `contains`. What the sheet opened from History merges into
    /// rather than refusing the duplicate (#723).
    public func entry(matchingTerm term: String) -> VocabularyEntry? {
        let needle = term.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return nil }
        return entries.first { $0.term.lowercased() == needle }
    }

    /// Replace an entry in place, keeping its position and its `dateAdded`.
    /// Ungated: it cannot grow the file.
    @discardableResult
    public func update(_ entry: VocabularyEntry) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return false }
        guard entries[index] != entry else { return true }
        var candidate = entries
        candidate[index] = entry
        return commit(candidate)
    }

    @discardableResult
    public func delete(id: UUID) -> Bool {
        let remaining = entries.filter { $0.id != id }
        guard remaining.count != entries.count else { return false }
        return commit(remaining)
    }

    /// Delete by row offsets, for `List`'s own swipe-to-delete.
    @discardableResult
    public func delete(atOffsets offsets: IndexSet) -> Bool {
        guard !offsets.isEmpty else { return false }
        var candidate = entries
        candidate.remove(atOffsets: offsets)
        return commit(candidate)
    }

    /// **Reset vocabulary** (#80 decision 10), on the model of #287's "Reset learned
    /// words": the one action that empties the list, and the exit from a file that
    /// would otherwise survive a reinstall.
    @discardableResult
    public func resetAll() -> Bool {
        guard !entries.isEmpty else { return true }
        return commit([])
    }

    /// Re-read the file. The app's own screen is the only writer, so this exists for
    /// the same reason `UserDictionary.reload()` does: a settings screen opened after
    /// something else touched the container should not show a stale list.
    public func reload() {
        let loaded = Self.load(from: fileURL)
        entries = loaded.entries
        fileState = loaded.state
    }

    // MARK: - Keyboard requests (lot 1.10)

    /// Apply what the keyboard's pill asked for: its adds through `add` (so the cap,
    /// the duplicate rule and the switch hold), its undos by id. Called when the app
    /// comes forward and when the vocabulary list appears. Idempotent.
    @discardableResult
    public func drainKeyboardInbox(
        _ inbox: VocabularyKeyboardInbox? = VocabularyKeyboardInbox.appGroup
    ) -> VocabularyKeyboardInbox.DrainResult {
        guard let inbox else { return VocabularyKeyboardInbox.DrainResult() }
        // Leave the requests in the inbox until the store can read its own file:
        // applied to an empty list read before the first unlock, an add would
        // overwrite the whole vocabulary.
        guard recoverIfUnreadable() else { return VocabularyKeyboardInbox.DrainResult() }
        let result = inbox.drain(
            add: { add($0) },
            remove: { id, term in
                // Only the keyboard's own entry for that term: an id the user has
                // since edited into another spelling is theirs now.
                guard let stored = entries.first(where: { $0.id == id }),
                      stored.origin == .keyboard,
                      stored.term.lowercased() == term.lowercased() else { return false }
                return delete(id: id)
            }
        )
        if result != VocabularyKeyboardInbox.DrainResult() {
            PersistentLog.log(.diagnosticProbe(
                component: "VocabularyStore",
                instanceID: "keyboardInbox",
                action: "drained",
                details: "added=\(result.added) removed=\(result.removed) "
                    + "refused=\(result.refused) cancelled=\(result.cancelled)"
            ))
        }
        return result
    }

    // MARK: - Disk

    /// Write first, publish second. **Every mutation goes through here**, and that
    /// ordering is the whole point of the method.
    ///
    /// `write` used to be a `try?` whose failure nobody read, with the in-memory list
    /// already mutated by the time it ran: an unreachable App Group container or a
    /// full disk produced a screen showing entries that would be gone at the next
    /// launch, and an `add` that returned `true` while storing nothing. A store whose
    /// memory and disk can disagree is a store that lies, and this one is read by a
    /// second process — so the disagreement would not even be visible to the process
    /// that caused it.
    ///
    /// Applying it to removal as well as to growth is deliberate. A delete that
    /// vanished from the list and stayed on disk would come back at the next launch,
    /// which for **Reset vocabulary** — the only exit from a file that survives a
    /// reinstall — is the failure that matters most.
    ///
    /// Returns whether the write succeeded, and publishes nothing when it did not.
    private func commit(_ candidate: [VocabularyEntry]) -> Bool {
        // `candidate` was built from what is in memory. If that memory is an empty
        // list standing in for a file that could not be read, writing it would erase
        // the file: re-read and refuse, whatever the re-read finds.
        if fileState == .unreadable {
            reload()
            PersistentLog.log(.diagnosticProbe(
                component: "VocabularyStore",
                instanceID: "commit",
                action: "refusedUnreadable",
                details: "readableNow=\(fileState != .unreadable ? "yes" : "no")"
            ))
            return false
        }
        // A file that would not decode is about to be replaced: keep its bytes next to
        // it first, so a format mismatch can never erase the user's terms.
        if fileState == .corrupt, let fileURL {
            TranscriptionHistoryStore.moveAside(fileURL)
            fileState = .ok
        }
        guard Self.write(candidate, to: fileURL) else {
            PersistentLog.log(.diagnosticProbe(
                component: "VocabularyStore",
                instanceID: "commit",
                action: "writeFailed",
                details: "entries=\(candidate.count) hasURL=\(fileURL != nil ? "yes" : "no")"
            ))
            return false
        }
        entries = candidate
        return true
    }

    /// The cross-process read. `nonisolated` and static because its caller is the
    /// replacement pass, which is not on the main actor and which runs inside the
    /// keyboard extension as well as in the app.
    nonisolated public static func loadEntries(
        from url: URL? = VocabularyStore.defaultFileURL
    ) -> [VocabularyEntry] {
        read(from: url)
    }

    nonisolated static func read(from url: URL?) -> [VocabularyEntry] {
        load(from: url).entries
    }

    /// The entries and how the read went. A missing file is `.ok` (nothing stored
    /// yet); a file that exists but cannot be read is `.unreadable`.
    nonisolated static func load(from url: URL?) -> (entries: [VocabularyEntry], state: FileState) {
        guard let url else { return ([], .ok) }
        guard let data = try? Data(contentsOf: url) else {
            let exists = FileManager.default.fileExists(atPath: url.path)
            return ([], exists ? .unreadable : .ok)
        }
        // A file that will not decode is treated as an empty vocabulary rather than
        // as a fatal error, and an entry that violates the limits is dropped rather
        // than trusted: this file is hand-editable by anyone with the container, and
        // an over-long needle would cost a full scan of every transcript.
        guard let decoded = try? decoder.decode([VocabularyEntry].self, from: data) else { return ([], .corrupt) }
        return (decoded.filter { $0.isValid }, .ok)
    }

    /// Returns whether the file now holds `entries`. The caller publishes only then.
    @discardableResult
    nonisolated static func write(_ entries: [VocabularyEntry], to url: URL?) -> Bool {
        guard let url, let data = try? encoder.encode(entries) else { return false }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// Shared so the writer and the reader cannot drift on the date strategy, which
    /// is the one disagreement that would silently drop every entry.
    nonisolated static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.withoutEscapingSlashes]
        return encoder
    }

    nonisolated static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
