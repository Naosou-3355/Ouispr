// OuisprCore/Tests/OuisprCoreTests/HistoryImportTests.swift
// Bringing the Beta's history and collection into the main app: nothing existing
// changes, duplicates are skipped, bad files are refused, a locked history is never
// overwritten.
import XCTest
@testable import OuisprCore

@MainActor
final class HistoryImportTests: XCTestCase {

    private var root: URL!
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("HistoryImportTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        suiteName = "HistoryImportTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func record(_ text: String, at seconds: TimeInterval, id: UUID = UUID()) -> TranscriptionRecord {
        TranscriptionRecord(id: id, text: text, language: "fr", durationSeconds: 3,
                            createdAt: Date(timeIntervalSince1970: seconds),
                            sttProvider: SpeechEngine.whisperKit.rawValue)
    }

    private var historyURL: URL { root.appendingPathComponent(TranscriptionHistoryStore.fileName) }

    private func history() -> TranscriptionHistoryStore {
        TranscriptionHistoryStore(fileURL: historyURL, isEntitled: { true })
    }

    // MARK: - Merge rule

    func testMergeKeepsExistingOrderAndInterleavesByDate() {
        let existing = [record("c", at: 300), record("a", at: 100)]
        let incoming = [record("b", at: 200), record("d", at: 400), record("z", at: 50)]
        let result = HistoryMerge.merge(existing: existing, incoming: incoming)
        XCTAssertEqual(result.added, 3)
        XCTAssertEqual(result.records.map(\.text), ["d", "c", "b", "a", "z"])
    }

    func testMergeNeverReordersExistingEvenWhenTheyAreOutOfDateOrder() {
        let existing = [record("old-first", at: 100), record("new-second", at: 900)]
        let result = HistoryMerge.merge(existing: existing, incoming: [record("x", at: 500)])
        let kept = result.records.filter { $0.text != "x" }.map(\.text)
        XCTAssertEqual(kept, ["old-first", "new-second"])
    }

    func testMergeSkipsDuplicatesByIdAndBySecondAndText() {
        let shared = UUID()
        let existing = [record("bonjour", at: 100.2, id: shared), record("salut", at: 200)]
        let incoming = [
            record("autre texte", at: 999, id: shared),  // same id
            record("salut", at: 200.7),                  // same second, same text
            record("salut", at: 201),                    // another second: kept
            record("   ", at: 300),                      // empty: skipped
            record("nouveau", at: 400),
            record("nouveau", at: 400)                   // duplicate inside the import
        ]
        let result = HistoryMerge.merge(existing: existing, incoming: incoming)
        XCTAssertEqual(result.added, 2)
        XCTAssertEqual(Set(result.records.map(\.text)), ["bonjour", "salut", "nouveau"])
        XCTAssertEqual(result.records.count, 4)
        XCTAssertEqual(result.records.first { $0.id == shared }?.text, "bonjour", "existing record untouched")
    }

    func testImportingTwiceAddsNothingTheSecondTime() {
        let store = history()
        store.append(record("ici", at: 100))
        let beta = [record("beta 1", at: 50), record("beta 2", at: 150)]
        XCTAssertEqual(store.importRecords(beta), 2)
        XCTAssertEqual(store.importRecords(beta), 0)
        XCTAssertEqual(history().records.map(\.text), ["beta 2", "ici", "beta 1"], "persisted")
    }

    // MARK: - Locked file (before first unlock)

    /// A history file that exists but cannot be read is never overwritten: appends stay
    /// in memory, the import refuses, and the next readable load puts both together.
    func testUnreadableExistingHistoryIsNeverOverwritten() throws {
        // A directory at the file's path: exists, but `Data(contentsOf:)` fails, which
        // is what a still-encrypted file looks like to the store.
        try FileManager.default.createDirectory(at: historyURL, withIntermediateDirectories: true)
        let store = history()
        XCTAssertTrue(store.records.isEmpty)
        store.append(record("pendant le verrou", at: 500))
        XCTAssertNil(store.importRecords([record("beta", at: 10)]))
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: historyURL.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue, "nothing was written over the unreadable path")

        // "Unlock": the real file becomes readable.
        try FileManager.default.removeItem(at: historyURL)
        TranscriptionHistoryStore.write([record("ancienne", at: 100)], to: historyURL)
        store.reloadIfUnread()
        XCTAssertEqual(store.records.map(\.text), ["pendant le verrou", "ancienne"])
        XCTAssertEqual(history().records.map(\.text), ["pendant le verrou", "ancienne"])
    }

    // MARK: - Import folder

    private var importFolder: URL { root.appendingPathComponent(PendingImport.folderName) }

    private func samples(_ folder: String, enabled: Bool = true) -> DictationSampleStore {
        let store = DictationSampleStore(rootURL: root.appendingPathComponent(folder), defaults: defaults)
        store.isEnabled = enabled
        return store
    }

    private func collect(_ store: DictationSampleStore, _ text: String) -> UUID? {
        let id = store.recordIfEnabled(
            samples: [Float](repeating: 0.1, count: 1_600),
            transcript: DictationTranscript(engine: text, corrected: text),
            policy: TranscriptionLanguagePolicy(mode: .explicit(.french), keyboardLanguage: .french,
                                                engine: .whisperKit, modelIdentifier: "m"),
            origin: .keyboard
        )
        _ = store.all()  // waits for the background write
        return id
    }

    func testNoImportFolderDoesNothing() {
        XCTAssertNil(PendingImport.runIfPresent(containerURL: root, history: history(), samples: samples("Main")))
    }

    func testImportFolderMergesHistoryAndSamplesThenIsKeptAsDone() throws {
        let store = history()
        store.append(record("principal", at: 100))
        let main = samples("Main")
        let mainSample = try XCTUnwrap(collect(main, "déjà là"))

        // The Beta's files, as devicectl would drop them.
        try FileManager.default.createDirectory(at: importFolder, withIntermediateDirectories: true)
        TranscriptionHistoryStore.write([record("beta", at: 50)], to: importFolder.appendingPathComponent(TranscriptionHistoryStore.fileName))
        let beta = DictationSampleStore(rootURL: importFolder.appendingPathComponent(DictationSampleStore.folderName), defaults: defaults)
        let betaSample = try XCTUnwrap(collect(beta, "de la beta"))
        // A sample folder with the same id as one already here must not replace it.
        let clash = importFolder.appendingPathComponent(DictationSampleStore.folderName).appendingPathComponent(mainSample.uuidString)
        try FileManager.default.createDirectory(at: clash, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: clash.appendingPathComponent(DictationSample.metadataFileName))
        // And junk is ignored.
        try FileManager.default.createDirectory(at: importFolder.appendingPathComponent(DictationSampleStore.folderName).appendingPathComponent("not-a-uuid"), withIntermediateDirectories: true)

        let outcome = PendingImport.runIfPresent(containerURL: root, history: store, samples: main, now: Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(outcome, .success(PendingImport.Outcome(historyAdded: 1, samplesAdded: 1)))
        XCTAssertEqual(store.records.map(\.text), ["principal", "beta"])
        XCTAssertEqual(Set(main.all().map(\.id)), [mainSample, betaSample])
        XCTAssertEqual(main.all().first { $0.id == mainSample }?.raw, "déjà là", "existing sample untouched")
        XCTAssertNotNil(main.audioURL(for: betaSample).flatMap { try? Data(contentsOf: $0) })

        XCTAssertFalse(FileManager.default.fileExists(atPath: importFolder.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Import-done-1000").path),
                      "the imported copy is kept")
        XCTAssertNil(PendingImport.runIfPresent(containerURL: root, history: store, samples: main), "runs once")
    }

    func testUnreadableImportedHistoryIsRefusedAndLeftInPlace() throws {
        let store = history()
        store.append(record("principal", at: 100))
        try FileManager.default.createDirectory(at: importFolder, withIntermediateDirectories: true)
        try Data("pas du json".utf8).write(to: importFolder.appendingPathComponent(TranscriptionHistoryStore.fileName))

        XCTAssertEqual(PendingImport.runIfPresent(containerURL: root, history: store, samples: samples("Main")),
                       .failure(.unreadableHistory))
        XCTAssertEqual(store.records.map(\.text), ["principal"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: importFolder.path), "left for a fixed file")
    }

    func testEmptyImportedHistoryAddsNothing() throws {
        let store = history()
        store.append(record("principal", at: 100))
        try FileManager.default.createDirectory(at: importFolder, withIntermediateDirectories: true)
        TranscriptionHistoryStore.write([], to: importFolder.appendingPathComponent(TranscriptionHistoryStore.fileName))
        XCTAssertEqual(PendingImport.runIfPresent(containerURL: root, history: store, samples: samples("Main")),
                       .success(PendingImport.Outcome(historyAdded: 0, samplesAdded: 0)))
        XCTAssertEqual(store.records.map(\.text), ["principal"])
    }

    func testLockedHistoryLeavesTheImportForLater() throws {
        try FileManager.default.createDirectory(at: historyURL, withIntermediateDirectories: true)
        let store = history()
        try FileManager.default.createDirectory(at: importFolder, withIntermediateDirectories: true)
        TranscriptionHistoryStore.write([record("beta", at: 50)], to: importFolder.appendingPathComponent(TranscriptionHistoryStore.fileName))
        XCTAssertEqual(PendingImport.runIfPresent(containerURL: root, history: store, samples: samples("Main")),
                       .failure(.historyLocked))
        XCTAssertTrue(FileManager.default.fileExists(atPath: importFolder.path))
    }
}
