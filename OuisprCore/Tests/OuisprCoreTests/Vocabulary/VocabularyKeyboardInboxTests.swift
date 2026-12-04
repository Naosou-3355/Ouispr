// OuisprCore/Tests/OuisprCoreTests/Vocabulary/VocabularyKeyboardInboxTests.swift
// The keyboard's add and undo requests, and the app's drain of them (lot 1.10).
import XCTest
@testable import OuisprCore

@MainActor
final class VocabularyKeyboardInboxTests: XCTestCase {

    private var root: URL!
    private var inbox: VocabularyKeyboardInbox!
    private var storeURL: URL!

    override func setUp() {
        super.setUp()
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("VocabularyKeyboardInboxTests-\(UUID().uuidString)", isDirectory: true)
        inbox = VocabularyKeyboardInbox(root: root.appendingPathComponent("Inbox", isDirectory: true))
        storeURL = root.appendingPathComponent("vocabulary.json")
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    private func makeStore() -> VocabularyStore {
        VocabularyStore(fileURL: storeURL, isEntitled: { true })
    }

    func testAnAddIsPendingUntilDrainedThenStoredWithTheKeyboardOrigin() throws {
        let request = try XCTUnwrap(inbox.add(term: "Pivi"))
        XCTAssertEqual(inbox.pendingAdds().map(\.term), ["Pivi"])

        let store = makeStore()
        let result = store.drainKeyboardInbox(inbox)
        XCTAssertEqual(result.added, 1)
        XCTAssertEqual(store.entries.map(\.term), ["Pivi"])
        XCTAssertEqual(store.entries.first?.id, request.id)
        XCTAssertEqual(store.entries.first?.origin, .keyboard)
        XCTAssertTrue(inbox.pendingAdds().isEmpty)
        XCTAssertEqual(VocabularyStore.loadEntries(from: storeURL).map(\.term), ["Pivi"])
    }

    func testADrainIsIdempotent() throws {
        XCTAssertNotNil(inbox.add(term: "Pivi"))
        let store = makeStore()
        store.drainKeyboardInbox(inbox)
        let second = store.drainKeyboardInbox(inbox)
        XCTAssertEqual(second, VocabularyKeyboardInbox.DrainResult())
        XCTAssertEqual(store.entries.map(\.term), ["Pivi"])
    }

    /// The undo arrives before the app ever saw the add: nothing is stored, and
    /// nothing is left in the inbox after the drain.
    func testAnUndoOfAPendingAddCancelsIt() throws {
        let request = try XCTUnwrap(inbox.add(term: "Pivi"))
        XCTAssertTrue(inbox.undo(request))
        XCTAssertTrue(inbox.pendingAdds().isEmpty)
        XCTAssertTrue(inbox.effectiveEntries(stored: []).isEmpty)

        let store = makeStore()
        store.drainKeyboardInbox(inbox)
        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertTrue(inbox.pendingUndos().isEmpty)
    }

    /// The undo arrives after the app stored the add: the next drain deletes it.
    func testAnUndoOfAStoredAddDeletesTheEntry() throws {
        let request = try XCTUnwrap(inbox.add(term: "Pivi"))
        let store = makeStore()
        store.drainKeyboardInbox(inbox)
        XCTAssertEqual(store.entries.count, 1)

        XCTAssertTrue(inbox.undo(request))
        XCTAssertTrue(inbox.effectiveEntries(stored: store.entries).isEmpty, "the keyboard sees it gone at once")
        let result = store.drainKeyboardInbox(inbox)
        XCTAssertEqual(result.removed, 1)
        XCTAssertTrue(store.entries.isEmpty)
    }

    /// An undo never deletes an entry the user typed in the app.
    func testAnUndoNeverDeletesAManualEntry() throws {
        let store = makeStore()
        let manual = try XCTUnwrap(VocabularyEntry(term: "Pivi", origin: .manual))
        XCTAssertTrue(store.add(manual))
        XCTAssertTrue(inbox.undo(VocabularyKeyboardRequest(id: manual.id, term: "Pivi")))
        store.drainKeyboardInbox(inbox)
        XCTAssertEqual(store.entries.map(\.term), ["Pivi"])
    }

    func testADuplicateAddIsRefusedAndConsumed() throws {
        let store = makeStore()
        XCTAssertTrue(store.add(try XCTUnwrap(VocabularyEntry(term: "Pivi"))))
        XCTAssertNotNil(inbox.add(term: "pivi"))
        let result = store.drainKeyboardInbox(inbox)
        XCTAssertEqual(result.refused, 1)
        XCTAssertEqual(store.entries.count, 1)
        XCTAssertTrue(inbox.pendingAdds().isEmpty)
    }

    func testEffectiveEntriesIncludePendingAddsOnce() throws {
        let stored = try XCTUnwrap(VocabularyEntry(term: "Ouispr"))
        XCTAssertNotNil(inbox.add(term: "Pivi"))
        XCTAssertNotNil(inbox.add(term: "ouispr"))
        let terms = inbox.effectiveEntries(stored: [stored]).map(\.term)
        XCTAssertEqual(Set(terms), ["Ouispr", "Pivi"])
    }

    func testAnInvalidTermIsNotQueued() {
        XCTAssertNil(inbox.add(term: "   "))
        XCTAssertTrue(inbox.pendingAdds().isEmpty)
    }
}
