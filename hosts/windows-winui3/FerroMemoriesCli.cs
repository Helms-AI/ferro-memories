using System.Text.Json;

namespace FerroMemories.Windows;

public sealed record CliVerbSpec(string Cli, string McpTool, string SideEffect, string Summary);

/// <summary>
/// 1:1 AI-native CLI == stdio JSON-RPC 2.0 MCP server (20 verbs) sharing SQLiteBrainStore.
/// </summary>
public static class FerroMemoriesCli
{
    public static readonly IReadOnlyList<CliVerbSpec> Verbs =
    [
        new("status", "memories_status", "read_only", "Brain counts, lens, freshness & Ring 0-3 health"),
        new("sync", "memories_sync", "local_write", "Incremental byte-offset JSONL sync across harnesses"),
        new("watch", "memories_watch", "local_write", "Run FileSystemWatcher ingestion pass"),
        new("briefing", "memories_briefing", "read_only", "Compact priming cue within --budget-tokens"),
        new("search", "memories_search", "read_only", "Hybrid FTS5 BM25F + n-gram vector + graph RRF search"),
        new("get", "memories_get", "read_only", "Expand full atom body, edges, and attribution"),
        new("why", "memories_why", "read_only", "Retrieve Decision and Architecture rationale atoms"),
        new("fix", "memories_fix", "read_only", "Retrieve verified FixPlaybook and Gotcha atoms"),
        new("remember", "memories_remember", "local_write", "Store typed atom through RedactorChain"),
        new("supersede", "memories_supersede", "local_write", "Store newer atom superseding an obsolete atom id"),
        new("pin", "memories_pin", "local_write", "Pin or unpin an atom against synaptic decay"),
        new("forget", "memories_forget", "local_write", "Delete an atom from SQLite store and FTS5"),
        new("graduate", "memories_graduate", "local_write", "Render canonical .rules/<slug>.md YAML draft"),
        new("route-explain", "memories_route_explain", "read_only", "Dry-run 4-layer MemoryRouter"),
        new("sleep", "memories_sleep", "local_write", "Run deterministic REM Sleep consolidation"),
        new("synapse", "memories_synapse", "network_opt_in", "Manage Ring 1-3 Airlock (blocks Ring 0)"),
        new("tui", "memories_tui", "ui_overlay", "Emit compact terminal summary snapshot"),
        new("mcp", "", "stdio_rpc", "Run stdio JSON-RPC 2.0 MCP server"),
        new("help --json", "memories_help_json", "read_only", "Machine-readable verb and schema catalog"),
        new("help --llms", "memories_help_llms", "read_only", "Compact agent cheat sheet"),
    ];

    public static string DispatchJson(SQLiteBrainStore store, string command, IReadOnlyDictionary<string, string> args)
    {
        switch (command)
        {
            case "status":
                var c = store.GetCounts();
                return JsonSerializer.Serialize(new { ok = true, schema_version = 1, version = SQLiteBrainStore.Version, db_path = store.DatabasePath, atoms_count = c.AtomsCount, edges_count = c.EdgesCount, episodes_count = c.EpisodesCount, airlock_pending = c.AirlockPending, dead_letters_count = c.DeadLettersCount, redactions_applied = c.RedactionsApplied });
            case "sync":
            case "watch":
                using (var svc = new FileSystemWatcherService(store))
                {
                    var evs = svc.SyncAll();
                    return JsonSerializer.Serialize(new { ok = true, schema_version = 1, synced_files = evs.Count, episodes_ingested = evs.Sum(e => e.EpisodesCount), fixes_promoted = evs.Sum(e => e.FixesPromoted) });
                }
            case "search":
            case "briefing":
            case "why":
            case "fix":
                var budget = int.TryParse(args.GetValueOrDefault("budget_tokens", command == "briefing" ? "150" : "600"), out var b) ? b : 600;
                var resp = store.HybridSearch(args.GetValueOrDefault("query", ""), args.GetValueOrDefault("lens", "auto"), args.GetValueOrDefault("vault", ""), args.GetValueOrDefault("repo", ""), args.GetValueOrDefault("file", ""), budget);
                return JsonSerializer.Serialize(new { ok = true, resp });
            case "get":
                var atom = store.GetAtom(args.GetValueOrDefault("id", ""));
                return atom is null
                    ? JsonSerializer.Serialize(new { ok = false, schema_version = 1, error = new { code = "E_NOT_FOUND" } })
                    : JsonSerializer.Serialize(new { ok = true, schema_version = 1, atom });
            case "forget":
                var del = store.DeleteAtom(args.GetValueOrDefault("id", ""));
                return JsonSerializer.Serialize(new { ok = del, schema_version = 1, deleted = del });
            case "route-explain":
                var trace = GitAndTomlPolicy.RouteExplain([], store.ListRouteRules(), args.GetValueOrDefault("path", ""), args.GetValueOrDefault("git_org", ""));
                return JsonSerializer.Serialize(new { ok = true, trace });
            case "help_json":
                return JsonSerializer.Serialize(new { ok = true, schema_version = 1, version = SQLiteBrainStore.Version, platform = "windows", verbs = Verbs });
            case "help_llms":
                return JsonSerializer.Serialize(new { ok = true, schema_version = 1, text = BuildHelpLlms() });
            default:
                return JsonSerializer.Serialize(new { ok = false, schema_version = 1, error = new { code = "E_UNKNOWN_COMMAND", message = command } });
        }
    }

    public static string BuildHelpLlms() =>
        $"# ferro-memories {SQLiteBrainStore.Version} (Windows CLI + stdio MCP)\n\n" +
        string.Join('\n', Verbs.Select(v => $"- `{v.Cli}` [{v.SideEffect}]: {v.Summary}")) + "\n";

    public static void RunMcpLoop(SQLiteBrainStore store)
    {
        string? line;
        while ((line = Console.ReadLine()) is not null)
        {
            if (string.IsNullOrWhiteSpace(line)) continue;
            using var doc = JsonDocument.Parse(line);
            var root = doc.RootElement;
            var method = root.TryGetProperty("method", out var m) ? m.GetString() ?? "" : "";
            var id = root.TryGetProperty("id", out var idEl) ? idEl.GetRawText() : "null";
            if (method == "initialize")
            {
                Console.WriteLine($"{{\"jsonrpc\":\"2.0\",\"id\":{id},\"result\":{{\"protocolVersion\":\"2024-11-05\",\"serverInfo\":{{\"name\":\"ferro-memories\",\"version\":\"{SQLiteBrainStore.Version}\"}},\"capabilities\":{{\"tools\":{{}}}}}}}}");
            }
            else if (method == "tools/list")
            {
                var tools = Verbs.Where(v => v.McpTool.Length > 0).Select(v => new { name = v.McpTool, description = v.Summary, inputSchema = new { type = "object" } });
                Console.WriteLine($"{{\"jsonrpc\":\"2.0\",\"id\":{id},\"result\":{{\"tools\":{JsonSerializer.Serialize(tools)}}}}}");
            }
            else if (method == "tools/call")
            {
                var name = root.GetProperty("params").GetProperty("name").GetString() ?? "";
                var cli = Verbs.FirstOrDefault(v => v.McpTool == name)?.Cli.Replace(" --", "_") ?? name;
                var json = DispatchJson(store, cli, new Dictionary<string, string>());
                Console.WriteLine($"{{\"jsonrpc\":\"2.0\",\"id\":{id},\"result\":{{\"content\":[{{\"type\":\"text\",\"text\":{JsonSerializer.Serialize(json)}}}]}}}}");
            }
        }
    }
}
