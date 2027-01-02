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

public enum HarnessInstaller {
    public static let serverKey = "ferro-memories"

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

        if options.includeMcp || (lay.isTOML && options.includePrimingHook) {
            backupURL = try createBackupIfExists(for: lay.configURL)
            if lay.isTOML {
                let existing = (try? String(contentsOf: lay.configURL, encoding: .utf8)) ?? ""
                var updated = existing
                if options.includeMcp {
                    updated = upsertTomlSection(
                        in: updated,
                        header: "[mcp_servers.\(serverKey)]",
                        bodyLines: [
                            "command = \"\(options.serverCommand)\"",
                            "args = [\(options.serverArgs.map { "\"\($0)\"" }.joined(separator: ", "))]",
                        ]
                    )
                }
                if options.includePrimingHook {
                    updated = upsertTomlSection(
                        in: updated,
                        header: "[hooks.ferro_memories_session_start]",
                        bodyLines: [
                            "cmd = \"\(options.serverCommand) briefing --budget-tokens 150 --json\"",
                        ]
                    )
                }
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
        if options.includePrimingHook {
            try fm.createDirectory(at: lay.hooksDirURL, withIntermediateDirectories: true)
            let hookFile = lay.hooksDirURL.appendingPathComponent("ferro-memories-session-start.sh")
            let script = """
            #!/bin/sh
            exec \(options.serverCommand) briefing --budget-tokens 150 --json
            """
            try Data(script.utf8).write(to: hookFile, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hookFile.path)
            hookInstalled = hookFile.path
            changed.append(hookFile.path)

            if lay.id == "claude" {
                let settingsURL = options.homeDirectory.appendingPathComponent(".claude/settings.json")
                _ = try createBackupIfExists(for: settingsURL)
                var settingsObj: [String: Any] = [:]
                if fm.fileExists(atPath: settingsURL.path) {
                    let raw = try Data(contentsOf: settingsURL)
                    guard let parsed = try JSONSerialization.jsonObject(with: raw) as? [String: Any] else {
                        throw HarnessInstallerError.malformedConfig(settingsURL.path)
                    }
                    settingsObj = parsed
                }
                var hooksObj = (settingsObj["hooks"] as? [String: Any]) ?? [:]
                var sessionStart = (hooksObj["SessionStart"] as? [[String: Any]]) ?? []
                let alreadyRegistered = sessionStart.contains { entry in
                    guard let inner = entry["hooks"] as? [[String: Any]] else { return false }
                    return inner.contains { ($0["command"] as? String)?.contains("ferro-memories-session-start.sh") == true }
                }
                if !alreadyRegistered {
                    sessionStart.append([
                        "hooks": [
                            [
                                "type": "command",
                                "command": hookFile.path,
                                "timeout": 10,
                                "statusMessage": "Priming FerroMemories context...",
                            ]
                        ]
                    ])
                    hooksObj["SessionStart"] = sessionStart
                    settingsObj["hooks"] = hooksObj
                    let out = try JSONSerialization.data(withJSONObject: settingsObj, options: [.prettyPrinted, .sortedKeys])
                    try fm.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try out.write(to: settingsURL, options: .atomic)
                    changed.append(settingsURL.path)
                }
            }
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
        let backupURL = try createBackupIfExists(for: lay.configURL)

        if fm.fileExists(atPath: lay.configURL.path) {
            if lay.isTOML {
                var text = try String(contentsOf: lay.configURL, encoding: .utf8)
                text = removeTomlSection(in: text, header: "[mcp_servers.\(serverKey)]")
                text = removeTomlSection(in: text, header: "[hooks.ferro_memories_session_start]")
                try Data(text.utf8).write(to: lay.configURL, options: .atomic)
            } else {
                let raw = try Data(contentsOf: lay.configURL)
                if var root = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any] {
                    if var servers = root[lay.jsonRootKey] as? [String: Any] {
                        servers.removeValue(forKey: serverKey)
                        if lay.jsonRootKey == "mcp", var nested = servers["servers"] as? [String: Any] {
                            nested.removeValue(forKey: serverKey)
                            servers["servers"] = nested
                        }
                        root[lay.jsonRootKey] = servers
                    }
                    let outData = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
                    try outData.write(to: lay.configURL, options: .atomic)
                }
            }
            changed.append(lay.configURL.path)
        }

        if lay.id == "claude" {
            let settingsURL = homeDirectory.appendingPathComponent(".claude/settings.json")
            if fm.fileExists(atPath: settingsURL.path),
               let raw = try? Data(contentsOf: settingsURL),
               var settingsObj = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any],
               var hooksObj = settingsObj["hooks"] as? [String: Any],
               let sessionStart = hooksObj["SessionStart"] as? [[String: Any]] {
                let filtered = sessionStart.filter { entry in
                    guard let inner = entry["hooks"] as? [[String: Any]] else { return true }
                    return !inner.contains { ($0["command"] as? String)?.contains("ferro-memories-session-start.sh") == true }
                }
                if filtered.count != sessionStart.count {
                    _ = try createBackupIfExists(for: settingsURL)
                    hooksObj["SessionStart"] = filtered
                    settingsObj["hooks"] = hooksObj
                    let out = try JSONSerialization.data(withJSONObject: settingsObj, options: [.prettyPrinted, .sortedKeys])
                    try out.write(to: settingsURL, options: .atomic)
                    changed.append(settingsURL.path)
                }
            }
        }

        if fm.fileExists(atPath: lay.skillsDirURL.path) {
            try? fm.removeItem(at: lay.skillsDirURL)
            changed.append(lay.skillsDirURL.path)
        }
        let hookFile = lay.hooksDirURL.appendingPathComponent("ferro-memories-session-start.sh")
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

    public static let defaultSkillMarkdown = """
    ---
    name: ferro-memories
    description: Local-first cross-harness cognitive memory and collective Synapse mesh. Use for bounded-token recall (`briefing`, `search`, `get`, `fix`), storing verified fixes (`remember`, `supersede`), graduating recurring gotchas (`graduate`), and managing Ring 1-3 Synapse airlock.
    ---

    # FerroMemories

    1. Start with a `<= 150`-token briefing: `ferro-memories briefing --budget-tokens 150 --json`.
    2. Search compact whole cards with `--budget-tokens 600`.
    3. Expand selectively using `memories_get` for specific atom IDs.
    4. Never paste secrets or raw transcripts; `GuardedPipeline` enforces fail-closed redaction and Ring-0 sovereignty.
    """
}
