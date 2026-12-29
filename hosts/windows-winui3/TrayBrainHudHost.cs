namespace FerroMemories.Windows;

public sealed record TrayMenuAction(string Id, string Label, string Shortcut, bool Checked = false);

/// <summary>
/// Windows System Tray Brain HUD menu model matching macOS `TrayBrainHudController` 1:1.
/// </summary>
public static class TrayBrainHudHost
{
    public static IReadOnlyList<TrayMenuAction> BuildMenu(string activeLens, int airlockPending) =>
    [
        new("open_app", "Open FerroMemories", "Ctrl+Shift+O"),
        new("lens_auto", "Lens: Auto (Repo + Global)", "", activeLens == "auto"),
        new("lens_repo", "Lens: This Repo Only", "", activeLens == "repo"),
        new("lens_work", "Lens: All Work Vaults", "", activeLens == "all_work"),
        new("lens_isolated", "Lens: Isolated Vault", "", activeLens == "isolated"),
        new("run_sleep", "Run REM Sleep Consolidation", "Ctrl+Shift+R"),
        new("open_synapse", $"Synapse Airlock ({airlockPending} awaiting review)", ""),
        new("open_search", "Hybrid Search & Debugger", "Ctrl+Shift+K"),
        new("quit", "Quit FerroMemories", "Alt+F4"),
    ];
}
