// OuisprCore/Sources/OuisprCore/History/PendingImport.swift
// An import folder dropped in the App Group container from a Mac, merged at launch.
import Foundation

/// Brings another install's history and dictation collection into this one.
///
/// The Mac copies the Beta's files into `<App Group>/Import/` with `devicectl`
/// (see `scripts/import-beta-history.sh`):
///
///     Import/transcription_history.json   the Beta's history
///     Import/DictationSamples/<uuid>/...  the Beta's collected dictations
///
/// At the next launch, once the container is readable, the app merges both
/// (`HistoryMerge`, `DictationSampleStore.importSamples`) and renames the folder
/// `Import-done-<timestamp>`, so it runs once and the copy is kept, never deleted.
///
/// WHY a folder and not a button: the user does nothing on the phone, and the same
/// files are the backup the Mac keeps anyway. Nothing here ever deletes or edits an
/// existing record or sample.
public enum PendingImport {

    public static let folderName = "Import"

    public struct Outcome: Equatable {
        public let historyAdded: Int
        public let samplesAdded: Int
    }

    public enum Failure: Error, Equatable {
        /// `Import/transcription_history.json` exists and does not decode. The folder
        /// is left in place for a fixed file.
        case unreadableHistory
        /// This install's own history cannot be read yet (before the first unlock).
        case historyLocked
    }

    /// Run the import if a folder is waiting. Nil when there is none.
    @MainActor
    public static func runIfPresent(containerURL: URL?,
                                    history: TranscriptionHistoryStore,
                                    samples: DictationSampleStore,
                                    now: Date = Date()) -> Result<Outcome, Failure>? {
        let fileManager = FileManager.default
        guard let root = containerURL?.appendingPathComponent(folderName, isDirectory: true),
              fileManager.fileExists(atPath: root.path) else { return nil }

        var historyAdded = 0
        let historyFile = root.appendingPathComponent(TranscriptionHistoryStore.fileName)
        if fileManager.fileExists(atPath: historyFile.path) {
            guard let data = try? Data(contentsOf: historyFile),
                  let incoming = try? TranscriptionHistoryStore.decoder.decode([TranscriptionRecord].self, from: data)
            else { return .failure(.unreadableHistory) }
            guard let added = history.importRecords(incoming) else { return .failure(.historyLocked) }
            historyAdded = added
        }

        let samplesFolder = root.appendingPathComponent(DictationSampleStore.folderName, isDirectory: true)
        let samplesAdded = samples.importSamples(from: samplesFolder)

        let done = root.deletingLastPathComponent()
            .appendingPathComponent("\(folderName)-done-\(Int(now.timeIntervalSince1970))", isDirectory: true)
        try? fileManager.moveItem(at: root, to: done)
        return .success(Outcome(historyAdded: historyAdded, samplesAdded: samplesAdded))
    }
}
