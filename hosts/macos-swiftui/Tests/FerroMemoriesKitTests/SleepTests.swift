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
        store = openStore()
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private func openStore() -> BrainStore { BrainStore(persistenceURL: folder.appendingPathComponent("brain.db")) }
    private func daysAgo(_ days: Double) -> Date { today.addingTimeInterval(-days * 86_400) }
    private func atom(_ id: String, in other: BrainStore? = nil) -> MemoryAtom? { (other ?? store).atoms.first { $0.id == id } }

    private func save(
        _ id: String, _ title: String = "Old build", repo: String = "acme/shop", vault: String = "helms-ai", ring: TrustRing = .ring1Personal,
        unused days: Double = 0, freshness: FreshnessState = .orphaned, pinned: Bool = false
    ) throws {
        _ = try store.remember(MemoryAtom(
            id: id, kind: .decision, title: title, summary: "Use make.", vaultId: vault, ring: ring, repoSlug: repo, validAsOfCommit: "aaa",
            pinned: pinned, freshness: freshness, createdAt: daysAgo(days), lastRecalledAt: daysAgo(days)
        ))
    }

    private func sleepBySchedule(prune: Bool = true, share: Bool = true) async -> SleepRunRecord {
        await RemSleepScheduler().runOnce(store: store, mode: .manualOnly, selectedLlmId: "deterministic-only", autoPruneEnabled: prune, stageAirlockEnabled: share)
    }

    func testManySleepsInOneDayRemoveNothing() throws {
        try save("a", unused: 20)
        for run in 0..<48 { _ = store.runRemSleep(options: SleepOptions(), now: today.addingTimeInterval(Double(run) * 1_800)) }
        XCTAssertNotNil(atom("a"), "a branch switch makes a file look deleted for a while")
    }

    func testOnlyLongUnusedMemoriesOfDeletedFilesAreRemoved() throws {
        try save("old", "A", unused: 200)
        try save("used", "B", unused: 100)
        try save("fine", "C", unused: 200, freshness: .fresh)
        try save("pinned", "D", unused: 200, pinned: true)
        XCTAssertEqual(store.runRemSleep(options: SleepOptions(), now: today).atomsPruned, 1)
        XCTAssertNil(atom("old"))
        for id in ["used", "fine", "pinned"] { XCTAssertNotNil(atom(id), id) }
    }

    func testARemovedMemoryCanBeBroughtBack() throws {
        try save("old", "Keep me", unused: 200)
        _ = store.runRemSleep(options: SleepOptions(), now: today)
        XCTAssertEqual(store.listQuarantinedAtoms().map(\.atom.title), ["Keep me"])
        XCTAssertNotNil(store.restoreQuarantinedAtom(atomId: "old"))
        _ = store.runRemSleep(options: SleepOptions(), now: today)
        XCTAssertEqual(atom("old")?.title, "Keep me", "the next sleep leaves it alone")
    }

    func testTheSwitchesAreObeyed() async throws {
        try save("old", "A", unused: 200)
        try save("team", "B", ring: .ring2Team, freshness: .fresh)
        let off = SleepOptions(removesUnused: false, offersToShare: false)
        let report = store.runRemSleep(options: off, now: today)
        XCTAssertEqual([report.atomsPruned, report.airlockStaged], [0, 0])
        _ = await sleepBySchedule(prune: false, share: false)
        XCTAssertNotNil(atom("old"))
        XCTAssertEqual(store.airlockQueue.count, 0)
        XCTAssertEqual(store.runRemSleep(options: SleepOptions(), now: today).airlockStaged, 1)
        XCTAssertEqual(store.runRemSleep(options: SleepOptions(), now: today).airlockStaged, 0, "offered once")
    }

    func testOnlyTrueCopiesAreFolded() throws {
        try save("a", repo: "acme/shop", freshness: .fresh)
        try save("b", repo: "acme/site", freshness: .fresh)
        try save("c", vault: "client-x", freshness: .fresh)
        try save("d", freshness: .fresh, pinned: true)
        XCTAssertEqual(store.runRemSleep(options: SleepOptions(), now: today).duplicatesFolded, 1)
        XCTAssertEqual(Set(store.atoms.map(\.id)), ["a", "b", "c"])
        XCTAssertEqual(atom("a")?.pinned, true, "a pin on the folded copy is kept")
        XCTAssertEqual(store.listQuarantinedAtoms().map(\.atom.id), ["d"], "a folded copy can be brought back")
    }

    func testAScheduledSleepKeepsTheSameWordsInTwoVaults() async throws {
        for (id, vault) in [("a", "helms-ai"), ("c", "client-x")] { try save(id, "Build the shop with make", vault: vault, freshness: .fresh) }
        _ = await sleepBySchedule()
        XCTAssertEqual(Set(store.atoms.map(\.id)), ["a", "c"])
    }

    func testWeightFadesWithTheCalendarNotWithTheNumberOfSleeps() throws {
        try save("a", freshness: .fresh)
        let start = try XCTUnwrap(atom("a")).synapticWeight
        for run in 0..<10 { _ = store.runRemSleep(options: SleepOptions(), now: today.addingTimeInterval(Double(run) * 60)) }
        XCTAssertEqual(try XCTUnwrap(atom("a")).synapticWeight, start)
        _ = store.runRemSleep(options: SleepOptions(), now: today.addingTimeInterval(30 * 86_400))
        let expected = start * pow(0.5, 30 / store.activeTuningPolicy().halfLifeDays(for: .decision))
        XCTAssertEqual(try XCTUnwrap(atom("a")).synapticWeight, expected, accuracy: 0.001)
    }

    func testEveryAutomaticModeWaitsHalfAnHour() {
        let idle = PowerAndIdleState(isOnACPower: true, batteryPercent: 100, idleSeconds: 900, powerSourceName: "AC")
        for mode in [SleepScheduleMode.idleOnAC, .deterministicOnly] {
            XCTAssertFalse(RemSleepScheduler.shouldRunNow(mode: mode, powerState: idle, now: today, lastRunDate: today.addingTimeInterval(-60)), mode.rawValue)
            XCTAssertTrue(RemSleepScheduler.shouldRunNow(mode: mode, powerState: idle, now: today, lastRunDate: today.addingTimeInterval(-3_600)), mode.rawValue)
        }
    }

    func testAnotherProcessSeesTheLastSleep() {
        _ = store.runRemSleep(options: SleepOptions(), now: today)
        XCTAssertEqual(openStore().sleepClock.lastRun?.timeIntervalSince1970 ?? 0, today.timeIntervalSince1970, accuracy: 1)
    }

    /// `watch` runs for weeks beside the app and the agents, so its own copy of the memories is old when it sleeps.
    func testSleepRespectsWhatAnotherProcessChanged() throws {
        try changeEverythingElsewhere()
        _ = store.runRemSleep(options: SleepOptions(), now: today.addingTimeInterval(2 * 86_400))
        assertChangesSurvived()
    }

    func testAScheduledSleepRespectsThemToo() async throws {
        try changeEverythingElsewhere()
        _ = await sleepBySchedule()
        assertChangesSurvived()
    }

    private func changeEverythingElsewhere() throws {
        try save("pinned", "Alpha server needs restart", unused: 200)
        try save("used", "Billing export runs nightly", unused: 200)
        try save("edited", "Compile shop with make", freshness: .fresh)
        try save("twin", "Compile shop with make", freshness: .fresh)
        try save("forgotten", "Delete stale cache folder", freshness: .fresh)
        let app = openStore()
        app.pin(id: "pinned", pinned: true)
        XCTAssertNotNil(app.getAtom(id: "used"))
        var edited = try XCTUnwrap(atom("edited", in: app))
        edited.summary = "Nowadays ninja replaces everything because parallel jobs finish sooner."
        _ = try app.updateAtom(edited)
        XCTAssertTrue(app.forget(id: "forgotten"))
    }

    private func assertChangesSurvived(line: UInt = #line) {
        let saved = openStore()
        XCTAssertEqual(atom("pinned", in: saved)?.pinned, true, line: line)
        XCTAssertNotNil(atom("used", in: saved), line: line)
        XCTAssertEqual(atom("edited", in: saved)?.summary.hasPrefix("Nowadays ninja"), true, line: line)
        XCTAssertNotNil(atom("twin", in: saved), line: line)
        XCTAssertNil(atom("forgotten", in: saved), "a forgotten memory stays forgotten", line: line)
    }

    func testSettingsChangedByAnotherProcessAreRead() {
        let file = folder.appendingPathComponent("preferences.json")
        let watch = PreferencesStore(fileURL: file, postsNotifications: false)
        XCTAssertTrue(watch.latest.autoPruneEnabled)
        PreferencesStore(fileURL: file, postsNotifications: false).update { $0.autoPruneEnabled = false }
        XCTAssertFalse(watch.latest.autoPruneEnabled)
    }
}
