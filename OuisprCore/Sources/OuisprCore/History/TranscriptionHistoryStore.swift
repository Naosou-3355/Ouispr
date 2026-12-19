// OuisprCore/Sources/OuisprCore/History/TranscriptionHistoryStore.swift
// The saved dictations (#70): one JSON file in the App Group, loaded once.
import Foundation
import SwiftUI

/// Every dictation the user has made, newest first.
///
/// ### Why a JSON file and not SwiftData (#70, brief decision 1)
///
/// The repo has no persistence framework, and everything shared already goes
/// through the App Group container. SwiftData would add a model container, a
/// schema and a migration path for what is a flat list of short records, and it would have to be taught to live in a shared container so
/// the keyboard can read it later (premium search, #216).
///
/// ### Why OuisprCore and not OuisprApp
///
/// So the keyboard extension can read it later without a second implementation.
/// **It does not write it in this issue** — every mutation below runs in OuisprApp,
/// which is also the only process that transcribes. That single-writer property is
/// what lets this file skip `NSFileCoordinator`, unlike `PolishEventStore`, which
/// really does have two writers. A second writer arriving later has to revisit this
/// paragraph, not just add a call.
///
/// The Beta's in-keyboard dictation is NOT a second writer: the extension drops a file
/// in `HistoryOutbox` and the app applies it (`drainOutbox`). The extension never
/// instantiates this store.
///
/// ### Load once, write whole
///
/// `records` is the truth for the lifetime of the process; the file is read once,
/// in `init`, and rewritten in full on every mutation. A few thousand short
/// strings encode in milliseconds — cheap enough that the alternative (an
/// append-only journal plus compaction, which is what `PolishEventStore` needs for
/// its two writers) buys nothing here. The write is atomic, so a process killed mid-write leaves the
/// previous file rather than a truncated one.
///
/// WHY the read is eager and not deferred to the first access: `records` is
/// `@Published`, so it has to be a stored property, and a lazy load would have to
/// be triggered by something other than reading it — which means every reader,
/// SwiftUI bodies included, has to remember to call it first. One of them will not.
///
/// ### Nothing is ever dropped on its own
///
/// There is no cap and no expiry: a record leaves only when its owner deletes it
/// (`delete`, `clear`). An earlier version kept the last 200 and dropped the oldest
/// on every new dictation; that was removed so the history is a complete record.
/// A file that will not decode is moved aside, never overwritten (see `read`).
///
/// ### Privacy
///
/// This is a plaintext record of everything the user has ever dictated. It never
/// leaves the device — no cloud, no sync, no export in this issue — and Settings
/// carries a destructive row that empties it (brief decision 3). Audio is never
/// stored, and there is no path to it from here.
///
/// ### The entitlement gates growth, never removal
///
/// The history is a Pro feature (`HistoryAvailability`), so `append` refuses
/// without the entitlement and **nothing is stored for a non-subscriber** — not
/// stored and hidden, not stored at all.
///
/// `delete`, `delete(atOffsets:)`, `clear` and `updateText` are deliberately NOT
/// gated. A lapsed subscription must not imprison the data: whatever is already on
/// disk stays deletable by its owner for as long as it exists. Expressing that as
/// "the gate is on the one method that grows the file" makes it a property of the
/// type rather than a rule four call sites have to remember.
///
/// WHY the gate is here and not in `DictationHandoff`: `append` is the single point
/// every dictation of either origin passes, which is what
/// `SmartModeStore.resolveArmedMode()` is for #395's entitlement. A gate at the
/// call sites would be two copies today and would miss the third caller written
/// next year.
@MainActor
public final class TranscriptionHistoryStore: ObservableObject {

    /// The app-wide store. A singleton for the same reason `UserDictionary` is one:
    /// the in-memory copy IS the truth, so two instances would silently overwrite
    /// each other's writes.
    public static let shared = TranscriptionHistoryStore()

    /// Newest first. The order the history view renders directly — sorting at read
    /// time would re-sort every record on every SwiftUI body evaluation to answer a
    /// question the writer already knows the answer to.
    @Published public private(set) var records: [TranscriptionRecord]

    nonisolated static let fileName = "transcription_history.json"

    /// Where the records live, or nil when the App Group container is unreachable —
    /// which on device means the entitlement is broken and nothing else works either.
    ///
    /// `nonisolated` so it can be the default argument of `init`, which runs before
    /// the instance exists and therefore outside the actor.
    nonisolated public static var defaultFileURL: URL? {
        AppGroup.containerURL?.appendingPathComponent(fileName)
    }

    private let fileURL: URL?

    /// Whether `records` reflects the file. False while the file exists but cannot be
    /// read — before the first unlock after a boot, App Group files are still
    /// encrypted — and then nothing is written, so an empty in-memory list can never
    /// replace a full history on disk. Every mutation retries the load first.
    private var isLoaded: Bool

    /// Whether the user may store new dictations, read when `append` is called
    /// rather than captured once: an entitlement can lapse while the process lives.
    private let isEntitled: () -> Bool

    /// - Parameters:
    ///   - fileURL: the backing file. Defaults to the App Group container; the tests
    ///     pass a temporary path so they exercise the real read/write path without a
    ///     shared container.
    ///   - isEntitled: the Pro gate. Injected so the tests can drive both directions
    ///     — nobody can be a subscriber on a device until #215 opens the paywall, so
    ///     a gate only reachable through `FeatureGate` would be a gate only one half
    ///     of which anyone could ever exercise.
    init(fileURL: URL? = TranscriptionHistoryStore.defaultFileURL,
         isEntitled: @escaping () -> Bool = { HistoryAvailability.isEntitled }) {
        self.fileURL = fileURL
        self.isEntitled = isEntitled
        let loaded = Self.load(from: fileURL)
        self.records = loaded ?? []
        self.isLoaded = loaded != nil
    }

    /// Load the file if it could not be read at launch. Records added in memory since
    /// are newer than anything on disk, so they stay in front.
    public func reloadIfUnread() {
        guard !isLoaded, let loaded = Self.load(from: fileURL) else { return }
        let onDisk = Set(loaded.map(\.id))
        records = records.filter { !onDisk.contains($0.id) } + loaded
        isLoaded = true
        if records.count != loaded.count { persist() }
    }

    /// Add records from another install (the Beta's history), never changing or
    /// removing one already here. Duplicates — same id, or same second and same
    /// text — are skipped, so importing the same file twice adds nothing.
    ///
    /// Ungated, unlike `append`: this is the user's own data coming back, not a new
    /// dictation. Returns how many were added, or nil when the history on disk could
    /// not be read yet (nothing is written then; try again later).
    @discardableResult
    public func importRecords(_ incoming: [TranscriptionRecord]) -> Int? {
        reloadIfUnread()
        guard isLoaded else { return nil }
        let merged = HistoryMerge.merge(existing: records, incoming: incoming)
        guard merged.added > 0 else { return 0 }
        records = merged.records
        persist()
        return merged.added
    }

    /// Apply what the keyboard left in the outbox, then remove those files.
    ///
    /// The app is the only process that writes the history; the keyboard only drops
    /// files (`HistoryOutbox`). Appends go through `HistoryMerge`, so a record already
    /// saved (a replay after a kill) is skipped and a late one lands in date order;
    /// they pass the same gate as `append`. Updates run after the appends, so an
    /// update never meets its record missing because of file order.
    ///
    /// The files are removed only after the history file holds their effect
    /// (`flushPendingWrites`). Returns how many dictations were added, or nil when the
    /// history on disk cannot be read yet: nothing is applied or removed then.
    @discardableResult
    public func drainOutbox(_ outbox: HistoryOutbox = HistoryOutbox()) -> Int? {
        let (pending, skipped) = outbox.scan()
        guard !pending.isEmpty else { return 0 }
        reloadIfUnread()
        guard isLoaded else { return nil }

        var incoming: [TranscriptionRecord] = []
        for item in pending {
            switch item.event {
            case .append(let record): incoming.append(record)
            case .updateText: break
            }
        }
        var added = 0
        if isEntitled(), !incoming.isEmpty {
            let merged = HistoryMerge.merge(existing: records, incoming: incoming)
            if merged.added > 0 {
                records = merged.records
                added = merged.added
            }
        }
        var waiting = Set<URL>()
        for item in pending {
            guard case .updateText(let id, let text) = item.event else { continue }
            if !applyUpdate(id: id, text: text), skipped > 0, record(id: id) == nil {
                waiting.insert(item.url) // its append may be a file still locked: keep it
            }
        }
        persist()
        Self.flushPendingWrites()
        outbox.remove(pending.filter { !waiting.contains($0.url) })
        return added
    }

    /// Whether the text was changed.
    @discardableResult
    private func applyUpdate(id: UUID, text: String) -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let index = records.firstIndex(where: { $0.id == id }),
              records[index].text != text else { return false }
        records[index] = records[index].withText(text)
        return true
    }

    // MARK: - Reading

    /// The number of saved dictations, for the Settings confirmation.
    public var count: Int { records.count }

    public var isEmpty: Bool { records.isEmpty }

    // MARK: - Writing

    /// Save a dictation, or refuse. Returns the record so the caller can update its
    /// text later, and nil when nothing was stored.
    ///
    /// Refused without the Pro entitlement, which is the whole gate for this
    /// feature — see the type's documentation. Refused for empty text too: a
    /// dictation that produced nothing is a failure the user already saw a sentence
    /// about (#313), and a blank card would be the second, quieter report of it.
    @discardableResult
    public func append(_ record: TranscriptionRecord) -> TranscriptionRecord? {
        guard isEntitled() else { return nil }
        guard !record.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        reloadIfUnread()
        records.insert(record, at: 0)
        persist()
        return record
    }

    /// Replace the text of a record already saved, keeping its place and its date.
    ///
    /// **This is what a keyboard dictation needs.** The app writes the raw text down
    /// before the keyboard polishes it (#361: the raw is durable before any
    /// generation starts), and the keyboard reports what it actually typed seconds
    /// later. Appending a second record then would show the user one dictation
    /// twice; leaving the raw would show them text they never sent. A record whose
    /// id is gone — deleted by the user in between — is left
    /// alone, which is why this returns nothing and never re-inserts.
    /// Ungated, unlike `append`: this can only ever touch a record that is already
    /// on disk, so it does not grow the history. Refusing it after a lapse between
    /// the hand-off and the keyboard reporting back would leave the raw text
    /// standing where the polished text belongs, which serves nobody.
    public func updateText(id: UUID, to newText: String) {
        guard !newText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        reloadIfUnread()
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        guard records[index].text != newText else { return }
        records[index] = records[index].withText(newText)
        persist()
    }

    /// Store the summary of a shared voice note (#620), computed when its result was
    /// first opened. Ungated for `updateText`'s reason: it only ever touches a record
    /// already on disk. A record that has gone in between is left alone.
    public func updateSummary(id: UUID, to summary: String, modeIdentifier: String) {
        guard !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        reloadIfUnread()
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        records[index] = records[index].withSummary(summary, modeIdentifier: modeIdentifier)
        persist()
    }

    /// Mark a voice note's result as opened (#620). Ungated for `updateText`'s reason.
    /// Only the first opening is recorded.
    public func markOpened(id: UUID, at date: Date = Date()) {
        reloadIfUnread()
        guard let index = records.firstIndex(where: { $0.id == id }),
              records[index].openedAt == nil else { return }
        records[index] = records[index].withOpened(at: date)
        persist()
    }

    /// Voice notes never opened, oldest first: the order they were shared in.
    ///
    /// The history stores dates to the second, so notes shared in the same second tie.
    /// The tie goes to insertion order: `records` is newest first, and the queue
    /// transcribes in share order, so a later index is an earlier share.
    public var unreadVoiceNotes: [TranscriptionRecord] {
        records.enumerated()
            .filter { $0.element.isUnreadVoiceNote }
            .sorted { $0.element.createdAt == $1.element.createdAt ? $0.offset > $1.offset : $0.element.createdAt < $1.element.createdAt }
            .map(\.element)
    }

    /// The record with this id, if it is still saved.
    public func record(id: UUID) -> TranscriptionRecord? {
        records.first { $0.id == id }
    }

    public func delete(id: UUID) {
        reloadIfUnread()
        let remaining = records.filter { $0.id != id }
        guard remaining.count != records.count else { return }
        records = remaining
        persist()
    }

    /// Delete by row offsets, for `List`'s own swipe-to-delete.
    public func delete(atOffsets offsets: IndexSet) {
        // No reload here: the offsets index the list the user is looking at.
        guard !offsets.isEmpty else { return }
        records.remove(atOffsets: offsets)
        persist()
    }

    /// Empty the history. The destructive Settings row (brief decision 3).
    public func clear() {
        reloadIfUnread()
        guard !records.isEmpty else { return }
        records = []
        persist()
    }

    // MARK: - Disk

    /// Writes the file off the main thread, one write at a time, in order.
    ///
    /// WHY (audit of 3 Dec 2026): the file is rewritten whole and the history has no
    /// cap, so a synchronous write grew with every dictation and landed on the main
    /// thread at the end of each one, under the result's animation. Measured on an
    /// M-series Mac, release build: 3.8 ms for 1,000 records, 15 ms for 5,000, 58 ms
    /// for 20,000, slower on an iPhone. Apple's guidance is to keep the main thread for
    /// the interface ("Improving app responsiveness").
    ///
    /// `records` stays the truth in memory, so nothing reads the file back in this
    /// process except `load`, which waits for the queue first. A serial queue keeps
    /// the writes in order: the last mutation is the last file.
    nonisolated private static let writeQueue = DispatchQueue(label: "com.pivi.ouispr.history.write",
                                                              qos: .utility)

    private func persist() {
        guard isLoaded, let fileURL else { return }
        let snapshot = records
        Self.writeQueue.async { Self.write(snapshot, to: fileURL) }
    }

    /// Wait until every write already asked for has reached the disk. Called when the
    /// app goes to the background, so a suspension right after a dictation cannot
    /// leave the file one record behind.
    nonisolated public static func flushPendingWrites() {
        writeQueue.sync {}
    }

    static func read(from url: URL?) -> [TranscriptionRecord] {
        load(from: url) ?? []
    }

    /// The records on disk; `[]` when there is no file yet; nil when the file exists
    /// but cannot be read now (still encrypted before the first unlock).
    static func load(from url: URL?) -> [TranscriptionRecord]? {
        guard let url else { return [] }
        // A write still queued would otherwise be read back as the older file.
        flushPendingWrites()
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let records = try? decoder.decode([TranscriptionRecord].self, from: data) {
            return records
        }
        // A file that will not decode starts an empty history rather than a crash,
        // but it is moved aside first: the next append rewrites the file whole, and
        // without this a format mismatch would erase every dictation the user has.
        // The copy keeps the bytes for a later fix or a manual recovery.
        moveAside(url)
        return []
    }

    /// Rename an undecodable history file to `<name>.unreadable-<timestamp>.json`
    /// next to it. Failure is ignored: the worst case is the old behaviour.
    nonisolated static func moveAside(_ url: URL, now: Date = Date()) {
        let stamp = Int(now.timeIntervalSince1970)
        let base = url.deletingPathExtension().lastPathComponent
        let target = url.deletingLastPathComponent()
            .appendingPathComponent("\(base).unreadable-\(stamp).json")
        try? FileManager.default.moveItem(at: url, to: target)
    }

    nonisolated static func write(_ records: [TranscriptionRecord], to url: URL?) {
        guard let url, let data = try? encoder.encode(records) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// Shared so the writer and the reader cannot drift on the date strategy, which
    /// is the one disagreement that would silently drop every record.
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
