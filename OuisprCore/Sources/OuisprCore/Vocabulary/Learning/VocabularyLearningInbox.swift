// OuisprCore/Sources/OuisprCore/Vocabulary/Learning/VocabularyLearningInbox.swift
// The keyboard's retouch observations, waiting for OuisprApp to count them (lot 1.11).
import Foundation

/// Where the keyboard leaves what it saw the user correct in a dictation it had just
/// typed, for OuisprApp — the only writer of the vocabulary and of the learning
/// ledger — to count when it next comes forward.
///
/// ### One file per dictation, overwritten
///
/// The keyboard re-reads the field on every change while a dictation's window is open,
/// so what it sees mid-word (`Oui` on the way to `Ouispr`) is not what it sees once the
/// word is finished. Each dictation therefore has one file, `<dictationKey>.json`, that
/// holds the latest set of observations and is replaced as the set changes; an empty
/// set removes it. What the app counts is the last state, and a stale intermediate one
/// costs at most a count for that dictation, which the threshold of two different
/// dictations absorbs. Same container and one-atomic-file-per-item shape as
/// `VocabularyKeyboardInbox`.
///
/// ### What is in a file
///
/// The dictation key (a hash, never the text) and, per observation, a word or two of
/// the dictation and the user's spelling of it — only pairs that passed
/// `VocabularyLearningFilter`, so nothing else the user typed ever reaches the disk.
///
/// ### Bounded
///
/// At most `maximumFiles` dictations wait: past that, writing a new one drops the
/// oldest. A user who never opens OuisprApp keeps a few kilobytes, not a growing folder.
public struct VocabularyLearningInbox: Sendable {
    public let root: URL

    /// Most dictations waiting at once.
    public static let maximumFiles = 50

    public init(root: URL) {
        self.root = root
    }

    /// The App Group layout, or nil without a container (the keyboard without Full
    /// Access, which then observes nothing).
    public static var appGroup: VocabularyLearningInbox? {
        AppGroup.containerURL.map {
            VocabularyLearningInbox(root: $0.appendingPathComponent("VocabularyLearningInbox", isDirectory: true))
        }
    }

    private struct Batch: Codable {
        let dictationKey: String
        let observations: [VocabularyLearningObservation]
        let date: Date
    }

    private func file(_ dictationKey: String) -> URL? {
        // A key is lowercase hex (`VocabularyLearningLedger.dictationKey`); anything
        // else is refused rather than turned into a path.
        guard !dictationKey.isEmpty, dictationKey.allSatisfy(\.isHexDigit) else { return nil }
        return root.appendingPathComponent("\(dictationKey).json")
    }

    // MARK: - Keyboard

    /// Replace what the keyboard reports for one dictation. An empty list removes the
    /// file. Returns whether the disk now holds `observations`.
    @discardableResult
    public func replace(_ observations: [VocabularyLearningObservation], forDictation dictationKey: String,
                        at date: Date = Date()) -> Bool {
        guard let url = file(dictationKey) else { return false }
        let own = observations.filter { $0.dictationKey == dictationKey }
        guard !own.isEmpty else {
            try? FileManager.default.removeItem(at: url)
            return true
        }
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let data = try VocabularyStore.encoder.encode(Batch(dictationKey: dictationKey, observations: own, date: date))
            try data.write(to: url, options: .atomic)
            dropOldest(keeping: url)
            return true
        } catch {
            return false
        }
    }

    /// Remove the oldest files past `maximumFiles`, never `kept` (the one just written).
    /// Ordered by modification date, which a rewrite refreshes: what goes is what the
    /// keyboard stopped watching longest ago.
    private func dropOldest(keeping kept: URL) {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        let urls = ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: keys)) ?? [])
            .filter { $0.pathExtension == "json" }
        guard urls.count > Self.maximumFiles else { return }
        func date(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast
        }
        let oldestFirst = urls
            .filter { $0.lastPathComponent != kept.lastPathComponent }
            .sorted { date($0) < date($1) }
        for url in oldestFirst.prefix(urls.count - Self.maximumFiles) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - OuisprApp

    /// Every observation waiting, oldest batch first, without removing anything.
    public func pending() -> [VocabularyLearningObservation] {
        batches().flatMap { $0.batch.observations }
    }

    /// Every observation waiting, and their files removed. A second drain finds nothing.
    public func drain() -> [VocabularyLearningObservation] {
        batches().flatMap { item -> [VocabularyLearningObservation] in
            // The keyboard rewrites its batch file whole as the user goes on retouching.
            // Read it once more right before removing it, so a pair it added since the
            // listing is counted rather than deleted unseen (review of lot 1.12).
            let latest = (try? Data(contentsOf: item.url))
                .flatMap { try? VocabularyStore.decoder.decode(Batch.self, from: $0) } ?? item.batch
            try? FileManager.default.removeItem(at: item.url)
            return latest.observations
        }
    }

    /// Only `.json` names are read, so an atomic write in progress is never one; a file
    /// that will not decode is removed, never trusted.
    private func batches() -> [(url: URL, batch: Batch)] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return urls
            .filter { $0.pathExtension == "json" }
            .compactMap { url -> (URL, Batch)? in
                guard let data = try? Data(contentsOf: url),
                      let batch = try? VocabularyStore.decoder.decode(Batch.self, from: data) else {
                    try? FileManager.default.removeItem(at: url)
                    return nil
                }
                return (url, batch)
            }
            .sorted { $0.1.date < $1.1.date }
            .map { (url: $0.0, batch: $0.1) }
    }
}
