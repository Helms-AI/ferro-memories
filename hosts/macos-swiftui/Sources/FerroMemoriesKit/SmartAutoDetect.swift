import Foundation
import NaturalLanguage

// MARK: - Smart Auto-Detect @ferro/embedder@1, Sleep LLM & @ferro/harness-discovery@1

public struct EmbedderOption: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let tier: String
    public let displayName: String
    public let footprint: String
    public let available: Bool
    public let recommended: Bool
    public let detail: String

    public init(id: String, tier: String, displayName: String, footprint: String, available: Bool, recommended: Bool, detail: String) {
        self.id = id
        self.tier = tier
        self.displayName = displayName
        self.footprint = footprint
        self.available = available
        self.recommended = recommended
        self.detail = detail
    }
}

public struct SleepLlmOption: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let displayName: String
    public let available: Bool
    public let recommended: Bool
    public let detail: String

    public init(id: String, displayName: String, available: Bool, recommended: Bool, detail: String) {
        self.id = id
        self.displayName = displayName
        self.available = available
        self.recommended = recommended
        self.detail = detail
    }
}

public struct DetectedHarnessItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let displayName: String
    public let vendor: String
    public let configDir: String
    public let detected: Bool
    public var installed: Bool
    public let diffPreview: String

    public init(id: String, displayName: String, vendor: String, configDir: String, detected: Bool, installed: Bool, diffPreview: String) {
        self.id = id
        self.displayName = displayName
        self.vendor = vendor
        self.configDir = configDir
        self.detected = detected
        self.installed = installed
        self.diffPreview = diffPreview
    }
}

public enum SmartAutoDetect {
    /// Live async probe of Ollama, LM Studio, and Magnitude; refreshes `LocalRuntimeProbeCache`.
    public static func probeLocalRuntimes() async -> LocalRuntimeProbeResult {
        await LocalRuntimeEmbedder.probeAll()
    }

    public static func detectEmbeddersAsync() async -> [EmbedderOption] {
        _ = await probeLocalRuntimes()
        return detectEmbedders()
    }

    public static func detectEmbedders() -> [EmbedderOption] {
        let nlAvailable = NLEmbedding.sentenceEmbedding(for: .english) != nil
            || NLEmbedding.wordEmbedding(for: .english) != nil
            || (NLContextualEmbedding(language: .english)?.hasAvailableAssets ?? false)
        let probe = LocalRuntimeProbeCache.get()
        let ollamaBinary = SubprocessRunner.locateExecutable(["ollama"]) != nil
        let magnitudeBinary = LocalRuntimeEmbedder.magnitudeBinaryURL() != nil
        let localRuntimeFound = probe.anyReachable || ollamaBinary || magnitudeBinary

        let localDetail: String
        if probe.anyReachable {
            let modelSummary = probe.allModels.prefix(3).joined(separator: ", ")
            let suffix = modelSummary.isEmpty ? "online" : modelSummary
            localDetail = "Live runtime detected (\(suffix))"
        } else if ollamaBinary || magnitudeBinary {
            var installed: [String] = []
            if ollamaBinary { installed.append("Ollama") }
            if magnitudeBinary { installed.append("Magnitude (\(probe.magnitudeStatusSummary))") }
            localDetail = "Installed: \(installed.joined(separator: ", ")) · probe to refresh live models"
        } else {
            localDetail = "Install Ollama, Magnitude, or LM Studio to enable"
        }

        let coreMlDownloaded = CoreMlMlxEmbedder.catalog.filter {
            switch CoreMlMlxEmbedder(modelId: $0.id).status() {
            case .ready, .loaded: return true
            default: return false
            }
        }
        let coreMlDetail = coreMlDownloaded.isEmpty
            ? "Catalog ready (bge-small · nomic-embed-text · snowflake-arctic-embed2) · not downloaded"
            : "Downloaded: \(coreMlDownloaded.map(\.id).joined(separator: ", "))"

        let byoKeyCount = ByoApiVendor.allCases.filter {
            KeychainSecretStore().getSecret(account: $0.keychainAccount) != nil
        }.count
        let byoDetail = byoKeyCount > 0
            ? "\(byoKeyCount) provider key(s) configured in macOS Keychain"
            : "Disabled by default · API keys stored strictly in macOS Keychain"

        return [
            EmbedderOption(
                id: "tier0-bm25-ngram",
                tier: "Tier 0",
                displayName: "Built-in Pure-Ferro BM25F + N-Gram Sparse",
                footprint: "0 MB",
                available: true,
                recommended: !nlAvailable,
                detail: "Zero download · exact code symbol, error code, and char n-gram recall"
            ),
            EmbedderOption(
                id: "tier1a-apple-nl",
                tier: "Tier 1a",
                displayName: "Apple NaturalLanguage (NLContextualEmbedding)",
                footprint: "0 MB",
                available: nlAvailable,
                recommended: nlAvailable,
                detail: nlAvailable
                    ? "macOS on-device Neural Engine · zero extra download · active"
                    : "Apple NL assets unavailable on this host; falling back to Tier 0"
            ),
            EmbedderOption(
                id: "tier1a-coreml-mlx",
                tier: "Tier 1a+",
                displayName: "Apple Silicon CoreML / MLX Local Models",
                footprint: "64–270 MB",
                available: !coreMlDownloaded.isEmpty,
                recommended: false,
                detail: coreMlDetail
            ),
            EmbedderOption(
                id: "tier1b-local-runtime",
                tier: "Tier 1b",
                displayName: "Local Runtimes (Ollama / Magnitude / LM Studio)",
                footprint: "Local",
                available: localRuntimeFound,
                recommended: false,
                detail: localDetail
            ),
            EmbedderOption(
                id: "tier2-byo-api",
                tier: "Tier 2",
                displayName: "Opt-In BYO APIs (OpenAI / Voyage / Gemini / Cohere)",
                footprint: "Keychain Only",
                available: byoKeyCount > 0,
                recommended: false,
                detail: byoDetail
            ),
        ]
    }

    public static func recommendedEmbedderId() -> String {
        detectEmbedders().first(where: { $0.recommended })?.id ?? "tier0-bm25-ngram"
    }

    public static func detectSleepLlms() -> [SleepLlmOption] {
        let probe = LocalRuntimeProbeCache.get()
        let ollamaPresent = probe.ollamaReachable || SubprocessRunner.locateExecutable(["ollama"]) != nil
        let fmSupported = AppleFoundationModelsAdapter.isRuntimeSupported()
        let acpAvailable = SubprocessRunner.locateExecutable(["opencode", "claude", "codex"]) != nil

        return [
            SleepLlmOption(
                id: "deterministic-only",
                displayName: "Pure Deterministic Extractor (Zero LLM)",
                available: true,
                recommended: !fmSupported && !ollamaPresent,
                detail: "Always active · extracts verified error -> fix pairs & user corrections offline"
            ),
            SleepLlmOption(
                id: "apple-foundation-models",
                displayName: "Apple Intelligence FoundationModels (On-Device)",
                available: fmSupported,
                recommended: fmSupported,
                detail: fmSupported
                    ? "On-device macOS Apple Silicon consolidation during idle AC power"
                    : "Requires macOS 26+ FoundationModels runtime (falls back to deterministic)"
            ),
            SleepLlmOption(
                id: "local-ollama-magnitude",
                displayName: "Local Ollama / Magnitude Instruct Model",
                available: ollamaPresent,
                recommended: !fmSupported && ollamaPresent,
                detail: probe.ollamaReachable
                    ? "Ollama live (\(probe.ollamaModels.prefix(2).joined(separator: ", ")))"
                    : (ollamaPresent ? "Ollama installed · start server to enable REM clustering" : "Not currently installed")
            ),
            SleepLlmOption(
                id: "acp-harness",
                displayName: "Detected ACP Harness (opencode / claude / codex)",
                available: acpAvailable,
                recommended: false,
                detail: acpAvailable
                    ? "Delegates idle consolidation over @ferro/harness-discovery@1"
                    : "No ACP harness CLI detected on PATH"
            ),
        ]
    }

    private static func vendorForHarness(_ id: String, fallback: String) -> String {
        if !fallback.isEmpty && fallback != "Detected" { return fallback }
        switch id.lowercased() {
        case "antigravity", "gemini", "gemini-cli": return "Google"
        case "claude", "claude-code": return "Anthropic"
        case "codex", "openai-codex": return "OpenAI"
        case "cursor": return "Anysphere"
        case "opencode": return "SST"
        case "copilot", "github-copilot": return "GitHub"
        case "kiro": return "AWS"
        case "windsurf": return "Codeium"
        case "aider": return "Aider"
        case "pi": return "Pi"
        default: return "Local Harness"
        }
    }

    /// Reads `~/.config/harness-detection/registry.json` and checks REAL live config files for installation state.
    /// Never hardcodes `installed: true` and never reads/prints secret values from harness config files.
    public static func detectHarnesses(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        registryPath: String? = nil
    ) -> [DetectedHarnessItem] {
        let home = homeDirectory.path
        let regPath = registryPath ?? "\(home)/.config/harness-detection/registry.json"
        let fm = FileManager.default
        var seenIds = Set<String>()
        var items: [DetectedHarnessItem] = []

        if let data = try? Data(contentsOf: URL(fileURLWithPath: regPath)),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let harnesses = root["harnesses"] as? [String: [String: Any]] {
            let preferredOrder = ["antigravity", "claude", "codex", "cursor", "opencode", "windsurf", "gemini-cli", "copilot", "kiro", "pi"]
            let keys = preferredOrder.filter { harnesses[$0] != nil } + harnesses.keys.filter { !preferredOrder.contains($0) }.sorted()
            for id in keys {
                guard let rec = harnesses[id] else { continue }
                let detected = (rec["detected"] as? Bool) ?? false
                guard detected else { continue }
                let name = (rec["displayName"] as? String) ?? id.capitalized
                let rawVendor = (rec["vendor"] as? String) ?? ""
                let vendor = vendorForHarness(id, fallback: rawVendor)
                let dir = (rec["configDir"] as? String) ?? "\(home)/.\(id)"
                let installed = HarnessInstaller.isInstalled(harnessId: id, homeDirectory: homeDirectory)
                seenIds.insert(id)
                items.append(DetectedHarnessItem(
                    id: id,
                    displayName: name,
                    vendor: vendor,
                    configDir: dir,
                    detected: true,
                    installed: installed,
                    diffPreview: diffPreviewFor(harnessId: id, configDir: dir)
                ))
            }
        }

        // Supplement with direct live filesystem probes if registry.json is absent or incomplete
        let directSpecs: [(id: String, name: String, vendor: String, probePaths: [String], configDir: String)] = [
            ("antigravity", "Google Antigravity", "Google", ["\(home)/.gemini/antigravity/mcp_config.json", "\(home)/.gemini/antigravity"], "\(home)/.gemini/antigravity"),
            ("claude", "Claude Code", "Anthropic", ["\(home)/.claude.json", "\(home)/.claude/mcp.json", "\(home)/.claude"], "\(home)/.claude"),
            ("codex", "OpenAI Codex", "OpenAI", ["\(home)/.codex/config.toml", "\(home)/.codex"], "\(home)/.codex"),
            ("opencode", "OpenCode", "SST", ["\(home)/.config/opencode/opencode.json", "\(home)/.config/opencode", "\(home)/.opencode"], "\(home)/.config/opencode"),
            ("cursor", "Cursor", "Anysphere", ["\(home)/.cursor/mcp.json", "\(home)/.cursor"], "\(home)/.cursor"),
        ]
        for spec in directSpecs where !seenIds.contains(spec.id) {
            if spec.probePaths.contains(where: { fm.fileExists(atPath: $0) }) {
                let installed = HarnessInstaller.isInstalled(harnessId: spec.id, homeDirectory: homeDirectory)
                items.append(DetectedHarnessItem(
                    id: spec.id,
                    displayName: spec.name,
                    vendor: spec.vendor,
                    configDir: spec.configDir,
                    detected: true,
                    installed: installed,
                    diffPreview: diffPreviewFor(harnessId: spec.id, configDir: spec.configDir)
                ))
            }
        }
        return items
    }

    public static func diffPreviewFor(
        harnessId: String,
        configDir: String,
        includeMcp: Bool = true,
        includeSkill: Bool = true,
        includePrimingHook: Bool = true
    ) -> String {
        var lines: [String] = []
        if harnessId == "codex" {
            lines.append("--- \(configDir)/config.toml (diff preview)")
            if includeMcp {
                lines.append("+ [mcp_servers.ferro-memories]")
                lines.append("+ command = \"ferro-memories\"")
                lines.append("+ args = [\"mcp\"]")
            }
            if includeSkill {
                lines.append("+ # Install Skill: \(configDir)/skills/ferro-memories/SKILL.md")
            }
            if includePrimingHook {
                lines.append("+ [hooks.session_start]")
                lines.append("+ cmd = \"ferro-memories briefing --budget-tokens 150 --json\"")
            }
            if !includeMcp && !includeSkill && !includePrimingHook {
                lines.append("  (No components selected — enable MCP, Skill, or Priming Hook above)")
            }
            return lines.joined(separator: "\n")
        }
        let targetName: String
        switch harnessId {
        case "antigravity": targetName = "mcp_config.json"
        case "claude": targetName = "mcp.json"
        case "opencode": targetName = "opencode.json"
        default: targetName = "mcp.json"
        }
        lines.append("--- \(configDir)/\(targetName) (diff preview)")
        if includeMcp {
            lines.append("+ \"ferro-memories\": {")
            lines.append("+   \"command\": \"ferro-memories\",")
            lines.append("+   \"args\": [\"mcp\"]")
            lines.append("+ }")
        }
        if includeSkill {
            lines.append("+ // Install Skill: skills/ferro-memories/SKILL.md")
        }
        if includePrimingHook {
            lines.append("+ // SessionStart Hook: ferro-memories briefing --budget-tokens 150 --json")
        }
        if !includeMcp && !includeSkill && !includePrimingHook {
            lines.append("  (No components selected — enable MCP, Skill, or Priming Hook above)")
        }
        return lines.joined(separator: "\n")
    }
}
