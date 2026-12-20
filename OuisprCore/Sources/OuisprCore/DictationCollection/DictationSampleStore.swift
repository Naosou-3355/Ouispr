// OuisprCore/Sources/OuisprCore/DictationCollection/DictationSampleStore.swift
// The opt-in collection mode: keeps each dictation's audio and texts on the device, for export to a Mac.
import Foundation

/// Stores the dictations collected while the user has turned collection on.
///
/// **Off by default, and a no-op when off.** Every write entry point checks
/// `isEnabled` first, so a user who never opens the screen pays one UserDefaults
/// read per dictation and nothing else.
///
/// **Never on the dictation's critical path.** The pipeline calls `record` the moment
/// the transcript exists; the call returns an id at once and the WAV is written on a
/// private serial queue. Writes for one sample (record, then polished, then a
/// correction) run in the order they were asked for because the queue is serial.
///
/// Layout, inside the App Group container:
///
///     DictationSamples/
///       <uuid>/audio.wav     16 kHz mono 16-bit PCM
///       <uuid>/sample.json   a `DictationSample`
///       manifest.json        written at export: every sample, oldest first
///
/// WHY one folder per sample rather than one JSON array like the history: the audio
/// has to live in files anyway, and a folder per sample means a crash mid-write can
/// cost at most that sample, never the collection.
///
/// **Kept out of backups, locked with the screen.** The collection is the user's
/// voice: it leaves the phone only through an export the user starts. The folder is
/// excluded from iCloud and computer backups, and on iOS its files use
/// `completeUnlessOpen` protection, so they cannot be read while the phone is locked.
/// WHY `completeUnlessOpen` and not `complete`: a dictation that ends just as the
/// phone locks must still be able to create its files. Nothing is ever deleted for
/// this: hardening only changes attributes.
public final class DictationSampleStore: @unchecked Sendable {

    public static let shared = DictationSampleStore()

    /// The App Group key behind the Settings toggle.
    public static let enabledKey = "ouispr.dictationCollectionEnabled"
    public static let folderName = "DictationSamples"
    public static let manifestFileName = "manifest.json"
    /// Every export archive's name starts with this, so stale ones can be found.
    public static let exportFilePrefix = "Ouispr-dictees-"

    private let rootURL: URL?
    private let exportDirectory: URL
    /// Queue only: whether the root has been hardened in this process.
    private var rootHardened = false
    private let defaults: UserDefaults
    // Serial: keeps the writes for one sample in the order they were asked for.
    private let queue = DispatchQueue(label: "ouispr.dictationSamples", qos: .utility)
    private let fileManager = FileManager.default

    /// - Parameters:
    ///   - rootURL: the collection folder. Defaults to the App Group container; the
    ///     tests pass a temporary folder.
    ///   - defaults: where the toggle lives.
    ///   - exportDirectory: where export archives are written. Defaults to the
    ///     temporary folder; the tests pass their own.
    init(rootURL: URL? = AppGroup.containerURL?.appendingPathComponent(DictationSampleStore.folderName),
         defaults: UserDefaults = AppGroup.defaults,
         exportDirectory: URL = FileManager.default.temporaryDirectory) {
        self.rootURL = rootURL
        self.defaults = defaults
        self.exportDirectory = exportDirectory
    }

    // MARK: - Toggle

    public var isEnabled: Bool {
        get { defaults.bool(forKey: Self.enabledKey) }
        set { defaults.set(newValue, forKey: Self.enabledKey) }
    }

    // MARK: - Writing

    /// Keep one dictation, when collection is on. Returns the sample's id at once (the
    /// files are written in the background), or nil when collection is off, there is
    /// no audio or no text, or the container is unreachable.
    @discardableResult
    public func recordIfEnabled(samples: [Float],
                                sampleRate: Int = 16_000,
                                transcript: DictationTranscript,
                                policy: TranscriptionLanguagePolicy,
                                origin: DictationOrigin,
                                engineOverride: String? = nil) -> UUID? {
        guard isEnabled, rootURL != nil, !samples.isEmpty else { return nil }
        guard !transcript.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let sample = DictationSample(
            durationSeconds: Double(samples.count) / Double(sampleRate),
            sampleRate: sampleRate,
            language: TranscriptionRecord.languageCode(for: policy),
            // The keyboard's own dictations are Apple's (`AP`), whatever model the app has.
            engine: engineOverride ?? policy.engine.rawValue,
            origin: origin.rawValue,
            engineRaw: transcript.engineRaw,
            raw: transcript.text
        )
        queue.async { [self] in
            guard let folder = folderURL(for: sample.id) else { return }
            do {
                try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
                hardenRootIfNeeded()
                let wav = WAVEncoder.encode(samples: samples, sampleRate: sampleRate)
                try wav.write(to: folder.appendingPathComponent(DictationSample.audioFileName),
                              options: Self.writeOptions)
                try write(sample)
            } catch {
                // A sample that failed to write is simply not collected; the dictation
                // itself is unaffected.
                try? fileManager.removeItem(at: folder)
            }
        }
        return sample.id
    }

    /// Record what the cleanup produced for a sample. Ignored for a nil id (collection
    /// was off for that dictation) or a sample that is gone.
    public func setPolished(_ text: String, for id: UUID?) {
        guard let id else { return }
        queue.async { [self] in
            guard var sample = read(id: id) else { return }
            sample.polished = text
            try? write(sample)
        }
    }

    /// Record what the text should have been. An empty or whitespace-only text clears it.
    public func setCorrection(_ text: String?, for id: UUID) {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        queue.async { [self] in
            guard var sample = read(id: id) else { return }
            sample.correction = (trimmed?.isEmpty ?? true) ? nil : trimmed
            try? write(sample)
        }
    }

    public func delete(id: UUID) {
        queue.async { [self] in
            guard let folder = folderURL(for: id) else { return }
            try? fileManager.removeItem(at: folder)
        }
    }

    public func deleteAll() {
        queue.async { [self] in
            guard let rootURL else { return }
            try? fileManager.removeItem(at: rootURL)
            // The next collection starts a new folder, which must be hardened again.
            rootHardened = false
        }
    }

    // MARK: - Import

    /// Copy in the samples of another install's collection (`source` holds
    /// `<uuid>/sample.json` and `<uuid>/audio.wav`). A sample whose id is already here,
    /// or whose metadata does not decode, is skipped; nothing here is replaced or
    /// removed, and `source` is left as it was. Returns how many were added.
    public func importSamples(from source: URL) -> Int {
        queue.sync {
            guard let rootURL,
                  let folders = try? fileManager.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
            else { return 0 }
            try? fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
            hardenRootIfNeeded()
            var added = 0
            for folder in folders {
                guard let id = UUID(uuidString: folder.lastPathComponent),
                      let destination = folderURL(for: id),
                      !fileManager.fileExists(atPath: destination.path),
                      let data = try? Data(contentsOf: folder.appendingPathComponent(DictationSample.metadataFileName)),
                      let sample = try? Self.decoder.decode(DictationSample.self, from: data),
                      sample.id == id
                else { continue }
                do {
                    try fileManager.copyItem(at: folder, to: destination)
                    added += 1
                } catch {
                    // The destination did not exist before this copy, so whatever a
                    // failed copy left there is only its own partial output.
                    try? fileManager.removeItem(at: destination)
                }
            }
            // Copied files keep the source's attributes: bring them in line.
            if added > 0 { applyProtection(under: rootURL) }
            return added
        }
    }

    // MARK: - Reading

    /// Every sample on disk, newest first. Waits for pending writes.
    public func all() -> [DictationSample] {
        queue.sync { readAll() }.sorted { $0.createdAt > $1.createdAt }
    }

    /// The audio file of a sample, for playback.
    public func audioURL(for id: UUID) -> URL? {
        folderURL(for: id)?.appendingPathComponent(DictationSample.audioFileName)
    }

    // MARK: - Export

    /// Write `manifest.json` (every sample, oldest first) and zip the whole collection
    /// into a temporary file the share sheet can send to a Mac.
    ///
    /// WHY a zip: AirDrop and Files handle one file reliably, a folder of hundreds less
    /// so. `NSFileCoordinator`'s `.forUploading` is the system's own folder zipper.
    public func makeExportArchive(now: Date = Date()) throws -> URL {
        try queue.sync {
            guard let rootURL else { throw CocoaError(.fileNoSuchFile) }
            let samples = readAll().sorted { $0.createdAt < $1.createdAt }
            guard !samples.isEmpty else { throw CocoaError(.fileNoSuchFile) }
            try Self.encoder.encode(samples)
                .write(to: rootURL.appendingPathComponent(Self.manifestFileName), options: Self.writeOptions)

            let stamp = Self.fileStamp.string(from: now)
            // An earlier archive is a full copy of the voice data: never leave two.
            removeExportArchivesOnQueue()
            let destination = exportDirectory
                .appendingPathComponent("\(Self.exportFilePrefix)\(stamp).zip")

            var coordinationError: NSError?
            var copyError: Error?
            let coordinator = NSFileCoordinator()
            coordinator.coordinate(readingItemAt: rootURL, options: .forUploading, error: &coordinationError) { zipURL in
                do { try fileManager.copyItem(at: zipURL, to: destination) } catch { copyError = error }
            }
            if let error = coordinationError ?? copyError { throw error }
            return destination
        }
    }

    /// Delete every export archive left in the export folder. Call it once the share
    /// sheet is closed: the archive's only purpose was to be sent, and the collection
    /// itself is untouched.
    public func removeExportArchives() {
        queue.async { [self] in removeExportArchivesOnQueue() }
    }

    // MARK: - Files (queue only)

    private func removeExportArchivesOnQueue() {
        guard let files = try? fileManager.contentsOfDirectory(at: exportDirectory, includingPropertiesForKeys: nil)
        else { return }
        for file in files where file.lastPathComponent.hasPrefix(Self.exportFilePrefix)
            && file.pathExtension == "zip" {
            try? fileManager.removeItem(at: file)
        }
    }

    /// Once per process, on the first write: exclude the collection from backups and
    /// protect what is already there. Failures are ignored: hardening must never cost
    /// a sample.
    private func hardenRootIfNeeded() {
        guard !rootHardened, var rootURL, fileManager.fileExists(atPath: rootURL.path) else { return }
        rootHardened = true
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? rootURL.setResourceValues(values)
        applyProtection(under: rootURL)
    }

    /// iOS only (the attribute means nothing to the tests on the Mac): the folder's own
    /// class is inherited by new files, existing files are upgraded one by one.
    private func applyProtection(under folder: URL) {
        #if os(iOS)
        let attributes: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.completeUnlessOpen]
        try? fileManager.setAttributes(attributes, ofItemAtPath: folder.path)
        guard let enumerator = fileManager.enumerator(at: folder, includingPropertiesForKeys: nil) else { return }
        for case let url as URL in enumerator {
            try? fileManager.setAttributes(attributes, ofItemAtPath: url.path)
        }
        #endif
    }

    /// Atomic everywhere; on iOS, also unreadable while the phone is locked.
    private static var writeOptions: Data.WritingOptions {
        #if os(iOS)
        return [.atomic, .completeFileProtectionUnlessOpen]
        #else
        return .atomic
        #endif
    }

    private func folderURL(for id: UUID) -> URL? {
        rootURL?.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private func read(id: UUID) -> DictationSample? {
        guard let url = folderURL(for: id)?.appendingPathComponent(DictationSample.metadataFileName),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? Self.decoder.decode(DictationSample.self, from: data)
    }

    private func write(_ sample: DictationSample) throws {
        guard let url = folderURL(for: sample.id)?.appendingPathComponent(DictationSample.metadataFileName) else { return }
        try Self.encoder.encode(sample).write(to: url, options: Self.writeOptions)
    }

    private func readAll() -> [DictationSample] {
        guard let rootURL,
              let folders = try? fileManager.contentsOfDirectory(at: rootURL, includingPropertiesForKeys: nil)
        else { return [] }
        return folders.compactMap { UUID(uuidString: $0.lastPathComponent) }.compactMap(read(id:))
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        // Milliseconds kept: plain `.iso8601` drops them, and two dictations in the
        // same second would then sort in no particular order.
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(DictationSampleStore.isoFormatter.string(from: date))
        }
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            if let date = DictationSampleStore.isoFormatter.date(from: text) ?? ISO8601DateFormatter().date(from: text) {
                return date
            }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date: \(text)"))
        }
        return decoder
    }()

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let fileStamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        return formatter
    }()
}
