import FerroMemoriesKit
import Foundation
import XCTest

/// Sleep runs by itself, so it must never lose something a person would miss.
final class SleepTests: XCTestCase {
    private var folder: URL!
    private var store: BrainStore!
    private let today = Date()

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("fm_sleep_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = BrainStore(persistenceURL: folder.appendingPathComponent("brain.db"))
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private func daysAgo(_ days: Double) -> Date { today.addingTimeInterval(-days * 86_400) }

    @discardableResult
    private func save(
        _ id: String, _ title: String = "Old build", repo: String = "acme/shop", vault: String = "helms-ai", ring: TrustRing = .ring1Personal,
        unused days: Double = 0, freshness: FreshnessState = .orphaned, pinned: Bool = false
    ) throws -> MemoryAtom {
        try store.remember(MemoryAtom(
            id: id, kind: .decision, title: title, summary: "Use make.", vaultId: vault, ring: ring, repoSlug: repo, validAsOfCommit: "aaa",
            pinned: pinned, freshness: freshness, createdAt: daysAgo(days), lastRecalledAt: daysAgo(days)
        ))
    }

    func testManySleepsInOneDayRemoveNothing() throws {
        try save("a", unused: 20)
        for run in 0..<48 { store.runRemSleep(now: today.addingTimeInterval(Double(run) * 1_800)) }
        XCTAssertNotNil(store.atom(id: "a"), "a branch switch makes a file look deleted for a while")
    }

    func testOnlyLongUnusedMemoriesOfDeletedFilesAreRemoved() throws {
        try save("old", "A", unused: 200)
        try save("used", "B", unused: 100)
        try save("fine", "C", unused: 200, freshness: .fresh)
        try save("pinned", "D", unused: 200, pinned: true)
        XCTAssertEqual(store.runRemSleep(now: today).atomsPruned, 1)
        XCTAssertNil(store.atom(id: "old"))
        for id in ["used", "fine", "pinned"] { XCTAssertNotNil(store.atom(id: id), id) }
    }

    func testARemovedMemoryCanBeBroughtBack() throws {
        try save("old", "Keep me", unused: 200)
        store.runRemSleep(now: today)
        XCTAssertEqual(store.sleepLog.removed.map(\.atom.title), ["Keep me"])
        XCTAssertNotNil(try store.restoreRemoved(id: "old", now: today))
        XCTAssertEqual(store.sleepLog.removed, [])
        store.runRemSleep(now: today)
        XCTAssertEqual(store.atom(id: "old")?.title, "Keep me", "the next sleep leaves it alone")
    }

    func testRemovedMemoriesAreKeptForThirtyDays() throws {
        try save("old", unused: 200)
        store.runRemSleep(now: today)
        store.runRemSleep(now: today.addingTimeInterval(29 * 86_400))
        XCTAssertEqual(store.sleepLog.removed.count, 1)
        store.runRemSleep(now: today.addingTimeInterval(31 * 86_400))
        XCTAssertEqual(store.sleepLog.removed, [])
    }

    func testTheSwitchesAreObeyed() throws {
        try save("old", "A", unused: 200)
        try save("team", "B", ring: .ring2Team, freshness: .fresh)
        let report = store.runRemSleep(options: SleepOptions(removesUnused: false, offersToShare: false), now: today)
        XCTAssertEqual([report.atomsPruned, report.airlockStaged], [0, 0])
        XCTAssertNotNil(store.atom(id: "old"))
        XCTAssertEqual(store.airlockQueue.count, 0)
        XCTAssertEqual(store.runRemSleep(now: today).airlockStaged, 1)
        XCTAssertEqual(store.sleepLog.offered, ["B"])
    }

    func testTheSchedulerObeysTheSwitchesToo() async throws {
        try save("old", "A", unused: 200)
        try save("team", "B", ring: .ring2Team, freshness: .fresh)
        _ = await RemSleepScheduler().runOnce(
            store: store, mode: .manualOnly, selectedLlmId: "deterministic-only", autoPruneEnabled: false, stageAirlockEnabled: false
        )
        XCTAssertNotNil(store.atom(id: "old"))
        XCTAssertEqual(store.airlockQueue.count, 0)
    }

    func testOnlyTrueCopiesAreFolded() throws {
        try save("a", repo: "acme/shop", freshness: .fresh)
        try save("b", repo: "acme/site", freshness: .fresh)
        try save("c", vault: "client-x", freshness: .fresh)
        try save("d", freshness: .fresh, pinned: true)
        XCTAssertEqual(store.runRemSleep(now: today).duplicatesFolded, 1)
        XCTAssertEqual(Set(store.atoms.map(\.id)), ["a", "b", "c"])
        XCTAssertEqual(store.atom(id: "a")?.pinned, true, "a pin on the folded copy is kept")
    }

    func testWeightFadesWithTheCalendarNotWithTheNumberOfSleeps() throws {
        try save("a", freshness: .fresh)
        let start = try XCTUnwrap(store.atom(id: "a")).synapticWeight
        for run in 0..<10 { store.runRemSleep(now: today.addingTimeInterval(Double(run) * 60)) }
        XCTAssertEqual(try XCTUnwrap(store.atom(id: "a")).synapticWeight, start)
        store.runRemSleep(now: today.addingTimeInterval(30 * 86_400))
        XCTAssertEqual(try XCTUnwrap(store.atom(id: "a")).synapticWeight, start * 0.75, accuracy: 0.001)
    }

    func testEveryAutomaticModeWaitsHalfAnHour() {
        let idle = PowerAndIdleState(isOnACPower: true, batteryPercent: 100, idleSeconds: 900, powerSourceName: "AC")
        for mode in [SleepScheduleMode.idleOnAC, .deterministicOnly] {
            XCTAssertFalse(RemSleepScheduler.shouldRunNow(mode: mode, powerState: idle, now: today, lastRunDate: today.addingTimeInterval(-60)), mode.rawValue)
            XCTAssertTrue(RemSleepScheduler.shouldRunNow(mode: mode, powerState: idle, now: today, lastRunDate: today.addingTimeInterval(-3_600)), mode.rawValue)
        }
    }

    func testAnotherProcessSeesTheLastSleep() {
        store.runRemSleep(now: today)
        let other = BrainStore(persistenceURL: folder.appendingPathComponent("brain.db"))
        XCTAssertEqual(other.sleepLog.lastRun?.timeIntervalSince1970 ?? 0, today.timeIntervalSince1970, accuracy: 1)
    }

    /// `watch` runs for weeks beside the app and the agents, so its own copy of the memories is old when it sleeps.
    func testSleepRespectsWhatAnotherProcessChanged() throws {
        try save("pinned", "A", unused: 200)
        try save("used", "B", unused: 200)
        try save("edited", "C", freshness: .fresh)
        try save("forgotten", "D", freshness: .fresh)
        store.runRemSleep(options: SleepOptions(removesUnused: false), now: today)

        let app = BrainStore(persistenceURL: folder.appendingPathComponent("brain.db"))
        app.pin(id: "pinned", pinned: true)
        XCTAssertNotNil(app.getAtom(id: "used"))
        var edited = try XCTUnwrap(app.atom(id: "edited"))
        edited.summary = "Use ninja."
        try app.updateAtom(edited)
        XCTAssertTrue(app.forget(id: "forgotten"))

        store.runRemSleep(now: today.addingTimeInterval(2 * 86_400))

        let saved = BrainStore(persistenceURL: folder.appendingPathComponent("brain.db"))
        XCTAssertEqual(saved.atom(id: "pinned")?.pinned, true)
        XCTAssertNotNil(saved.atom(id: "used"))
        XCTAssertEqual(saved.atom(id: "edited")?.summary, "Use ninja.")
        XCTAssertNil(saved.atom(id: "forgotten"), "a forgotten memory stays forgotten")
    }

    func testSettingsChangedByAnotherProcessAreRead() {
        let file = folder.appendingPathComponent("preferences.json")
        let watch = PreferencesStore(fileURL: file, postsNotifications: false)
        XCTAssertTrue(watch.latest.autoPruneEnabled)
        PreferencesStore(fileURL: file, postsNotifications: false).update { $0.autoPruneEnabled = false }
        XCTAssertFalse(watch.latest.autoPruneEnabled)
    }
}
