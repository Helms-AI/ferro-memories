@testable import FerroMemoriesKit
import XCTest

/// What an agent receives when a session starts, and where the hook for it is registered.
final class StartBriefingTests: XCTestCase {
    private var home = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("fm_start_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: home) }

    private func cue(_ cards: [String]) -> PrimingCue {
        PrimingCue(schemaVersion: 1, repoSlug: "acme/shop", budgetTokens: 150, usedTokens: 20, cards: cards)
    }

    private func install(_ id: String) throws -> HarnessInstallResult {
        try HarnessInstaller.install(harnessId: id, options: HarnessInstallOptions(serverCommand: "/opt/my tools/ferro-memories", homeDirectory: home))
    }

    private func read(_ path: String) throws -> String { try String(contentsOf: home.appendingPathComponent(path), encoding: .utf8) }

    private func startCommands(_ path: String) throws -> [String] {
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: home.appendingPathComponent(path))) as? [String: Any])
        let entries = (root["hooks"] as? [String: Any])?["SessionStart"] as? [[String: Any]] ?? []
        return entries.flatMap { $0["hooks"] as? [[String: Any]] ?? [] }.compactMap { $0["command"] as? String }
    }

    func testTheOutputHasOnlyTheFieldsThatAgentsRead() throws {
        let line = try XCTUnwrap(SessionStartOutput(cue(["[Decision] Prices are \"whole\" cents"])).json)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: [String: String]])
        XCTAssertEqual(Array(root.keys), ["hookSpecificOutput"])
        let output = try XCTUnwrap(root["hookSpecificOutput"])
        XCTAssertEqual(Set(output.keys), ["hookEventName", "additionalContext"])
        XCTAssertEqual(output["hookEventName"], "SessionStart")
        let text = try XCTUnwrap(output["additionalContext"])
        XCTAssertTrue(text.contains("acme/shop"))
        XCTAssertTrue(text.contains("- [Decision] Prices are \"whole\" cents"))
    }

    func testNothingIsPrintedWithoutMemories() {
        XCTAssertNil(SessionStartOutput(cue([])).json)
    }

    func testClaudeAndCodexRunTheHook() throws {
        for (id, file) in [("claude", ".claude/settings.json"), ("codex", ".codex/hooks.json")] {
            let result = try install(id)
            _ = try install(id)
            let script = try XCTUnwrap(result.hookInstalledURL)
            XCTAssertEqual(try startCommands(file), [script], "\(id) has it once")
            XCTAssertTrue(try String(contentsOfFile: script, encoding: .utf8).contains("'/opt/my tools/ferro-memories' briefing --budget-tokens 150 --hook"))
            _ = try HarnessInstaller.uninstall(harnessId: id, homeDirectory: home)
            XCTAssertEqual(try startCommands(file), [])
            XCTAssertFalse(FileManager.default.fileExists(atPath: script))
        }
    }

    func testOtherHooksOfCodexStay() throws {
        let url = home.appendingPathComponent(".codex/hooks.json")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"mine"}]}]}}"#.utf8).write(to: url)
        _ = try install("codex")
        XCTAssertEqual(try startCommands(".codex/hooks.json").count, 2)
        _ = try HarnessInstaller.uninstall(harnessId: "codex", homeDirectory: home)
        XCTAssertEqual(try startCommands(".codex/hooks.json"), ["mine"])
    }

    func testTheTableThatCodexIgnoredIsRemoved() throws {
        let url = home.appendingPathComponent(".codex/config.toml")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("model = \"x\"\n\n[hooks.ferro_memories_session_start]\ncmd = \"old\"\n".utf8).write(to: url)
        _ = try install("codex")
        let text = try read(".codex/config.toml")
        XCTAssertFalse(text.contains("ferro_memories_session_start"))
        XCTAssertTrue(text.contains("model = \"x\""))
    }

    func testAgentsWithoutASupportedHookGetNoScript() throws {
        for id in ["cursor", "opencode", "gemini-cli", "kiro"] {
            XCTAssertNil(try install(id).hookInstalledURL, id)
            XCTAssertFalse(HarnessInstaller.supportsStartBriefing(id), id)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: home.appendingPathComponent(".cursor/hooks").path))
        XCTAssertTrue(HarnessInstaller.supportsStartBriefing("claude"))
        XCTAssertTrue(HarnessInstaller.supportsStartBriefing("codex"))
    }

    func testSettingsThatCannotBeReadAreNotReplaced() throws {
        let url = home.appendingPathComponent(".codex/config.toml")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = Data([0x61, 0xFF, 0xFE, 0x62])
        try original.write(to: url)
        XCTAssertThrowsError(try install("codex"))
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    func testTheAppInstallsTheSameGuideAsThePlugin() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../..").standardizedFileURL
        let guide = try String(contentsOf: repo.appendingPathComponent("plugin/skills/ferro-memories/SKILL.md"), encoding: .utf8)
        XCTAssertEqual(HarnessInstaller.defaultSkillMarkdown, guide)
    }
}
