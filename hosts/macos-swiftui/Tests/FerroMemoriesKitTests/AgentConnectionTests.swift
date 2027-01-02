@testable import FerroMemoriesKit
import XCTest

/// Which parts of the connection an agent has, and that disconnecting removes only those.
final class AgentConnectionTests: XCTestCase {
    private var home = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("fm_agent_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: home) }

    private func write(_ path: String, _ text: String) throws {
        let file = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    private func read(_ path: String) throws -> String { try String(contentsOf: home.appendingPathComponent(path), encoding: .utf8) }
    private func install(_ id: String) throws -> HarnessInstallResult {
        try HarnessInstaller.install(harnessId: id, options: HarnessInstallOptions(serverCommand: "/opt/ferro-memories", homeDirectory: home))
    }
    private func connection(_ id: String) -> AgentConnection { HarnessInstaller.connection(harnessId: id, homeDirectory: home) }

    func testTheListedFilesAreTheOnesThatConnectingChanges() throws {
        for id in ["claude", "codex", "opencode", "cursor"] {
            let listed = HarnessInstaller.connectionFiles(for: id, homeDirectory: home).map(\.url.path)
            XCTAssertEqual(Set(try install(id).changedFiles), Set(listed), id)
        }
    }

    func testAConnectedAgentHasEveryPartItSupports() throws {
        XCTAssertEqual(connection("claude").present, [])
        for (id, parts) in [("claude", AgentConnection.Part.allCases), ("cursor", [.memory, .guide])] {
            _ = try install(id)
            XCTAssertEqual(connection(id).present, parts, id)
            XCTAssertEqual(connection(id).missing, [], id)
        }
    }

    func testAnOlderConnectionLacksTheBriefing() throws {
        _ = try install("claude")
        try write(".claude/hooks/ferro-memories-session-start.sh", "#!/bin/sh\nexec ferro-memories briefing --json\n")
        XCTAssertEqual(connection("claude").missing, [.startBriefing])
        _ = try install("claude")
        XCTAssertEqual(connection("claude").missing, [])
    }

    func testDisconnectingAlsoClearsTheSecondSettingsFile() throws {
        try write(".claude/mcp.json", #"{"mcpServers":{"ferro-memories":{"command":"x"},"other":{"command":"y"}}}"#)
        XCTAssertEqual(connection("claude").present, [.memory])
        _ = try HarnessInstaller.uninstall(harnessId: "claude", homeDirectory: home)
        XCTAssertEqual(connection("claude").present, [])
        XCTAssertTrue(try read(".claude/mcp.json").contains("other"))
    }

    func testDisconnectingLeavesAFileWithoutOurEntryAsItIs() throws {
        let own = #"{ "theme": "dark", "mcpServers": {"other": {"command": "y"}} }"#
        try write(".claude.json", own)
        let result = try HarnessInstaller.uninstall(harnessId: "claude", homeDirectory: home)
        XCTAssertEqual(try read(".claude.json"), own)
        XCTAssertEqual(result.changedFiles, [])
        XCTAssertNil(result.backupURL)
    }

    func testDisconnectingRefusesSettingsItCannotRead() throws {
        try write(".cursor/mcp.json", #"{"mcpServers": {"ferro-memories": "#)
        XCTAssertThrowsError(try HarnessInstaller.uninstall(harnessId: "cursor", homeDirectory: home))
    }
}
