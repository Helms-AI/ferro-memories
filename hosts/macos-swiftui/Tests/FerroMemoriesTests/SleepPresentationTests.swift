@testable import FerroMemories
import FerroMemoriesKit
import XCTest

final class SleepPresentationTests: XCTestCase {
    private var folder: URL!
    private var store: BrainStore!
    private let today = Date()

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("fm_sleepscreen_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = BrainStore(persistenceURL: folder.appendingPathComponent("brain.db"))
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private func save(_ title: String, unusedDays: Double = 0, ring: TrustRing = .ring1Personal, freshness: FreshnessState = .fresh) throws {
        let used = today.addingTimeInterval(-unusedDays * 86_400)
        _ = try store.remember(MemoryAtom(id: title, kind: .decision, title: title, summary: "Use make.", ring: ring, repoSlug: "acme/shop", validAsOfCommit: "aaa", freshness: freshness, createdAt: used, lastRecalledAt: used))
    }

    private func read(_ harness: String, lines: Int, learned: Int, hoursAgo: Double = 1) -> IngestEvent {
        IngestEvent(harnessId: harness, sourcePath: "/x", repoSlug: "acme/shop", linesRead: lines, bytesRead: 0, episodesCount: 0, fixesPromoted: learned, noiseStripped: 0, duplicatesFolded: 0, byteOffset: 0, latencyMs: 1, timestamp: today.addingTimeInterval(-hoursAgo * 3_600))
    }

    private func shown(_ events: [IngestEvent] = [], selected: String? = nil) -> SleepPresentation {
        SleepPresentation(log: store.sleepLog, events: events, selectedID: selected, now: today)
    }

    func testItSaysFirstWhetherAnythingWasLost() throws {
        XCTAssertEqual(shown().headline, "No sleep yet")
        try save("Fine")
        store.runRemSleep(now: today)
        XCTAssertEqual(shown().headline, "Nothing was removed")
        try save("Old", unusedDays: 200, freshness: .orphaned)
        store.runRemSleep(now: today)
        XCTAssertEqual(shown().headline, "Sleep removed 1 memory. You can bring it back.")
        try save("Older", unusedDays: 300, freshness: .orphaned)
        store.runRemSleep(now: today)
        XCTAssertEqual(shown().headline, "Sleep removed 2 memories. You can bring them back.")
    }

    func testItSaysWhatTheLastSleepDid() throws {
        try save("Team rule", ring: .ring2Team)
        store.runRemSleep(now: today)
        XCTAssertEqual(shown().lastSleep, "It offered 1 memory for sharing.")
        store.runRemSleep(now: today)
        XCTAssertEqual(shown().lastSleep, "It changed nothing.")
    }

    func testTheLastSleepCountsOnlyItsOwnRemovals() throws {
        try save("Old", unusedDays: 200, freshness: .orphaned)
        store.runRemSleep(now: today)
        XCTAssertEqual(shown().lastSleep, "It removed 1 memory.")
        store.runRemSleep(now: today.addingTimeInterval(3_600))
        XCTAssertEqual(shown().lastSleep, "It changed nothing.")
    }

    func testRemovedMemoriesSayHowLongTheyCanComeBack() throws {
        try save("Old", unusedDays: 300, freshness: .orphaned)
        store.runRemSleep(now: today.addingTimeInterval(-28 * 86_400))
        let removed = try XCTUnwrap(shown().removed.first)
        XCTAssertEqual(removed.daysLeft, 2)
        XCTAssertEqual(removed.timeLeft, "2 days left")
        XCTAssertNil(shown().selected, "nothing is open until the person chooses")
        XCTAssertEqual(shown(selected: "Old").selected?.title, "Old")
    }

    func testReadingsThatTaughtNothingAreCountedNotListed() {
        let view = shown([read("claude-code", lines: 40, learned: 0), read("codex", lines: 120, learned: 2), read("claude-code", lines: 1, learned: 0)])
        XCTAssertEqual(view.learned.map(\.text), ["2 memories from Codex"])
        XCTAssertEqual(view.learned.map(\.detail), ["acme/shop, 120 lines read"])
        XCTAssertEqual(view.quiet, "2 more readings taught nothing new.")
    }

    func testEveryScheduleHasAPlainName() {
        for mode in SleepScheduleMode.allCases {
            XCTAssertFalse(mode.title.contains("REM") || mode.title.contains("Deterministic"), mode.title)
        }
        XCTAssertEqual(Set(SleepScheduleMode.allCases.map(\.title)).count, SleepScheduleMode.allCases.count)
    }
}
