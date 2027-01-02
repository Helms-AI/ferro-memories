@testable import FerroMemories
import FerroMemoriesKit
import XCTest

final class AgentsPresentationTests: XCTestCase {
    private let home = URL(fileURLWithPath: "/home/sam")

    private func agent(_ id: String, _ name: String, _ present: [AgentConnection.Part], missing: [AgentConnection.Part] = []) -> AgentsPresentation.Found {
        .init(id: id, name: name, connection: AgentConnection(present: present, missing: missing), files: HarnessInstaller.connectionFiles(for: id, homeDirectory: home))
    }

    private func screen(_ agents: [AgentsPresentation.Found], selected: String? = nil, ready: Bool = true) -> AgentsPresentation {
        AgentsPresentation(found: agents, selectedID: selected, home: home, modelIsReady: ready)
    }

    func testTheHeadlineSaysHowManyAgentsUseTheMemory() {
        let on = agent("claude", "Claude Code", [.memory, .guide, .startBriefing])
        let off = agent("cursor", "Cursor", [], missing: [.memory, .guide])
        XCTAssertEqual(screen([]).headline, "No agents found on this Mac")
        XCTAssertEqual(screen([off]).headline, "No agent uses your memory yet")
        XCTAssertEqual(screen([on, off]).headline, "1 of 2 agents uses your memory")
        XCTAssertEqual(screen([on, agent("codex", "Codex", [.memory]), off]).headline, "2 of 3 agents use your memory")
        XCTAssertEqual(screen([on, on]).headline, "Both agents use your memory")
        XCTAssertEqual(screen([on, on, on]).headline, "All 3 agents use your memory")
        XCTAssertEqual(screen([on]).headline, "Your agent uses your memory")
    }

    func testEachAgentSaysWhatItHasAndWhatItCanDoNext() {
        let shown = screen([
            agent("claude", "Claude Code", [.memory, .guide, .startBriefing]),
            agent("codex", "Codex", [.memory, .guide], missing: [.startBriefing]),
            agent("cursor", "Cursor", [], missing: [.memory, .guide]),
        ])
        XCTAssertEqual(shown.agents.map(\.state), [.connected, .incomplete, .notConnected])
        XCTAssertEqual(shown.agents.map(\.detail), [
            "Starts each session with a briefing",
            "The briefing at the start of a session is missing",
            "Can't read or save memories",
        ])
        XCTAssertEqual(shown.agents.map(\.action), [nil, "Update", "Connect"])
    }

    func testAnAgentWithoutABriefingSaysSo() {
        XCTAssertEqual(screen([agent("cursor", "Cursor", [.memory, .guide])]).agents.first?.detail, "Asks for memories when it needs them")
    }

    func testTheSelectedAgentShowsEveryFile() {
        let shown = screen([agent("claude", "Claude Code", []), agent("codex", "Codex", [])], selected: "codex")
        XCTAssertEqual(shown.selected?.files, [
            .init(path: "~/.codex/config.toml", purpose: "Lets Codex read and save memories"),
            .init(path: "~/.codex/skills/ferro-memories/SKILL.md", purpose: "Tells Codex when to use them"),
            .init(path: "~/.codex/hooks/ferro-memories-session-start.sh", purpose: "Writes the briefing"),
            .init(path: "~/.codex/hooks.json", purpose: "Runs it at the start of a session"),
        ])
        XCTAssertEqual(shown.selected?.hint, "Codex asks you once whether it may run the briefing.")
        XCTAssertEqual(screen([agent("claude", "Claude Code", [])], selected: "gone").selected?.id, "claude")
    }

    func testItSaysWhetherAppleModelsHelpTheSearch() {
        XCTAssertEqual(screen([]).searchNote, "Apple's models on this Mac also find memories by what they mean.")
        XCTAssertEqual(screen([], ready: false).searchNote, "Search works by words. To find memories by what they mean, it needs macOS 26 and Apple Intelligence turned on.")
    }
}
