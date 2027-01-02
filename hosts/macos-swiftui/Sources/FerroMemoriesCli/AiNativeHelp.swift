import FerroMemoriesKit
import Foundation

public struct CommandSpec: Codable, Sendable {
    public let cli: String
    public let mcpTool: String
    public let sideEffects: String
    public let summary: String
    public let argsSchema: [String: String]

    enum CodingKeys: String, CodingKey {
        case cli, summary
        case mcpTool = "mcp_tool"
        case sideEffects = "side_effects"
        case argsSchema = "args_schema"
    }
}

public enum AiNativeHelp {
    public static let commandSpecs: [CommandSpec] = [
        CommandSpec(cli: "status", mcpTool: "memories_status", sideEffects: "read_only", summary: "Brain 4-strata counts, freshness summary, active lens, embedder tier, and Ring 0-3 health.", argsSchema: [:]),
        CommandSpec(cli: "sync", mcpTool: "memories_sync", sideEffects: "local_write", summary: "Multi-harness discovery & incremental <50ms byte-offset JSONL ingestion.", argsSchema: ["jsonl_path": "Optional JSONL transcript path", "harness": "Harness ID (claude|codex|antigravity)"]),
        CommandSpec(cli: "watch", mcpTool: "memories_watch", sideEffects: "local_write", summary: "Run foreground watcher + REM sleep scheduler, or install/uninstall LaunchAgent.", argsSchema: ["install_launch_agent": "true|false", "uninstall_launch_agent": "true|false", "status": "true|false"]),
        CommandSpec(cli: "briefing", mcpTool: "memories_briefing", sideEffects: "read_only", summary: "Build <=150-token 1-hop spreading-activation priming cue for active repo/file/error.", argsSchema: ["repo": "Repo slug", "file": "Active file path", "error_sig": "Active error signature", "budget_tokens": "Max tokens (<=150)", "hook": "true prints it as SessionStart hook output for Claude Code and Codex (command line only)"]),
        CommandSpec(cli: "search", mcpTool: "memories_search", sideEffects: "read_only", summary: "Hybrid BM25F + dense + 1-hop graph RRF search returning whole compact cards within budget.", argsSchema: ["query": "Code token, path, or semantic query", "lens": "auto|repo|all_work|vault|isolated", "vault": "Target vault ID", "budget_tokens": "Hard whole-card token budget (default 600)", "words_only": "true skips Apple's on-device models and searches by words alone"]),
        CommandSpec(cli: "get", mcpTool: "memories_get", sideEffects: "local_write", summary: "Step-2 progressive disclosure: expand full atom body, citations, and reinforce Hebbian weight.", argsSchema: ["id": "Memory atom ID"]),
        CommandSpec(cli: "why", mcpTool: "memories_why", sideEffects: "read_only", summary: "Retrieve Decision and Architecture rationale atoms for a file, symbol, or topic.", argsSchema: ["query": "Topic, file, or symbol", "budget_tokens": "Token cap (default 600)", "words_only": "true skips Apple's on-device models and searches by words alone"]),
        CommandSpec(cli: "fix", mcpTool: "memories_fix", sideEffects: "read_only", summary: "Retrieve verified FixPlaybook and Gotcha atoms for an error code or symptom.", argsSchema: ["query": "Error signature or symptom", "budget_tokens": "Token cap (default 600)", "words_only": "true skips Apple's on-device models and searches by words alone"]),
        CommandSpec(cli: "remember", mcpTool: "memories_remember", sideEffects: "local_write", summary: "Store a typed atom through GuardedPipeline redaction and MemoryRouter.", argsSchema: ["id": "Optional deterministic atom ID", "title": "Concise title", "summary": "Distilled takeaway", "body": "Optional detailed body", "kind": "Decision|Gotcha|FixPlaybook|Architecture|Preference|OpenThread", "vault": "Vault ID", "ring": "0|1|2|3", "path": "Cited relative path", "error_sig": "Optional error code"]),
        CommandSpec(cli: "supersede", mcpTool: "memories_supersede", sideEffects: "local_write", summary: "Replace an obsolete atom via causal supersedes edge (marks old atom orphaned/demoted).", argsSchema: ["old_id": "Obsolete atom ID", "title": "Updated title", "summary": "Updated summary"]),
        CommandSpec(cli: "pin", mcpTool: "memories_pin", sideEffects: "local_write", summary: "Pin or unpin an atom so it resists exponential synaptic decay.", argsSchema: ["id": "Atom ID", "pinned": "true|false"]),
        CommandSpec(cli: "forget", mcpTool: "memories_forget", sideEffects: "local_write", summary: "Delete a local atom by ID.", argsSchema: ["id": "Atom ID"]),
        CommandSpec(cli: "graduate", mcpTool: "memories_graduate", sideEffects: "local_write", summary: "Draft or write (--write --repo) canonical Rulebook .rules/graduated-<slug>.md.", argsSchema: ["id": "Atom ID", "write": "true|false", "repo": "Repository root path", "slug": "Optional rule slug"]),
        CommandSpec(cli: "route-explain", mcpTool: "memories_route_explain", sideEffects: "read_only", summary: "Run deterministic 4-layer MemoryRouter dry-run and return step-by-step RouteTrace.", argsSchema: ["path": "File or repo path", "git_org": "Git org name", "branch": "Git branch", "harness": "Harness ID"]),
        CommandSpec(cli: "sleep", mcpTool: "memories_sleep", sideEffects: "local_write", summary: "Fold exact copies, quarantine memories of deleted files that nobody used for 180 days, and offer team memories for review.", argsSchema: [:]),
        CommandSpec(cli: "tune", mcpTool: "memories_tune", sideEffects: "local_write", summary: "Inspect or run bounded shadow-evaluated self-tuning, rollback, freeze, benchmark, and DB maintenance.", argsSchema: ["action": "status|evaluate|apply|rollback|freeze|unfreeze|history|benchmark|maintenance", "revision": "Target policy revision for rollback", "dry_run": "true|false"]),
        CommandSpec(cli: "hygiene", mcpTool: "memories_hygiene", sideEffects: "local_write", summary: "Audit, quarantine, list, restore, merge duplicates, or prune low-value/noise memories.", argsSchema: ["action": "audit|quarantine|list|restore|prune|merge", "id": "Optional atom ID", "dry_run": "true|false"]),
        CommandSpec(cli: "feedback", mcpTool: "memories_feedback", sideEffects: "local_write", summary: "Record helpful or noise feedback to drive salience scoring and adaptive pattern learning.", argsSchema: ["id": "Memory atom ID", "rating": "helpful|noise", "reason": "Optional note", "quarantine": "true|false"]),
        CommandSpec(cli: "synapse", mcpTool: "memories_synapse", sideEffects: "network_opt_in", summary: "Manage Ring 1-3 Synapse Merkle-DAG, pairing, Airlock, and transports (blocks Ring 0).", argsSchema: ["action": "status|airlock|stage|approve|reject|pair|peers|push|pull|ask|transports", "id": "Atom ID or atom_hash", "channel": "Synapse channel", "token": "Pairing invite URL", "transport": "Transport kind", "query": "Federated query"]),
        CommandSpec(cli: "tui", mcpTool: "memories_tui", sideEffects: "ui_overlay", summary: "Launch interactive raw-termios ANSI Brain Inspector (JSON summary if non-TTY).", argsSchema: [:]),
        CommandSpec(cli: "mcp", mcpTool: "memories_mcp", sideEffects: "stdio_rpc", summary: "Start stdio JSON-RPC 2.0 MCP server exposing all 1:1 FerroMemories verbs.", argsSchema: [:]),
        CommandSpec(cli: "help --json", mcpTool: "memories_help_json", sideEffects: "read_only", summary: "Emit RFC 8259 self-teaching JSON capability, schema, and policy catalog.", argsSchema: [:]),
        CommandSpec(cli: "help --llms", mcpTool: "memories_help_llms", sideEffects: "read_only", summary: "Emit compact <2 KB agent cheat sheet for one-shot context priming.", argsSchema: [:]),
    ]

    public static func helpJsonString() -> String {
        let embedders = SmartAutoDetect.detectEmbedders().map { ["id": $0.id, "tier": $0.tier, "available": $0.available, "recommended": $0.recommended] }
        let commands: [[String: Any]] = commandSpecs.map { c in
            [
                "cli": c.cli,
                "mcp_tool": c.mcpTool,
                "side_effects": c.sideEffects,
                "summary": c.summary,
                "args_schema": c.argsSchema,
            ]
        }
        let payload: [String: Any] = [
            "schema_version": 1,
            "contract_id": FerroMemoriesConstants.contractId,
            "version": FerroMemoriesConstants.version,
            "binary": "ferro-memories",
            "command_count": commandSpecs.count,
            "security_invariants": [
                "hard_security_floor": "On · Protected (GuardedPipeline + RedactorChain)",
                "ring0_egress": "Forbidden (E_RING_VIOLATION)",
                "raw_vectors_on_wire": false,
                "whole_card_token_budget": true,
            ],
            "embedders": embedders,
            "commands": commands,
        ]
        let data = (try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])) ?? Data("{}".utf8)
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    /// Whether the person wants to read about a command rather than run it.
    static func isAskedFor(by arguments: [String]) -> Bool {
        guard let first = arguments.first else { return false }
        return ["help", "-h"].contains(first) || arguments.contains("--help") || arguments.dropFirst().first == "-h"
    }

    public static func helpLlmsString() -> String {
        """
        # ferro-memories v\(FerroMemoriesConstants.version) (1:1 GUI == CLI == stdio MCP)
        Contract: \(FerroMemoriesConstants.contractId) | Embedder: \(FerroMemoriesConstants.embedderContractId) | Synapse: \(FerroMemoriesConstants.synapseContractId)

        ## 2-Step Progressive Disclosure Rubric
        1. `ferro-memories briefing --repo <slug> --file <path> --budget-tokens 150` (<=150 tok priming)
        2. `ferro-memories search --query "<q>" --budget-tokens 600` (whole compact cards, 0 truncated)
        3. `ferro-memories get --id <atom_id>` (expand full body + Hebbian reinforce)

        ## All 23 Verbs (1:1 MCP tool = `memories_<verb>`)
        Read:   status | briefing | search | get | why | fix | route-explain | help --json | help --llms
        Write:  sync | watch | remember | supersede | pin | forget | graduate | sleep
        Adapt:  tune | hygiene | feedback
        Mesh:   synapse (status|airlock|stage|approve|reject|pair|peers|push|pull|ask|transports)
        Modes:  tui | mcp

        ## Hard Safety Invariants
        - GuardedPipeline redacts AWS/GitHub/API/JWT/PEM secrets fail-closed before disk/index/wire.
        - Isolated vaults never appear in `auto` or `personal` lenses.
        - Ring 0 episodes NEVER leave local node (`E_RING_VIOLATION`); Synapse syncs signed atoms only (0 raw vectors).
        """
    }
}
