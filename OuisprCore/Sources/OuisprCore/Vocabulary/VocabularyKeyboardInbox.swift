// OuisprCore/Sources/OuisprCore/Vocabulary/VocabularyKeyboardInbox.swift
// The keyboard's way to add a term without becoming a second writer (lot 1.10).
import Foundation

/// One request the keyboard dropped for OuisprApp: add a term, or take one back.
public struct VocabularyKeyboardRequest: Codable, Equatable, Sendable {
    /// The id the entry gets in the vocabulary, chosen by the keyboard so an undo can
    /// name the entry before and after OuisprApp stored it.
    public let id: UUID
    public let term: String
    public let date: Date

    public init(id: UUID = UUID(), term: String, date: Date = Date()) {
        self.id = id
        self.term = term
        self.date = date
    }

    /// The entry an add stands for, as the store will hold it.
    public var entry: VocabularyEntry? {
        VocabularyEntry(term: term, id: id, dateAdded: date, origin: .keyboard)
    }
}

/// Requests from the keyboard's « Ajouter au vocabulaire » pill, as one file each.
///
/// ### Why an inbox and not a write to `vocabulary.json`
///
/// `VocabularyStore` has a single writer, OuisprApp, and that is what lets it skip
/// `NSFileCoordinator` (see its "Single writer" paragraph). A second writer would have
/// to coordinate every write, or lose one sooner or later. So the keyboard writes its
/// own files, one atomic JSON per request, and the app — still the only writer of the
/// vocabulary — applies them. The shape is `VoiceNoteKeyboardDeliveryStore`'s: same
/// container, one file per item, existence is the fact, every read goes to disk.
///
/// ### Pending requests already count
///
/// The keyboard dictates through OuisprApp while the app sits in the background, and
/// the app drains this inbox only when it comes forward. A term added from the pill
/// must work on the next dictation regardless, so `effectiveEntries(stored:)` is what
/// both processes read: the stored file, with pending adds included and pending undos
/// removed.
///
/// ### Undo, and why it always leaves a file
///
/// An undo removes the pending add **and** writes an undo request for the same id. The
/// removal alone would race the app: a drain that read the add a moment before the
/// keyboard deleted it stores the term, and nothing would ever take it back. The undo
/// file closes that window — the next drain deletes the entry if it was stored, and
/// does nothing if it was not. A drain that sees both an add and its undo applies
/// neither.
public struct VocabularyKeyboardInbox: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    /// The App Group layout, or nil when the container is unreachable — which is the
    /// keyboard without Full Access, where the pill is not offered.
    public static var appGroup: VocabularyKeyboardInbox? {
        AppGroup.containerURL.map {
            VocabularyKeyboardInbox(root: $0.appendingPathComponent("VocabularyInbox", isDirectory: true))
        }
    }

    var addsDirectory: URL { root.appendingPathComponent("Adds", isDirectory: true) }
    var undosDirectory: URL { root.appendingPathComponent("Undos", isDirectory: true) }

    private func addFile(_ id: UUID) -> URL {
        addsDirectory.appendingPathComponent("\(id.uuidString).json")
    }

    private func undoFile(_ id: UUID) -> URL {
        undosDirectory.appendingPathComponent("\(id.uuidString).json")
    }

    // MARK: - Keyboard

    /// Ask OuisprApp to store `term`. Returns the request, whose id the undo names, or
    /// nil when the term is not a valid entry or the file could not be written.
    @discardableResult
    public func add(term: String, at date: Date = Date()) -> VocabularyKeyboardRequest? {
        let request = VocabularyKeyboardRequest(term: term, date: date)
        guard request.entry != nil, write(request, to: addFile(request.id), in: addsDirectory) else { return nil }
        return request
    }

    /// Take back an add. Idempotent. Returns whether the undo request is on disk.
    @discardableResult
    public func undo(_ request: VocabularyKeyboardRequest, at date: Date = Date()) -> Bool {
        try? FileManager.default.removeItem(at: addFile(request.id))
        let undo = VocabularyKeyboardRequest(id: request.id, term: request.term, date: date)
        return write(undo, to: undoFile(request.id), in: undosDirectory)
    }

    // MARK: - Both processes

    /// Adds not yet applied and not taken back, oldest first.
    public func pendingAdds() -> [VocabularyKeyboardRequest] {
        let undone = Set(pendingUndos().map(\.id))
        return read(addsDirectory).filter { !undone.contains($0.id) }
    }

    /// Undo requests not yet applied, oldest first.
    public func pendingUndos() -> [VocabularyKeyboardRequest] {
        read(undosDirectory)
    }

    /// The vocabulary as it will be once OuisprApp has drained this inbox: `stored`
    /// without the entries an undo names, with each pending add whose term is not
    /// already there. What the keyboard shows and protects, and what the dictation
    /// pass applies, between a tap on the pill and the app's next activation.
    public func effectiveEntries(stored: [VocabularyEntry]) -> [VocabularyEntry] {
        let undos = pendingUndos()
        let adds = pendingAdds()
        guard !undos.isEmpty || !adds.isEmpty else { return stored }
        let undone = Set(undos.map(\.id))
        var entries = stored.filter { !undone.contains($0.id) }
        var terms = Set(entries.map { $0.term.lowercased() })
        for add in adds {
            guard let entry = add.entry, terms.insert(entry.term.lowercased()).inserted else { continue }
            entries.insert(entry, at: 0)
        }
        return entries
    }

    // MARK: - OuisprApp

    /// What one drain did, for the log and the tests.
    public struct DrainResult: Equatable, Sendable {
        public var added = 0
        public var removed = 0
        public var refused = 0
        public var cancelled = 0
    }

    /// Apply every request and delete its file. Idempotent: a second drain finds
    /// nothing.
    ///
    /// - Parameters:
    ///   - add: stores an entry and answers whether it was stored. A refusal — a
    ///     duplicate, a full list, the feature switched off — still consumes the
    ///     request: an inbox that retried forever would re-add a term the user
    ///     deleted in the app.
    ///   - remove: deletes the entry with this id **if** it is a keyboard entry for
    ///     this term, and answers whether it did.
    @discardableResult
    public func drain(add: (VocabularyEntry) -> Bool,
                      remove: (UUID, String) -> Bool) -> DrainResult {
        var result = DrainResult()
        let undos = pendingUndos()
        let undone = Set(undos.map(\.id))
        for request in read(addsDirectory) {
            defer { try? FileManager.default.removeItem(at: addFile(request.id)) }
            if undone.contains(request.id) {
                result.cancelled += 1
                continue
            }
            guard let entry = request.entry, add(entry) else {
                result.refused += 1
                continue
            }
            result.added += 1
        }
        for undo in undos {
            if remove(undo.id, undo.term) { result.removed += 1 }
            try? FileManager.default.removeItem(at: undoFile(undo.id))
        }
        return result
    }

    // MARK: - Disk

    private func write(_ request: VocabularyKeyboardRequest, to url: URL, in directory: URL) -> Bool {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try VocabularyStore.encoder.encode(request)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// Every readable request in a directory, oldest first. Only `.json` names are
    /// read, so the temporary file of an atomic write in progress is never one; a
    /// file that will not decode is skipped rather than trusted.
    private func read(_ directory: URL) -> [VocabularyKeyboardRequest] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return urls
            .filter { $0.pathExtension == "json" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? VocabularyStore.decoder.decode(VocabularyKeyboardRequest.self, from: data)
            }
            .sorted { $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date < $1.date }
    }
}
