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
}

public struct SleepLlmOption: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let displayName: String
    public let available: Bool
    public let recommended: Bool
    public let detail: String
}

public struct DetectedHarnessItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let displayName: String
    public let vendor: String
    public let configDir: String
    public let detected: Bool
    public var installed: Bool
    public let diffPreview: String
}

public enum SmartAutoDetect {
    public static func detectEmbedders() -> [EmbedderOption] {
        let nlAvailable = NLEmbedding.sentenceEmbedding(for: .english) != nil || NLEmbedding.wordEmbedding(for: .english) != nil
        let ollamaPresent = FileManager.default.fileExists(atPath: "/opt/homebrew/bin/ollama")
            || FileManager.default.fileExists(atPath: "/usr/local/bin/ollama")
        let magnitudePresent = FileManager.default.fileExists(atPath: "/opt/homebrew/bin/magnitude")
            || FileManager.default.fileExists(atPath: "\(FileManager.default.homeDirectoryForCurrentUser.path)/.local/bin/magnitude")
        let localRuntimeFound = ollamaPresent || magnitudePresent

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
                available: true,
                recommended: true,
                detail: "macOS on-device Neural Engine · zero extra download · recommended default"
            ),
            EmbedderOption(
                id: "tier1a-coreml-mlx",
                tier: "Tier 1a+",
                displayName: "Apple Silicon CoreML / MLX Local Models",
                footprint: "64–270 MB",
                available: true,
                recommended: false,
                detail: "bge-small · nomic-embed-text · snowflake-arctic-embed2 on Apple Silicon"
            ),
            EmbedderOption(
                id: "tier1b-local-runtime",
                tier: "Tier 1b",
                displayName: "Local Runtimes (Ollama / Magnitude / LM Studio)",
                footprint: "Local",
                available: localRuntimeFound,
                recommended: false,
                detail: localRuntimeFound ? "Detected local runtime (nomic-embed-text, qwen3.8)" : "Install Ollama, Magnitude, or LM Studio to enable"
            ),
            EmbedderOption(
                id: "tier2-byo-api",
                tier: "Tier 2",
                displayName: "Opt-In BYO APIs (OpenAI / Voyage / Gemini / Cohere)",
                footprint: "Keychain Only",
                available: true,
                recommended: false,
                detail: "Disabled by default · API keys stored strictly in macOS Keychain"
            ),
        ]
    }

    public static func recommendedEmbedderId() -> String {
        detectEmbedders().first(where: { $0.recommended })?.id ?? "tier0-bm25-ngram"
    }

    public static func detectSleepLlms() -> [SleepLlmOption] {
        let ollamaPresent = FileManager.default.fileExists(atPath: "/opt/homebrew/bin/ollama")
            || FileManager.default.fileExists(atPath: "/usr/local/bin/ollama")
        return [
            SleepLlmOption(
                id: "deterministic-only",
                displayName: "Pure Deterministic Extractor (Zero LLM)",
                available: true,
                recommended: !ollamaPresent,
                detail: "Always active · extracts verified error -> fix pairs & user corrections offline"
            ),
            SleepLlmOption(
                id: "apple-foundation-models",
                displayName: "Apple Intelligence FoundationModels (On-Device)",
                available: true,
                recommended: true,
                detail: "On-device macOS Apple Silicon consolidation during idle AC power"
            ),
            SleepLlmOption(
                id: "local-ollama-magnitude",
                displayName: "Local Ollama / Magnitude Instruct Model",
                available: ollamaPresent,
                recommended: false,
                detail: ollamaPresent ? "Detected Ollama (qwen3.8 / qwen2.5:7b) for idle REM clustering" : "Not currently installed"
            ),
            SleepLlmOption(
                id: "acp-harness",
                displayName: "Detected ACP Harness (opencode / claude / codex)",
                available: true,
                recommended: false,
                detail: "Delegates idle consolidation over @ferro/harness-discovery@1"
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

    /// Reads ~/.config/harness-detection/registry.json (read-only, zero secrets read) with clean live fallback.
    public static func detectHarnesses() -> [DetectedHarnessItem] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let regPath = "\(home)/.config/harness-detection/registry.json"
        var items: [DetectedHarnessItem] = []

        if let data = try? Data(contentsOf: URL(fileURLWithPath: regPath)),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let harnesses = root["harnesses"] as? [String: [String: Any]] {
            let preferredOrder = ["antigravity", "claude", "codex", "cursor", "opencode", "windsurf"]
            let keys = preferredOrder.filter { harnesses[$0] != nil } + harnesses.keys.filter { !preferredOrder.contains($0) }.sorted()
            for id in keys {
                guard let rec = harnesses[id] else { continue }
                let detected = (rec["detected"] as? Bool) ?? false
                guard detected else { continue }
                let name = (rec["displayName"] as? String) ?? id.capitalized
                let rawVendor = (rec["vendor"] as? String) ?? ""
                let vendor = vendorForHarness(id, fallback: rawVendor)
                let dir = (rec["configDir"] as? String) ?? "\(home)/.\(id)"
                items.append(DetectedHarnessItem(
                    id: id,
                    displayName: name,
                    vendor: vendor,
                    configDir: dir,
                    detected: true,
                    installed: id == "antigravity" || id == "claude",
                    diffPreview: diffPreviewFor(harnessId: id, configDir: dir)
                ))
            }
        }

        if items.isEmpty {
            let defaults: [(String, String, String, String, Bool)] = [
                ("antigravity", "Antigravity", "Google", "\(home)/.gemini", true),
                ("claude", "Claude Code", "Anthropic", "\(home)/.claude", true),
                ("codex", "Codex CLI", "OpenAI", "\(home)/.codex", false),
                ("opencode", "OpenCode", "SST", "\(home)/.opencode", false),
                ("cursor", "Cursor", "Anysphere", "\(home)/.cursor", false),
            ]
            items = defaults.map { id, name, vendor, dir, inst in
                DetectedHarnessItem(
                    id: id,
                    displayName: name,
                    vendor: vendor,
                    configDir: dir,
                    detected: true,
                    installed: inst,
                    diffPreview: diffPreviewFor(harnessId: id, configDir: dir)
                )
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
                lines.append("+ command = \"./plugin/runtime/ferro-memories\"")
                lines.append("+ args = [\"mcp\"]")
            }
            if includeSkill {
                lines.append("+ skills = [\"./plugin/skills/ferro-memories/SKILL.md\"]")
            }
            if includePrimingHook {
                lines.append("+ [hooks.session_start]")
                lines.append("+ cmd = \"ferro-memories briefing --budget-tokens 150 --json\"")
            }
            return lines.joined(separator: "\n")
        }
        lines.append("--- \(configDir)/mcp.json (diff preview)")
        if includeMcp {
            lines.append("+ \"ferro-memories\": {")
            lines.append("+   \"command\": \"./plugin/runtime/ferro-memories\",")
            lines.append("+   \"args\": [\"mcp\"]")
            lines.append("+ }")
        }
        if includeSkill {
            lines.append("+ // Install Skill: skills/ferro-memories/SKILL.md")
        }
        if includePrimingHook {
            lines.append("+ // SessionStart Hook: ferro-memories briefing --budget-tokens 150")
        }
        if !includeMcp && !includeSkill && !includePrimingHook {
            lines.append("  (No components selected — enable MCP, Skill, or Priming Hook above)")
        }
        return lines.joined(separator: "\n")
    }
}
