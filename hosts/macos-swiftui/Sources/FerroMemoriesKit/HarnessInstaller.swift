import Foundation

// MARK: - 1-Click Atomic Harness Installer, Diff Preview, Backup & Rollback

public struct HarnessInstallOptions: Sendable, Equatable {
    public var includeMcp: Bool
    public var includeSkill: Bool
    public var includePrimingHook: Bool
    public var serverCommand: String
    public var serverArgs: [String]
    public var skillSourceURL: URL?
    public var homeDirectory: URL

    public init(
        includeMcp: Bool = true,
        includeSkill: Bool = true,
        includePrimingHook: Bool = true,
        serverCommand: String = "",
        serverArgs: [String] = ["mcp"],
        skillSourceURL: URL? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) {
        self.includeMcp = includeMcp
        self.includeSkill = includeSkill
        self.includePrimingHook = includePrimingHook
        self.serverCommand = serverCommand.isEmpty
            ? HarnessInstaller.resolveDefaultServerCommand(homeDirectory: homeDirectory)
            : serverCommand
        self.serverArgs = serverArgs
        self.skillSourceURL = skillSourceURL
        self.homeDirectory = homeDirectory
    }
}

public struct HarnessInstallResult: Codable, Sendable, Equatable {
    public let harnessId: String
    public let action: String
    public let configURL: String
    public let backupURL: String?
    public let skillInstalledURL: String?
    public let hookInstalledURL: String?
    public let changedFiles: [String]
    public let diffPreview: String
}

public enum HarnessInstallerError: Error, Sendable, Equatable, LocalizedError {
    case unsupportedHarness(String)
    case malformedConfig(String)
    case backupNotFound(String)
    case previewBuild

    public var errorDescription: String? {
        switch self {
        case .unsupportedHarness(let id): return "Unsupported harness id: \(id)"
        case .malformedConfig(let detail): return "Refusing to modify malformed config file: \(detail)"
        case .backupNotFound(let path): return "Backup file does not exist: \(path)"
        case .previewBuild: return "A preview leaves agent settings alone. Use the normal FerroMemories to change them."
        }
    }
}

/// What an agent has of its connection to FerroMemories.
public struct AgentConnection: Sendable, Equatable {
    public enum Part: Sendable, CaseIterable {
        /// It can read and save memories.
        case memory
        /// It knows when to use them.
        case guide
        /// A new session starts with the most important ones.
        case startBriefing
    }

    public let present: [Part]
    /// Parts that the agent supports and doesn't have.
    public let missing: [Part]

    public init(present: [Part], missing: [Part]) {
        self.present = present
        self.missing = missing
    }
}

/// A file that connecting an agent creates or changes.
public struct AgentConnectionFile: Sendable, Equatable {
    public enum Role: Sendable { case server, guide, briefingScript, briefingHook }
    public let role: Role
    public let url: URL
}

public enum HarnessInstaller {
    public static let serverKey = "ferro-memories"
    private static let startScriptName = "ferro-memories-session-start.sh"
    /// Earlier versions wrote this table. Codex accepts it and never runs it.
    private static let ignoredCodexHookHeader = "[hooks.ferro_memories_session_start]"

    static func refusePreview(isPreview: Bool = BuildIdentity.isPreview) throws {
        if isPreview { throw HarnessInstallerError.previewBuild }
    }

    /// Resolves the absolute path to the installed `ferro-memories` CLI/MCP binary so GUI harnesses
    /// without `~/.local/bin` in `PATH` can launch it reliably.
    public static func resolveDefaultServerCommand(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> String {
        let fm = FileManager.default
        let candidates = [
            homeDirectory.appendingPathComponent(".local/bin/ferro-memories").path,
            "/opt/homebrew/bin/ferro-memories",
            "/usr/local/bin/ferro-memories",
        ]
        for path in candidates where fm.isExecutableFile(atPath: path) {
            return path
        }
        return "ferro-memories"
    }

    public struct HarnessLayout: Sendable {
        public let id: String
        public let configURL: URL
        public let fallbackConfigURLs: [URL]
        public let skillsDirURL: URL
        public let hooksDirURL: URL
        /// The settings file whose `SessionStart` hooks this agent runs. Nil if FerroMemories knows none.
        public var startHooksURL: URL?
        public let isTOML: Bool
        public let jsonRootKey: String
    }

    public static func layout(
        for harnessId: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> HarnessLayout {
        let id = harnessId.lowercased()
        switch id {
        case "claude", "claude-code":
            return HarnessLayout(
                id: "claude",
                configURL: homeDirectory.appendingPathComponent(".claude.json"),
                fallbackConfigURLs: [homeDirectory.appendingPathComponent(".claude/mcp.json")],
                skillsDirURL: homeDirectory.appendingPathComponent(".claude/skills/ferro-memories"),
                hooksDirURL: homeDirectory.appendingPathComponent(".claude/hooks"),
                startHooksURL: homeDirectory.appendingPathComponent(".claude/settings.json"),
                isTOML: false,
                jsonRootKey: "mcpServers"
            )
        case "codex", "openai-codex":
            return HarnessLayout(
                id: "codex",
                configURL: homeDirectory.appendingPathComponent(".codex/config.toml"),
                fallbackConfigURLs: [],
                skillsDirURL: homeDirectory.appendingPathComponent(".codex/skills/ferro-memories"),
                hooksDirURL: homeDirectory.appendingPathComponent(".codex/hooks"),
                startHooksURL: homeDirectory.appendingPathComponent(".codex/hooks.json"),
                isTOML: true,
                jsonRootKey: "mcp_servers"
            )
        case "antigravity":
            return HarnessLayout(
                id: "antigravity",
                configURL: homeDirectory.appendingPathComponent(".gemini/antigravity/mcp_config.json"),
                fallbackConfigURLs: [],
                skillsDirURL: homeDirectory.appendingPathComponent(".gemini/config/skills/ferro-memories"),
                hooksDirURL: homeDirectory.appendingPathComponent(".gemini/config/hooks"),
                isTOML: false,
                jsonRootKey: "mcpServers"
            )
        case "opencode":
            return HarnessLayout(
                id: "opencode",
                configURL: homeDirectory.appendingPathComponent(".config/opencode/opencode.json"),
                fallbackConfigURLs: [homeDirectory.appendingPathComponent(".opencode/mcp.json")],
                skillsDirURL: homeDirectory.appendingPathComponent(".config/opencode/skills/ferro-memories"),
                hooksDirURL: homeDirectory.appendingPathComponent(".config/opencode/hooks"),
                isTOML: false,
                jsonRootKey: "mcp"
            )
        case "cursor":
            return HarnessLayout(
                id: "cursor",
                configURL: homeDirectory.appendingPathComponent(".cursor/mcp.json"),
                fallbackConfigURLs: [],
                skillsDirURL: homeDirectory.appendingPathComponent(".cursor/skills/ferro-memories"),
                hooksDirURL: homeDirectory.appendingPathComponent(".cursor/hooks"),
                isTOML: false,
                jsonRootKey: "mcpServers"
            )
        case "gemini-cli", "gemini":
            return HarnessLayout(
                id: "gemini-cli",
                configURL: homeDirectory.appendingPathComponent(".gemini/settings.json"),
                fallbackConfigURLs: [],
                skillsDirURL: homeDirectory.appendingPathComponent(".gemini/skills/ferro-memories"),
                hooksDirURL: homeDirectory.appendingPathComponent(".gemini/hooks"),
                isTOML: false,
                jsonRootKey: "mcpServers"
            )
        case "copilot", "github-copilot":
            return HarnessLayout(
                id: "copilot",
                configURL: homeDirectory.appendingPathComponent(".copilot/mcp-config.json"),
                fallbackConfigURLs: [],
                skillsDirURL: homeDirectory.appendingPathComponent(".copilot/skills/ferro-memories"),
                hooksDirURL: homeDirectory.appendingPathComponent(".copilot/hooks"),
                isTOML: false,
                jsonRootKey: "mcpServers"
            )
        case "kiro":
            return HarnessLayout(
                id: "kiro",
                configURL: homeDirectory.appendingPathComponent(".kiro/settings/mcp.json"),
                fallbackConfigURLs: [],
                skillsDirURL: homeDirectory.appendingPathComponent(".kiro/skills/ferro-memories"),
                hooksDirURL: homeDirectory.appendingPathComponent(".kiro/hooks"),
                isTOML: false,
                jsonRootKey: "mcpServers"
            )
        default:
            return HarnessLayout(
                id: id,
                configURL: homeDirectory.appendingPathComponent(".\(id)/mcp.json"),
                fallbackConfigURLs: [],
                skillsDirURL: homeDirectory.appendingPathComponent(".\(id)/skills/ferro-memories"),
                hooksDirURL: homeDirectory.appendingPathComponent(".\(id)/hooks"),
                isTOML: false,
                jsonRootKey: "mcpServers"
            )
        }
    }

    /// Whether a new session of this agent can start with a briefing.
    public static func supportsStartBriefing(_ harnessId: String) -> Bool {
        layout(for: harnessId).startHooksURL != nil
    }

    /// Real read-only check inspecting live config files (never reads or prints secret values).
    public static func isInstalled(
        harnessId: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Bool {
        let lay = layout(for: harnessId, homeDirectory: homeDirectory)
        let candidates = [lay.configURL] + lay.fallbackConfigURLs
        for url in candidates {
            guard let data = try? Data(contentsOf: url) else { continue }
            if lay.isTOML {
                let text = String(data: data, encoding: .utf8) ?? ""
                if text.contains("[mcp_servers.\(serverKey)]") || text.contains("[mcp_servers.\"\(serverKey)\"]") {
                    return true
                }
            } else {
                if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    if let servers = root[lay.jsonRootKey] as? [String: Any] {
                        if servers[serverKey] != nil { return true }
                        if lay.jsonRootKey == "mcp",
                           let nested = servers["servers"] as? [String: Any],
                           nested[serverKey] != nil {
                            return true
                        }
                    }
                    if let servers = root["mcpServers"] as? [String: Any], servers[serverKey] != nil {
                        return true
                    }
                }
            }
        }
        return false
    }

    /// Every file that connecting this agent creates or changes.
    public static func connectionFiles(
        for harnessId: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [AgentConnectionFile] {
        let lay = layout(for: harnessId, homeDirectory: homeDirectory)
        var files = [
            AgentConnectionFile(role: .server, url: lay.configURL),
            AgentConnectionFile(role: .guide, url: lay.skillsDirURL.appendingPathComponent("SKILL.md")),
        ]
        if let settingsURL = lay.startHooksURL {
            files.append(AgentConnectionFile(role: .briefingScript, url: lay.hooksDirURL.appendingPathComponent(startScriptName)))
            files.append(AgentConnectionFile(role: .briefingHook, url: settingsURL))
        }
        return files
    }

    public static func connection(
        harnessId: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> AgentConnection {
        let lay = layout(for: harnessId, homeDirectory: homeDirectory)
        func has(_ part: AgentConnection.Part) -> Bool {
            switch part {
            case .memory: return isInstalled(harnessId: harnessId, homeDirectory: homeDirectory)
            case .guide: return FileManager.default.fileExists(atPath: lay.skillsDirURL.appendingPathComponent("SKILL.md").path)
            case .startBriefing: return hasStartBriefing(lay)
            }
        }
        let supported = AgentConnection.Part.allCases.filter { $0 != .startBriefing || lay.startHooksURL != nil }
        return AgentConnection(present: supported.filter(has), missing: supported.filter { !has($0) })
    }

    /// Earlier versions wrote a script whose output no agent reads, so the script's text counts too.
    private static func hasStartBriefing(_ lay: HarnessLayout) -> Bool {
        guard let settingsURL = lay.startHooksURL,
              let script = try? String(contentsOf: lay.hooksDirURL.appendingPathComponent(startScriptName), encoding: .utf8),
              script.contains("--hook"),
              let data = try? Data(contentsOf: settingsURL),
              let settings = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = (settings["hooks"] as? [String: Any])?["SessionStart"] as? [[String: Any]]
        else { return false }
        return entries.contains(where: isOurStartHook)
    }

    private static func isOurStartHook(_ entry: [String: Any]) -> Bool {
        (entry["hooks"] as? [[String: Any]] ?? []).contains { ($0["command"] as? String)?.contains(startScriptName) == true }
    }

    private static func createBackupIfExists(for configURL: URL) throws -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: configURL.path) else { return nil }
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime]
        let stamp = fmt.string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let backupURL = configURL.deletingLastPathComponent()
            .appendingPathComponent("\(configURL.lastPathComponent).ferro-backup-\(stamp).bak")
        let data = try Data(contentsOf: configURL)
        try data.write(to: backupURL, options: .atomic)
        return backupURL
    }

    public static func install(
        harnessId: String,
        options: HarnessInstallOptions = HarnessInstallOptions()
    ) throws -> HarnessInstallResult {
        try refusePreview()
        let fm = FileManager.default
        let lay = layout(for: harnessId, homeDirectory: options.homeDirectory)
        try fm.createDirectory(at: lay.configURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        var changed: [String] = []
        var backupURL: URL? = nil

        if options.includeMcp {
            backupURL = try createBackupIfExists(for: lay.configURL)
            if lay.isTOML {
                var existing = ""
                if fm.fileExists(atPath: lay.configURL.path) {
                    guard let text = String(data: try Data(contentsOf: lay.configURL), encoding: .utf8) else {
                        throw HarnessInstallerError.malformedConfig(lay.configURL.path)
                    }
                    existing = text
                }
                let updated = upsertTomlSection(
                    in: removeTomlSection(in: existing, header: ignoredCodexHookHeader),
                    header: "[mcp_servers.\(serverKey)]",
                    bodyLines: [
                        "command = \"\(options.serverCommand)\"",
                        "args = [\(options.serverArgs.map { "\"\($0)\"" }.joined(separator: ", "))]",
                    ]
                )
                try Data(updated.utf8).write(to: lay.configURL, options: .atomic)
            } else {
                var root: [String: Any] = [:]
                if fm.fileExists(atPath: lay.configURL.path) {
                    let raw = try Data(contentsOf: lay.configURL)
                    guard let obj = try JSONSerialization.jsonObject(with: raw) as? [String: Any] else {
                        throw HarnessInstallerError.malformedConfig(lay.configURL.path)
                    }
                    root = obj
                }
                if options.includeMcp {
                    var servers = (root[lay.jsonRootKey] as? [String: Any]) ?? [:]
                    if lay.jsonRootKey == "mcp" {
                        // OpenCode v2.2.5 reads MCP servers from mcp.servers.<name>
                        var nested = (servers["servers"] as? [String: Any]) ?? [:]
                        nested[serverKey] = [
                            "type": "local",
                            "command": [options.serverCommand] + options.serverArgs,
                        ]
                        servers["servers"] = nested
                    } else {
                        servers[serverKey] = [
                            "command": options.serverCommand,
                            "args": options.serverArgs,
                        ]
                    }
                    root[lay.jsonRootKey] = servers
                }
                let outData = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
                try outData.write(to: lay.configURL, options: .atomic)
            }
            changed.append(lay.configURL.path)
        }

        var skillInstalled: String? = nil
        if options.includeSkill {
            try fm.createDirectory(at: lay.skillsDirURL, withIntermediateDirectories: true)
            let destSkill = lay.skillsDirURL.appendingPathComponent("SKILL.md")
            let content: Data
            if let src = options.skillSourceURL, fm.fileExists(atPath: src.path) {
                content = try Data(contentsOf: src)
            } else {
                content = Data(Self.defaultSkillMarkdown.utf8)
            }
            try content.write(to: destSkill, options: .atomic)
            skillInstalled = destSkill.path
            changed.append(destSkill.path)
        }

        var hookInstalled: String? = nil
        if options.includePrimingHook, let settingsURL = lay.startHooksURL {
            let hookFile = lay.hooksDirURL.appendingPathComponent(startScriptName)
            let registered = try updateStartHooks(at: settingsURL, adding: hookFile.path)
            try fm.createDirectory(at: lay.hooksDirURL, withIntermediateDirectories: true)
            let command = options.serverCommand.replacingOccurrences(of: "'", with: "'\\''")
            let script = """
            #!/bin/sh
            exec '\(command)' briefing --budget-tokens 150 --hook
            """
            try Data(script.utf8).write(to: hookFile, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hookFile.path)
            hookInstalled = hookFile.path
            changed.append(hookFile.path)
            if registered { changed.append(settingsURL.path) }
        }

        let diff = SmartAutoDetect.diffPreviewFor(
            harnessId: lay.id,
            configDir: lay.configURL.deletingLastPathComponent().path,
            includeMcp: options.includeMcp,
            includeSkill: options.includeSkill,
            includePrimingHook: options.includePrimingHook
        )
        return HarnessInstallResult(
            harnessId: lay.id,
            action: "install",
            configURL: lay.configURL.path,
            backupURL: backupURL?.path,
            skillInstalledURL: skillInstalled,
            hookInstalledURL: hookInstalled,
            changedFiles: changed,
            diffPreview: diff
        )
    }

    public static func uninstall(
        harnessId: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) throws -> HarnessInstallResult {
        try refusePreview()
        let fm = FileManager.default
        let lay = layout(for: harnessId, homeDirectory: homeDirectory)
        var changed: [String] = []
        var backupURL: URL?
        for url in [lay.configURL] + lay.fallbackConfigURLs where fm.fileExists(atPath: url.path) {
            let current = try Data(contentsOf: url)
            guard let cleaned = try withoutServer(current, lay, path: url.path) else { continue }
            let backup = try createBackupIfExists(for: url)
            backupURL = backupURL ?? backup
            try cleaned.write(to: url, options: .atomic)
            changed.append(url.path)
        }

        if let settingsURL = lay.startHooksURL, fm.fileExists(atPath: settingsURL.path),
           try updateStartHooks(at: settingsURL, adding: nil) {
            changed.append(settingsURL.path)
        }

        if fm.fileExists(atPath: lay.skillsDirURL.path) {
            try? fm.removeItem(at: lay.skillsDirURL)
            changed.append(lay.skillsDirURL.path)
        }
        let hookFile = lay.hooksDirURL.appendingPathComponent(startScriptName)
        if fm.fileExists(atPath: hookFile.path) {
            try? fm.removeItem(at: hookFile)
            changed.append(hookFile.path)
        }

        return HarnessInstallResult(
            harnessId: lay.id,
            action: "uninstall",
            configURL: lay.configURL.path,
            backupURL: backupURL?.path,
            skillInstalledURL: nil,
            hookInstalledURL: nil,
            changedFiles: changed,
            diffPreview: "- Removed \(serverKey) integration from \(lay.configURL.path)"
        )
    }

    /// The settings without our entry. Nil if they have none, so that the file stays as it is.
    private static func withoutServer(_ data: Data, _ lay: HarnessLayout, path: String) throws -> Data? {
        if lay.isTOML {
            guard let text = String(data: data, encoding: .utf8) else { throw HarnessInstallerError.malformedConfig(path) }
            let cleaned = ["[mcp_servers.\(serverKey)]", "[mcp_servers.\"\(serverKey)\"]", ignoredCodexHookHeader]
                .reduce(text) { removeTomlSection(in: $0, header: $1) }
            return cleaned == text ? nil : Data(cleaned.utf8)
        }
        guard var root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw HarnessInstallerError.malformedConfig(path)
        }
        var found = false
        for key in Set([lay.jsonRootKey, "mcpServers"]) {
            guard var servers = root[key] as? [String: Any] else { continue }
            if servers.removeValue(forKey: serverKey) != nil { found = true }
            if key == "mcp", var nested = servers["servers"] as? [String: Any], nested.removeValue(forKey: serverKey) != nil {
                servers["servers"] = nested
                found = true
            }
            root[key] = servers
        }
        return found ? try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]) : nil
    }

    /// Adds or removes our start hook and keeps every other setting. Returns whether the file changed.
    private static func updateStartHooks(at settingsURL: URL, adding scriptPath: String?) throws -> Bool {
        let fm = FileManager.default
        var settings: [String: Any] = [:]
        if fm.fileExists(atPath: settingsURL.path) {
            guard let parsed = try JSONSerialization.jsonObject(with: Data(contentsOf: settingsURL)) as? [String: Any] else {
                throw HarnessInstallerError.malformedConfig(settingsURL.path)
            }
            settings = parsed
        }
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        let existing = hooks["SessionStart"] as? [[String: Any]] ?? []
        var updated = existing
        if let scriptPath {
            guard !existing.contains(where: isOurStartHook) else { return false }
            updated.append(["hooks": [["type": "command", "command": scriptPath, "timeout": 10, "statusMessage": "Loading memories"]]])
        } else {
            updated.removeAll(where: isOurStartHook)
            guard updated.count != existing.count else { return false }
        }
        hooks["SessionStart"] = updated
        settings["hooks"] = hooks
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys])
        _ = try createBackupIfExists(for: settingsURL)
        try fm.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: settingsURL, options: .atomic)
        return true
    }

    public static func rollback(backupURL: URL, to configURL: URL) throws {
        try refusePreview()
        guard FileManager.default.fileExists(atPath: backupURL.path) else {
            throw HarnessInstallerError.backupNotFound(backupURL.path)
        }
        let data = try Data(contentsOf: backupURL)
        try FileManager.default.createDirectory(at: configURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: configURL, options: .atomic)
    }

    public static func listBackups(
        harnessId: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [URL] {
        let lay = layout(for: harnessId, homeDirectory: homeDirectory)
        let dir = lay.configURL.deletingLastPathComponent()
        let prefix = "\(lay.configURL.lastPathComponent).ferro-backup-"
        let contents = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return contents
            .filter { $0.lastPathComponent.hasPrefix(prefix) && $0.pathExtension == "bak" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    // MARK: - TOML Section Helpers (Preserve All Other Sections Untouched)

    static func upsertTomlSection(in text: String, header: String, bodyLines: [String]) -> String {
        let stripped = removeTomlSection(in: text, header: header)
        var out = stripped.trimmingCharacters(in: .newlines)
        if !out.isEmpty { out += "\n\n" }
        out += header + "\n" + bodyLines.joined(separator: "\n") + "\n"
        return out
    }

    static func removeTomlSection(in text: String, header: String) -> String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var kept: [String] = []
        var skipping = false
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == header {
                skipping = true
                continue
            }
            if skipping && trimmed.hasPrefix("[") && trimmed.hasSuffix("]") {
                skipping = false
            }
            if !skipping {
                kept.append(line)
            }
        }
        return kept.joined(separator: "\n")
    }

    /// The same text as `plugin/skills/ferro-memories/SKILL.md`; a test keeps them equal.
    public static let defaultSkillMarkdown = """
    ---
    name: ferro-memories
    description: Local-first cross-harness cognitive memory and collective Synapse mesh. Use for bounded-token recall (`briefing`, `search`, `get`, `why`, `fix`), storing verified fixes (`remember`, `supersede`, `pin`, `forget`), graduating recurring gotchas to Rulebook (`graduate`), simulating routing (`route-explain`), running REM sleep (`sleep`), and managing Ring 1-3 Synapse airlock (`synapse`).
    ---

    # FerroMemories (`ferro-memories@ferro`)

    ## Progressive Disclosure Rubric (Zero Context-Window Tax)

    1. **Start with a `<= 150`-token briefing:** Call `memories_briefing` (or `ferro-memories briefing --budget-tokens 150 --json`) when entering a repository or touching an unfamiliar file/error.
    2. **Search compact cards first:** Call `memories_search` (or `memories_fix` / `memories_why`) with `--budget-tokens 600`. Every returned card is whole (zero mid-card truncation).
    3. **Expand selectively:** Call `memories_get` only on the specific atom IDs you need to inspect in full.
    4. **Write verified knowledge, never raw dumps:** After resolving a bug or locking an architectural decision, call `memories_remember` (or `memories_supersede` when replacing an outdated fact). Never paste raw transcripts or secrets; `GuardedPipeline` redacts secrets fail-closed and Ring-0 episodes never leave the machine (`E_RING_VIOLATION`).
    5. **Graduate recurring gotchas to Rulebook:** When a `Gotcha` or `Preference` recurs across sessions, run `memories_graduate` to draft a canonical `.rules/<slug>.md` file.

    """
}
