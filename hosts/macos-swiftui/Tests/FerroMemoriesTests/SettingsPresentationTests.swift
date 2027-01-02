@testable import FerroMemories
import FerroMemoriesKit
import XCTest

final class SettingsPresentationTests: XCTestCase {
    private let noon = Date(timeIntervalSince1970: 1_800_000_000)

    private func event(_ command: String, by who: String = "CLI", _ detail: String = "Completed", ok: Bool = true, code: String = "", minutesAgo: Double = 0) -> AuditEvent {
        AuditEvent(timestamp: noon.addingTimeInterval(-60 * minutesAgo), command: command, harness: who, detail: detail, ok: ok, errorCode: code)
    }

    func testEachEntryIsASentence() {
        let rows = LogPresentation([
            event("memories_search"),
            event("memories_synapse", by: "desktop", "Git: 2 saved in this repository, not sent to the server", ok: false, code: "E_SHARE_INCOMPLETE"),
            event("harness_install", by: "desktop", "Codex is connected."),
            event("memories_remember", by: "MCP", "Rejected", ok: false, code: "E_COMMAND_ERROR"),
        ]).entries
        XCTAssertEqual(rows.map(\.title), ["A command searched", "This app tried to use sharing", "This app connected an agent", "An agent tried to save a memory"])
        XCTAssertEqual(rows.map(\.detail), ["", "Git: 2 saved in this repository, not sent to the server", "Codex is connected.", ""])
        XCTAssertEqual(rows.map(\.failure), [nil, "Not finished", nil, "Didn't work"])
    }

    func testAnUnknownCommandKeepsItsName() {
        XCTAssertEqual(LogPresentation([event("memories_dance", by: "my-agent")]).entries.first?.title, "my-agent used memories_dance")
    }

    func testEqualEntriesInARowBecomeOne() {
        let rows = LogPresentation([event("memories_search"), event("memories_search", minutesAgo: 1), event("memories_sleep", minutesAgo: 2), event("memories_search", minutesAgo: 3)]).entries
        XCTAssertEqual(rows.map(\.count), [2, 1, 1])
        XCTAssertEqual(rows.first?.time, noon)
    }

    func testTheStartScreenIsAlwaysAVisibleTab() {
        XCTAssertEqual(StartScreen.choices(visible: [.overview, .vaults, .settings]), [.overview, .vaults])
        XCTAssertEqual(StartScreen.valid(.search, visible: [.overview, .vaults, .settings]), .overview)
        XCTAssertEqual(StartScreen.valid(.vaults, visible: [.overview, .vaults, .settings]), .vaults)
    }
}
