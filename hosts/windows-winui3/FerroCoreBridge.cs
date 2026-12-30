using System.Diagnostics;
using System.Text.Json;

namespace FerroMemories.Windows;

public sealed record FerroThemePalette(
    string Id,
    string Name,
    bool IsDark,
    string BgCanvas,
    string BgSurface,
    string BgElevated,
    string BorderSubtle,
    string BorderStrong,
    string TextPrimary,
    string TextSecondary,
    string TextMuted,
    string Accent,
    string AccentFg,
    string Success,
    string Warning,
    string Danger
);

public sealed record CoreIrEnvelope(
    string Kind,
    string Version,
    string Screen,
    string Theme,
    string Lens,
    int AtomsCount,
    int AirlockPending,
    bool AuditOk
);

/// <summary>
/// Typed stdio_ndjson bridge connecting the WinUI 3 shell to compiled `ferro-memories-core` (`windows-x86_64`).
/// </summary>
public sealed class FerroCoreBridge : IDisposable
{
    public static readonly IReadOnlyList<FerroThemePalette> OfficialThemes =
    [
        new("ferro", "Ferro", true, "#0b0d12", "#131720", "#1c212e", "#272e3f", "#3e4860", "#f1f5f9", "#a1adbf", "#7c879b", "#dc2626", "#ffffff", "#34d399", "#fbbf24", "#f87171"),
        new("ferro-light", "Ferro Light", false, "#f8fafc", "#ffffff", "#f1f5f9", "#e2e8f0", "#94a3b8", "#0f172a", "#475569", "#64748b", "#b91c1c", "#ffffff", "#15803d", "#b45309", "#b91c1c"),
        new("obsidian", "Obsidian", true, "#0b0f17", "#121826", "#1b2436", "#243047", "#3b4c6e", "#e6edf3", "#9fb0c8", "#7c8ea8", "#38bdf8", "#08121f", "#34d399", "#fbbf24", "#f87171"),
        new("paper", "Paper", false, "#f8fafc", "#ffffff", "#f1f5f9", "#e2e8f0", "#94a3b8", "#0f172a", "#475569", "#64748b", "#1d4ed8", "#ffffff", "#15803d", "#b45309", "#b91c1c"),
        new("helms", "Helms", true, "#090d16", "#111827", "#1c2538", "#263248", "#3f5273", "#f1f5f9", "#a5b4cf", "#7b8ba6", "#60a5fa", "#07101f", "#22c55e", "#f59e0b", "#ef4444"),
        new("high-contrast", "High Contrast", true, "#000000", "#0a0a0a", "#161616", "#767676", "#ffffff", "#ffffff", "#e5e5e5", "#cccccc", "#ffd400", "#000000", "#4ade80", "#fde047", "#ff6b6b"),
    ];

    public static readonly IReadOnlyList<string> OfficialScreens =
    [
        "brain_overview",
        "knowledge_graph",
        "search_debugger",
        "brain_activity_sleep",
        "synapse_mesh",
        "vaults_routing",
        "harness_embedder",
        "settings_cli_mcp",
    ];

    private Process? _process;

    public static FerroThemePalette ResolveTheme(string themeId) =>
        OfficialThemes.FirstOrDefault(t => t.Id.Equals(themeId, StringComparison.OrdinalIgnoreCase)) ?? OfficialThemes[0];

    public void Start(string coreExecutablePath)
    {
        var psi = new ProcessStartInfo(coreExecutablePath, "--stdio")
        {
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            UseShellExecute = false,
            CreateNoWindow = true,
        };
        _process = Process.Start(psi);
    }

    public Task<CoreIrEnvelope?> SyncStoreCountsAsync(SQLiteBrainStore store, string activeLens, CancellationToken ct = default)
    {
        var c = store.GetCounts();
        return SendCommandAsync(new
        {
            op = "sync_state",
            atoms_count = c.AtomsCount,
            airlock_pending = c.AirlockPending,
            episodes_count = c.EpisodesCount,
            redactions_applied = c.RedactionsApplied,
            active_lens = activeLens,
        }, ct);
    }

    public async Task<CoreIrEnvelope?> SendCommandAsync(object payload, CancellationToken ct = default)
    {
        if (_process is null || _process.HasExited) return null;
        var line = JsonSerializer.Serialize(payload);
        await _process.StandardInput.WriteLineAsync(line.AsMemory(), ct);
        await _process.StandardInput.FlushAsync(ct);
        var raw = await _process.StandardOutput.ReadLineAsync(ct);
        if (string.IsNullOrWhiteSpace(raw)) return null;
        using var doc = JsonDocument.Parse(raw);
        var root = doc.RootElement;
        return new CoreIrEnvelope(
            Kind: root.TryGetProperty("kind", out var k) ? k.GetString() ?? "" : "",
            Version: root.TryGetProperty("version", out var v) ? v.GetString() ?? SQLiteBrainStore.Version : SQLiteBrainStore.Version,
            Screen: root.TryGetProperty("screen", out var s) ? s.GetString() ?? "brain_overview" : "brain_overview",
            Theme: root.TryGetProperty("theme", out var th) ? th.GetString() ?? "ferro" : "ferro",
            Lens: root.TryGetProperty("lens", out var ln) ? ln.GetString() ?? "auto" : "auto",
            AtomsCount: root.TryGetProperty("atoms_count", out var ac) ? ac.GetInt32() : 0,
            AirlockPending: root.TryGetProperty("airlock_pending", out var ap) ? ap.GetInt32() : 0,
            AuditOk: root.TryGetProperty("audit_ok", out var a) && a.GetBoolean()
        );
    }

    public void Dispose()
    {
        if (_process is not null && !_process.HasExited)
        {
            try { _process.Kill(); } catch { }
        }
        _process?.Dispose();
    }
}
