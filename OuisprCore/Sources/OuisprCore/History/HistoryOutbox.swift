// OuisprCore/Sources/OuisprCore/History/HistoryOutbox.swift
// How the keyboard extension hands a dictation to the history without ever writing it.
import Foundation

/// A folder of small files in the App Group: the dictations the keyboard made and the
/// app has not yet written into the history.
///
/// ### Why this exists (audit of 4 Dec 2026, finding 1)
///
/// `TranscriptionHistoryStore` loads its file once and rewrites it whole, which is only
/// correct with ONE writer. The Beta's in-keyboard dictation wrote from the extension
/// too, so each process rewrote the file from its own copy: a live app with an old copy
/// erased the keyboard's dictation, and a keyboard process that loaded early erased what
/// the app had added since. Locks cannot fix that (the stale copy is the bug); a single
/// writer does.
///
/// So the keyboard only ever DROPS a file here, and the app is the only process that
/// writes `transcription_history.json` (`TranscriptionHistoryStore.drainOutbox`).
///
/// ### Why one file per event
///
/// Two processes never read-modify-write the same file: the keyboard creates a new
/// uniquely named file (atomic write), the app reads and then removes only the files it
/// has applied. There is nothing to lock and nothing to lose to an interleaving.
///
/// ### Why replaying is safe
///
/// The app removes a file only after the history file holds its effect. If the app is
/// killed in between, the next drain applies the same file again: an `append` whose id
/// is already saved is skipped, and `updateText` to the same text changes nothing.
public struct HistoryOutbox: Sendable {

    /// One thing the keyboard asks the app to do to the history.
    public enum Event: Codable, Equatable, Sendable {
        /// A new dictation, with the id the keyboard will refer to later.
        case append(TranscriptionRecord)
        /// The text the keyboard finally typed, for a record appended earlier.
        case updateText(id: UUID, text: String)
    }

    /// A pending file and what it says.
    public struct Pending: Equatable, Sendable {
        public let url: URL
        public let event: Event
    }

    public static let folderName = "HistoryOutbox"

    private let directory: URL?

    /// The outbox in the App Group container. Nil container (broken entitlement):
    /// every call is a no-op, as for the other App Group stores.
    public init(containerURL: URL? = AppGroup.containerURL) {
        self.directory = containerURL?.appendingPathComponent(Self.folderName, isDirectory: true)
    }

    // MARK: - Keyboard side

    /// Leave an event for the app. Returns whether the file reached the disk.
    @discardableResult
    public func enqueue(_ event: Event, now: Date = Date()) -> Bool {
        guard let directory else { return false }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try TranscriptionHistoryStore.encoder.encode(event)
            // Milliseconds first so a plain sort replays in the order events were made;
            // the UUID keeps two events of the same millisecond apart.
            let stamp = String(format: "%016llu", UInt64(max(0, now.timeIntervalSince1970 * 1000)))
            let url = directory.appendingPathComponent("\(stamp)-\(UUID().uuidString).json")
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    // MARK: - App side

    /// Every readable pending event, oldest first. A file that will not decode is set
    /// aside (`.unreadable`) so it is neither retried forever nor deleted.
    public func pending() -> [Pending] { scan().items }

    /// `pending()` plus how many files could not be read right now (still locked): an
    /// `updateText` whose `append` is among them must wait, not be dropped.
    func scan() -> (items: [Pending], skipped: Int) {
        guard let directory,
              let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path)
        else { return ([], 0) }
        var result: [Pending] = []
        var skipped = 0
        for name in names.sorted() where name.hasSuffix(".json") {
            let url = directory.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: url) else { skipped += 1; continue } // locked
            if let event = try? TranscriptionHistoryStore.decoder.decode(Event.self, from: data) {
                result.append(Pending(url: url, event: event))
            } else {
                try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("unreadable"))
            }
        }
        return (result, skipped)
    }

    /// Remove the files whose events the history now holds.
    public func remove(_ applied: [Pending]) {
        for item in applied { try? FileManager.default.removeItem(at: item.url) }
    }
}
