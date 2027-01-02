import FerroMemoriesKit
import Foundation
import XCTest

/// What waits to leave this Mac must always match what the person believes is there.
final class SharingQueueTests: XCTestCase {
    private var folder: URL!
    private var database: URL { folder.appendingPathComponent("brain.db") }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("fm_share_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private func memory(_ id: String = "atom_cents", summary: String = "Store cents.") -> MemoryAtom {
        MemoryAtom(id: id, kind: .decision, title: "Prices are whole cents", summary: summary, ring: .ring2Team, repoSlug: "acme/shop", validAsOfCommit: "aaa", citedPaths: ["src/price.ferro"])
    }

    /// A store with one memory whose copy is approved.
    private func approvedStore() throws -> BrainStore {
        let store = BrainStore(persistenceURL: database)
        _ = try store.remember(memory())
        let copy = try store.stageSynapseEnvelope(atomId: "atom_cents", channel: "acme/shop")
        XCTAssertTrue(store.approveAirlock(atomHash: copy.atomHash))
        XCTAssertEqual(store.approvedToShare.map(\.atomId), ["atom_cents"])
        return store
    }

    private func assertNothingWaits(_ store: BrainStore, line: UInt = #line) {
        XCTAssertEqual(store.airlockQueue.map(\.title), [], line: line)
        XCTAssertEqual(BrainStore(persistenceURL: database).airlockQueue.map(\.title), [], "after a restart", line: line)
    }

    func testAForgottenMemoryIsNeverSent() throws {
        let store = try approvedStore()
        XCTAssertTrue(store.forget(id: "atom_cents"))
        assertNothingWaits(store)
    }

    func testAnEditedMemoryNeedsANewReview() throws {
        let store = try approvedStore()
        _ = try store.updateAtom(memory(summary: "Store cents as i64."))
        assertNothingWaits(store)
    }

    func testAMemoryKeptOnThisMacLeavesTheQueue() throws {
        let store = try approvedStore()
        var local = memory()
        local.ring = .ring0Subconscious
        _ = try store.updateAtom(local)
        assertNothingWaits(store)
    }

    func testAReplacedMemoryIsNeverSent() throws {
        let store = try approvedStore()
        _ = try store.supersede(oldId: "atom_cents", with: memory("atom_new", summary: "Store tenths of a cent."))
        assertNothingWaits(store)
    }

    func testPinningOrConfirmingKeepsTheApproval() throws {
        let store = try approvedStore()
        store.pin(id: "atom_cents", pinned: true)
        store.confirmStillCorrect(id: "atom_cents", headCommit: "bbb")
        XCTAssertEqual(store.approvedToShare.map(\.atomId), ["atom_cents"])
    }

    func testSleepQueuesAMemoryOnceAndKeepsItsApproval() throws {
        let store = try approvedStore()
        XCTAssertEqual(store.runRemSleep().airlockStaged, 0)
        XCTAssertEqual(store.airlockQueue.count, 1)
        XCTAssertEqual(BrainStore(persistenceURL: database).approvedToShare.map(\.atomId), ["atom_cents"], "after a restart")
    }

    func testStagingTwiceLeavesOneCopy() throws {
        let store = try approvedStore()
        _ = try store.stageSynapseEnvelope(atomId: "atom_cents", channel: "acme/shop")
        XCTAssertEqual(store.airlockQueue.count, 1)
    }

    func testAnApprovalCanBeTakenBack() throws {
        let store = try approvedStore()
        let hash = try XCTUnwrap(store.airlockQueue.first?.atomHash)
        XCTAssertTrue(store.withdrawApproval(atomHash: hash))
        XCTAssertEqual(store.approvedToShare.count, 0)
        XCTAssertEqual(store.airlockQueue.count, 1, "it waits for review again")
        XCTAssertEqual(BrainStore(persistenceURL: database).approvedToShare.count, 0, "after a restart")
        XCTAssertFalse(store.withdrawApproval(atomHash: "missing"))
    }

    func testWhatWasSentIsRememberedUntilTheMemoryChanges() throws {
        let store = try approvedStore()
        let copy = try XCTUnwrap(store.airlockQueue.first)
        XCTAssertEqual(store.sentCopies, [])
        try store.markSent([copy])
        XCTAssertEqual(store.sentCopies, [copy.envelopeHash])
        let reopened = BrainStore(persistenceURL: database)
        XCTAssertEqual(reopened.sentCopies, [copy.envelopeHash], "after a restart")
        _ = try reopened.updateAtom(memory(summary: "Store cents as i64."))
        let edited = try reopened.stageSynapseEnvelope(atomId: "atom_cents", channel: "acme/shop")
        XCTAssertFalse(reopened.sentCopies.contains(edited.envelopeHash), "the new text was never sent")
    }

    /// Queues written by earlier versions can hold approved copies of memories that are gone.
    func testACopyWithoutItsMemoryIsNotSent() throws {
        let copy: SynapseEnvelope = try {
            let store = try approvedStore()
            return try XCTUnwrap(store.airlockQueue.first)
        }()
        let raw = try SQLiteBrainStore(databaseURL: database)
        _ = try raw.deleteAtom(id: "atom_cents", notify: false)
        let reopened = BrainStore(persistenceURL: database)
        XCTAssertEqual(reopened.airlockQueue.map(\.atomHash), [copy.atomHash])
        XCTAssertEqual(reopened.approvedToShare.count, 0)
    }

    func testHomeFoldersNeverLeaveThisMac() throws {
        for text in ["Run `/Users/ana/shop/build.sh` first", "See (/Users/ana/notes.md)", "path=/home/ana/shop/a.ferro", "\"/Users/ana\"", "file:///Users/ana/x", "Open /Users/ana/shop/a.ferro, then b", "line\n/Users/ana/shop/c"] {
            let sent = RedactorChain.shared.generalizeText(text, repoSlug: "acme/shop")
            XCTAssertFalse(sent.contains("ana"), "\(text) became \(sent)")
        }
        XCTAssertEqual(RedactorChain.shared.generalizeText("Run `/Users/ana/work/shop/build.sh` first", repoSlug: "acme/shop"), "Run `build.sh` first")
        XCTAssertEqual(RedactorChain.shared.generalizeText("Users can open /docs/home", repoSlug: "acme/shop"), "Users can open /docs/home")
    }
}
