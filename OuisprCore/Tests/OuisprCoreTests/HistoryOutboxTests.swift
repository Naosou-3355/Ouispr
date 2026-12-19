// The keyboard hands dictations to the history through the outbox; the app alone writes.
//
// WHY these cases: the audit of 4 Dec 2026 found dictations lost when the app and the
// keyboard both rewrote the history file. Each test is one way a dictation could be
// lost or shown twice.
import XCTest
@testable import OuisprCore

@MainActor
final class HistoryOutboxTests: XCTestCase {

    private var root: URL!
    private var historyURL: URL { root.appendingPathComponent("history.json") }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("outbox-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        TranscriptionHistoryStore.flushPendingWrites()
        try? FileManager.default.removeItem(at: root)
    }

    private func store(entitled: Bool = true) -> TranscriptionHistoryStore {
        TranscriptionHistoryStore(fileURL: historyURL, isEntitled: { entitled })
    }

    private func record(_ text: String, at seconds: TimeInterval) -> TranscriptionRecord {
        TranscriptionRecord(text: text, language: "fr", durationSeconds: 2,
                            createdAt: Date(timeIntervalSince1970: seconds),
                            sttProvider: SpeechEngine.whisperKit.rawValue)
    }

    private var outbox: HistoryOutbox { HistoryOutbox(containerURL: root) }

    private var outboxFiles: [String] {
        let dir = root.appendingPathComponent(HistoryOutbox.folderName)
        return ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasSuffix(".json") }
    }

    /// A dictation made while the app is closed: the keyboard writes no history file,
    /// and the app adds it when it next runs.
    func testDictationMadeWhileAppClosedReachesHistoryOnLaunch() {
        let dictation = record("bonjour", at: 1_000)
        XCTAssertTrue(outbox.enqueue(.append(dictation)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: historyURL.path), "the keyboard never writes the history")

        let launched = store()
        XCTAssertEqual(launched.drainOutbox(outbox), 1)
        XCTAssertEqual(launched.records.map(\.text), ["bonjour"])
        XCTAssertTrue(outboxFiles.isEmpty)

        XCTAssertEqual(TranscriptionHistoryStore(fileURL: historyURL, isEntitled: { true }).records.map(\.text),
                       ["bonjour"], "it is on disk, not only in memory")
    }

    /// The audit's loss: a live app with an old copy used to erase the keyboard's
    /// dictation. Now the app's own write keeps it.
    func testLiveAppWithStaleCopyDoesNotEraseTheKeyboardsDictation() {
        let live = store()
        live.append(record("avant", at: 1_000))
        outbox.enqueue(.append(record("clavier", at: 2_000)))
        live.append(record("app apres", at: 3_000))       // the old bug erased "clavier" here
        live.drainOutbox(outbox)

        XCTAssertEqual(live.records.map(\.text), ["app apres", "clavier", "avant"])
        XCTAssertEqual(Set(TranscriptionHistoryStore(fileURL: historyURL, isEntitled: { true }).records.map(\.text)),
                       ["avant", "clavier", "app apres"])
    }

    /// Keyboard, app, keyboard: all three survive (the iPhone scenario of the audit).
    func testKeyboardAppKeyboardKeepsAllThree() {
        let live = store()
        outbox.enqueue(.append(record("un", at: 1_000)))
        live.drainOutbox(outbox)
        live.append(record("deux", at: 2_000))
        outbox.enqueue(.append(record("trois", at: 3_000)))
        live.drainOutbox(outbox)
        XCTAssertEqual(live.records.map(\.text), ["trois", "deux", "un"])
    }

    /// The files are removed only once the history FILE holds the dictation: read it
    /// straight from disk right after the drain, without the store's own `load`
    /// (which would wait for the write queue and hide a missing flush).
    func testHistoryFileIsOnDiskWhenTheOutboxFileIsGone() throws {
        outbox.enqueue(.append(record("durable", at: 1_000)))
        let live = store()
        live.drainOutbox(outbox)
        XCTAssertTrue(outboxFiles.isEmpty)
        let data = try Data(contentsOf: historyURL)
        let onDisk = try TranscriptionHistoryStore.decoder.decode([TranscriptionRecord].self, from: data)
        XCTAssertEqual(onDisk.map(\.text), ["durable"])
    }

    /// An update whose append file is unreadable right now waits for it.
    func testUpdateWaitsWhenItsAppendFileIsLocked() throws {
        try XCTSkipIf(getuid() == 0, "root ignores file permissions")
        let raw = record("brut", at: 1_000)
        outbox.enqueue(.append(raw), now: Date(timeIntervalSince1970: 10))
        outbox.enqueue(.updateText(id: raw.id, text: "Poli."), now: Date(timeIntervalSince1970: 11))
        let dir = root.appendingPathComponent(HistoryOutbox.folderName)
        let appendFile = try XCTUnwrap(outboxFiles.sorted().first)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: dir.appendingPathComponent(appendFile).path)
        let live = store()
        live.drainOutbox(outbox)
        XCTAssertEqual(outboxFiles.count, 2, "both files stay: the update has no record yet")
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: dir.appendingPathComponent(appendFile).path)
        live.drainOutbox(outbox)
        XCTAssertEqual(live.records.map(\.text), ["Poli."])
        XCTAssertTrue(outboxFiles.isEmpty)
    }

    /// A drain that is applied twice (killed before the files were removed) adds nothing.
    func testReplayAddsNoDuplicate() {
        let dictation = record("une fois", at: 1_000)
        outbox.enqueue(.append(dictation))
        let first = store()
        first.drainOutbox(outbox)
        outbox.enqueue(.append(dictation)) // the same file back, as after a kill
        XCTAssertEqual(first.drainOutbox(outbox), 0)
        XCTAssertEqual(first.records.count, 1)
        XCTAssertEqual(store().records.count, 1)
    }

    /// The polished text replaces the raw one, wherever the two files fall in the order.
    func testUpdateReplacesRawTextEvenInTheSameBatch() {
        let raw = record("brut", at: 1_000)
        outbox.enqueue(.append(raw))
        outbox.enqueue(.updateText(id: raw.id, text: "Poli."))
        let live = store()
        live.drainOutbox(outbox)
        XCTAssertEqual(live.records.map(\.text), ["Poli."])
        XCTAssertEqual(store().records.map(\.text), ["Poli."])
    }

    /// An update whose record the user deleted meanwhile does not bring it back.
    func testUpdateOfDeletedRecordIsDropped() {
        let raw = record("brut", at: 1_000)
        outbox.enqueue(.append(raw))
        let live = store()
        live.drainOutbox(outbox)
        live.delete(id: raw.id)
        outbox.enqueue(.updateText(id: raw.id, text: "Poli."))
        live.drainOutbox(outbox)
        XCTAssertTrue(live.records.isEmpty)
        XCTAssertTrue(outboxFiles.isEmpty)
    }

    /// Events replay in the order they were made, even when files are enqueued fast.
    func testPendingIsOldestFirst() {
        let first = record("a", at: 1), second = record("b", at: 2)
        outbox.enqueue(.append(first), now: Date(timeIntervalSince1970: 10))
        outbox.enqueue(.append(second), now: Date(timeIntervalSince1970: 11))
        XCTAssertEqual(outbox.pending().map(\.event), [.append(first), .append(second)])
    }

    /// Before the first unlock the history cannot be read: nothing is applied, nothing
    /// removed, and the next drain brings it in.
    func testLockedHistoryKeepsTheFiles() throws {
        try XCTSkipIf(getuid() == 0, "root ignores file permissions")
        let seed = store(); seed.append(record("ancien", at: 500)); TranscriptionHistoryStore.flushPendingWrites()
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: historyURL.path)
        let locked = store()
        outbox.enqueue(.append(record("clavier", at: 1_000)))
        XCTAssertNil(locked.drainOutbox(outbox))
        XCTAssertEqual(outboxFiles.count, 1)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: historyURL.path)
        XCTAssertEqual(locked.drainOutbox(outbox), 1)
        XCTAssertEqual(Set(locked.records.map(\.text)), ["ancien", "clavier"])
    }

    /// Switched off: nothing is stored, and the file does not wait forever.
    func testNotEntitledStoresNothingAndClearsTheOutbox() {
        outbox.enqueue(.append(record("secret", at: 1_000)))
        let off = store(entitled: false)
        XCTAssertEqual(off.drainOutbox(outbox), 0)
        XCTAssertTrue(off.records.isEmpty)
        XCTAssertTrue(outboxFiles.isEmpty)
    }

    func testBlankTextIsNotStored() {
        outbox.enqueue(.append(record("   ", at: 1_000)))
        let live = store()
        XCTAssertEqual(live.drainOutbox(outbox), 0)
        XCTAssertTrue(live.records.isEmpty)
    }

    func testUnreadableFileIsSetAsideNotRetriedNorDeleted() throws {
        outbox.enqueue(.append(record("bon", at: 1_000)))
        let dir = root.appendingPathComponent(HistoryOutbox.folderName)
        try Data("pas du json".utf8).write(to: dir.appendingPathComponent("0000000000000000-BAD.json"))
        let live = store()
        XCTAssertEqual(live.drainOutbox(outbox), 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("0000000000000000-BAD.json.unreadable").path))
        XCTAssertEqual(live.records.map(\.text), ["bon"])
    }

    func testNoContainerIsHarmless() {
        let none = HistoryOutbox(containerURL: nil)
        XCTAssertFalse(none.enqueue(.append(record("x", at: 1))))
        XCTAssertTrue(none.pending().isEmpty)
        XCTAssertEqual(store().drainOutbox(none), 0)
    }
}
