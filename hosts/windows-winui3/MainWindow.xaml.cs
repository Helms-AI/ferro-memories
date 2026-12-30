using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.UI;

namespace FerroMemories.Windows;

/// <summary>
/// Full 8-screen WinUI 3 desktop host backed directly by SQLiteBrainStore (zero fake/seeded data).
/// </summary>
public sealed partial class MainWindow : Window
{
    private readonly SQLiteBrainStore _store;
    private readonly FileSystemWatcherService _watcher;
    private readonly KnowledgeGraph3DCanvas _graph = new();
    private readonly TrayBrainHudHost _tray = new();
    private readonly FerroCoreBridge _core = new();

    private string _activeScreen = "brain_overview";
    private string _activeTheme = "ferro";
    private string _activeLens = "auto";

    public MainWindow()
    {
        InitializeComponent();
        _store = new SQLiteBrainStore();
        _watcher = new FileSystemWatcherService(_store);
        _watcher.OnIngested += _ => DispatcherQueue.TryEnqueue(RenderActiveScreen);
        _watcher.Start();
        ApplyTheme(_activeTheme);
        RenderActiveScreen();
        Closed += (_, _) =>
        {
            _watcher.Dispose();
            _tray.Dispose();
            _core.Dispose();
            _store.Dispose();
        };
    }

    private void OnNavClicked(object sender, RoutedEventArgs e)
    {
        if (sender is Button btn && btn.Tag is string screenId)
        {
            _activeScreen = screenId;
            RenderActiveScreen();
        }
    }

    private void OnSyncClicked(object sender, RoutedEventArgs e)
    {
        _ = _watcher.SyncAll();
        RenderActiveScreen();
    }

    private void ApplyTheme(string themeId)
    {
        var p = FerroCoreBridge.ResolveTheme(themeId);
        _activeTheme = p.Id;
        _graph.IsDark = p.IsDark;
        RootShell.Background = BrushFromHex(p.BgCanvas);
        SetBrush("FerroBgCanvas", p.BgCanvas);
        SetBrush("FerroBgSurface", p.BgSurface);
        SetBrush("FerroBgElevated", p.BgElevated);
        SetBrush("FerroBorderSubtle", p.BorderSubtle);
        SetBrush("FerroBorderStrong", p.BorderStrong);
        SetBrush("FerroTextPrimary", p.TextPrimary);
        SetBrush("FerroTextSecondary", p.TextSecondary);
        SetBrush("FerroTextMuted", p.TextMuted);
        SetBrush("FerroAccent", p.Accent);
        SetBrush("FerroAccentFg", p.AccentFg);
        SetBrush("FerroSuccess", p.Success);
    }

    private void SetBrush(string key, string hex)
    {
        if (RootShell.Resources.TryGetValue(key, out var obj) && obj is SolidColorBrush brush)
            brush.Color = ColorFromHex(hex);
    }

    private static SolidColorBrush BrushFromHex(string hex) => new(ColorFromHex(hex));

    private static Color ColorFromHex(string hex)
    {
        var h = hex.TrimStart('#');
        return Color.FromArgb(255,
            Convert.ToByte(h[0..2], 16),
            Convert.ToByte(h[2..4], 16),
            Convert.ToByte(h[4..6], 16));
    }

    private Border MakeCard(string title, string body)
    {
        var stack = new StackPanel { Spacing = 4 };
        stack.Children.Add(new TextBlock { Text = title, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, FontSize = 14 });
        stack.Children.Add(new TextBlock { Text = body, TextWrapping = TextWrapping.Wrap, Opacity = 0.78, FontSize = 12.5 });
        return new Border
        {
            Padding = new Thickness(14),
            CornerRadius = new CornerRadius(6),
            BorderThickness = new Thickness(1),
            Child = stack,
        };
    }

    private void RenderActiveScreen()
    {
        SurfaceContainer.Children.Clear();
        var counts = _store.GetCounts();
        BrainStatusText.Text = counts.AtomsCount == 0 ? "Brain Empty" : $"{counts.AtomsCount} atoms";
        _tray.ActiveLens = _activeLens;
        _tray.AirlockPending = counts.AirlockPending;
        _tray.AtomsCount = counts.AtomsCount;

        switch (_activeScreen)
        {
            case "brain_overview":
                SurfaceContainer.Children.Add(MakeCard("Brain Overview", $"Atoms: {counts.AtomsCount}  |  Episodes: {counts.EpisodesCount}  |  Airlock Pending: {counts.AirlockPending}  |  Redactions Applied: {counts.RedactionsApplied}"));
                var atoms = _store.ListAtoms();
                if (atoms.Count == 0)
                {
                    SurfaceContainer.Children.Add(MakeCard("No memories recorded yet", "Run `ferro-memories sync` or click Run Sync to ingest harness transcripts incrementally."));
                }
                else
                {
                    foreach (var a in atoms.Take(20))
                        SurfaceContainer.Children.Add(MakeCard($"{a.Kind}: {a.Title}", $"{a.Summary}\nVault: {a.VaultId} · Ring {(int)a.Ring} · {a.FreshnessLabel}"));
                }
                break;

            case "knowledge_graph":
                var topoBar = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
                var canvas = new Canvas { Width = 960, Height = 460 };
                foreach (var topo in Enum.GetValues<GraphTopology>())
                {
                    var btn = new Button { Content = topo.ToString() };
                    btn.Click += (_, _) => { _graph.Topology = topo; _graph.Render(canvas, _store.ListAtoms(), _store.ListEdges(), 960, 460); };
                    topoBar.Children.Add(btn);
                }
                SurfaceContainer.Children.Add(topoBar);
                _graph.Render(canvas, _store.ListAtoms(), _store.ListEdges(), 960, 460);
                SurfaceContainer.Children.Add(canvas);
                break;

            case "search_debugger":
                var searchBox = new TextBox { PlaceholderText = "Search memories…", Width = 420 };
                var searchBtn = new Button { Content = "Run Hybrid Search" };
                var resultsPanel = new StackPanel { Spacing = 8 };
                searchBtn.Click += (_, _) =>
                {
                    resultsPanel.Children.Clear();
                    var res = _store.HybridSearch(searchBox.Text, lens: _activeLens, budgetTokens: 600);
                    resultsPanel.Children.Add(MakeCard("Search Telemetry", $"Used {res.UsedTokens} / {res.BudgetTokens} tok · {res.LatencyMs:F2} ms · Truncated: {res.TruncatedCards}"));
                    foreach (var h in res.Hits)
                        resultsPanel.Children.Add(MakeCard(h.Atom.Title, $"{h.Atom.Summary}\nBM25={h.Scores.Bm25:F2} Vec={h.Scores.Vector:F2} Graph={h.Scores.Graph:F2} Fresh={h.Scores.Freshness:F2} Trust={h.Scores.Trust:F2}"));
                };
                var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
                row.Children.Add(searchBox);
                row.Children.Add(searchBtn);
                SurfaceContainer.Children.Add(row);
                SurfaceContainer.Children.Add(resultsPanel);
                break;

            case "brain_activity_sleep":
                SurfaceContainer.Children.Add(MakeCard("Ingestion & REM Sleep", $"Episodes tracked: {counts.EpisodesCount} · Redactions applied: {counts.RedactionsApplied}"));
                break;

            case "synapse_mesh":
                var entries = _store.ListAirlock();
                if (entries.Count == 0)
                {
                    SurfaceContainer.Children.Add(MakeCard("Airlock Empty", "Ring 0 is protected (E_RING_VIOLATION). Raw embedding vectors are never transmitted."));
                }
                else
                {
                    foreach (var item in entries)
                    {
                        var panel = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
                        var approve = new Button { Content = "Approve" };
                        approve.Click += (_, _) => { _store.SetAirlockApproved(item.AtomHash, true); RenderActiveScreen(); };
                        var drop = new Button { Content = "Drop" };
                        drop.Click += (_, _) => { _store.DeleteAirlock(item.AtomHash); RenderActiveScreen(); };
                        panel.Children.Add(approve);
                        panel.Children.Add(drop);
                        SurfaceContainer.Children.Add(MakeCard(item.AtomHash[..Math.Min(18, item.AtomHash.Length)], item.Approved ? "Approved" : "Pending Review"));
                        SurfaceContainer.Children.Add(panel);
                    }
                }
                break;

            case "vaults_routing":
                SurfaceContainer.Children.Add(MakeCard("Hard Security Floor", "On · Protected — .env*, *.pem, *.key, .netrc, .aws/credentials, .kube/config, Rulebook projections blocked."));
                var idBox = new TextBox { PlaceholderText = "Rule id…", Width = 140 };
                var globBox = new TextBox { PlaceholderText = "Path glob…", Width = 180 };
                var vaultBox = new TextBox { PlaceholderText = "Vault id…", Width = 140 };
                var addBtn = new Button { Content = "Add Rule" };
                addBtn.Click += (_, _) =>
                {
                    if (string.IsNullOrWhiteSpace(idBox.Text)) return;
                    var list = _store.ListRouteRules();
                    list.Add(new RouteRule(idBox.Text.Trim(), "", "", globBox.Text.Trim(), "", "", string.IsNullOrWhiteSpace(vaultBox.Text) ? "personal" : vaultBox.Text.Trim(), TrustRing.Ring1Personal, 90, AirlockMode.DailyReview, false));
                    _store.SaveRouteRules(list);
                    RenderActiveScreen();
                };
                var form = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
                form.Children.Add(idBox);
                form.Children.Add(globBox);
                form.Children.Add(vaultBox);
                form.Children.Add(addBtn);
                SurfaceContainer.Children.Add(form);
                foreach (var r in _store.ListRouteRules())
                {
                    var delBtn = new Button { Content = $"Delete {r.Id}" };
                    delBtn.Click += (_, _) => { _store.SaveRouteRules(_store.ListRouteRules().Where(x => x.Id != r.Id).ToList()); RenderActiveScreen(); };
                    SurfaceContainer.Children.Add(MakeCard(r.Id, $"glob={(string.IsNullOrEmpty(r.PathGlob) ? "*" : r.PathGlob)} -> vault={r.VaultId} (Ring {(int)r.Ring})"));
                    SurfaceContainer.Children.Add(delBtn);
                }
                break;

            case "harness_embedder":
                var sessions = FileSystemWatcherService.DiscoverSessions();
                SurfaceContainer.Children.Add(MakeCard("Detected Transcripts", $"{sessions.Count} JSONL session file(s) discovered locally."));
                break;

            default:
                var themeRow = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
                foreach (var th in FerroCoreBridge.OfficialThemes)
                {
                    var tb = new Button { Content = th.Name };
                    tb.Click += (_, _) => { ApplyTheme(th.Id); RenderActiveScreen(); };
                    themeRow.Children.Add(tb);
                }
                SurfaceContainer.Children.Add(MakeCard("Theme (@ferro/theme@1)", $"Active: {_activeTheme}"));
                SurfaceContainer.Children.Add(themeRow);
                SurfaceContainer.Children.Add(MakeCard("Database Path", _store.DatabasePath));
                break;
        }
    }
}
