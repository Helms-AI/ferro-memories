using System.Diagnostics;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace FerroMemories.Windows;

public sealed record HarnessTranscriptSource(string HarnessId, string FilePath, string RepoSlug);

/// <summary>
/// Real FileSystemWatcher / ReadDirectoryChangesW incremental byte-offset JSONL ingestion service
/// supporting Claude Code, Codex CLI, Antigravity, OpenCode, and Cursor.
/// </summary>
public sealed class FileSystemWatcherService : IDisposable
{
    private static readonly Regex ErrorSigRegex = new(
        @"\b(E_[A-Z0-9_]+|G\d{3}|ERR_[A-Z0-9_]+|TypeError|ValueError|AssertionError)\b",
        RegexOptions.Compiled
    );

    private readonly SQLiteBrainStore _store;
    private readonly List<FileSystemWatcher> _watchers = [];
    public event Action<IngestEvent>? OnIngested;

    public FileSystemWatcherService(SQLiteBrainStore store) => _store = store;

    public static IReadOnlyList<HarnessTranscriptSource> DiscoverSessions(string? userProfile = null)
    {
        var home = userProfile ?? Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        var specs = new (string Harness, string RelDir, string Pattern)[]
        {
            ("claude", Path.Combine(".claude", "projects"), "*.jsonl"),
            ("codex", Path.Combine(".codex", "sessions"), "*.jsonl"),
            ("antigravity", Path.Combine(".gemini", "antigravity", "brain"), "transcript.jsonl"),
            ("opencode", ".opencode", "*.jsonl"),
            ("cursor", Path.Combine(".cursor", "projects"), "*.jsonl"),
        };

        var results = new List<HarnessTranscriptSource>();
        foreach (var (harness, relDir, pattern) in specs)
        {
            var dir = Path.Combine(home, relDir);
            if (!Directory.Exists(dir)) continue;
            foreach (var file in Directory.EnumerateFiles(dir, pattern, SearchOption.AllDirectories))
            {
                if (GitAndTomlPolicy.IsHardExcludedPath(file)) continue;
                results.Add(new HarnessTranscriptSource(harness, file, Path.GetFileName(Path.GetDirectoryName(file) ?? "")));
            }
        }
        return results;
    }

    public void Start()
    {
        var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        var roots = new (string Harness, string Dir)[]
        {
            ("claude", Path.Combine(home, ".claude", "projects")),
            ("codex", Path.Combine(home, ".codex", "sessions")),
            ("antigravity", Path.Combine(home, ".gemini", "antigravity", "brain")),
            ("opencode", Path.Combine(home, ".opencode")),
            ("cursor", Path.Combine(home, ".cursor", "projects")),
        };
        foreach (var (harness, dir) in roots)
        {
            if (!Directory.Exists(dir)) continue;
            var w = new FileSystemWatcher(dir, "*.jsonl")
            {
                IncludeSubdirectories = true,
                NotifyFilter = NotifyFilters.LastWrite | NotifyFilters.Size | NotifyFilters.FileName,
                EnableRaisingEvents = true,
            };
            w.Changed += (_, e) => HandleFileEvent(harness, e.FullPath);
            w.Created += (_, e) => HandleFileEvent(harness, e.FullPath);
            _watchers.Add(w);
        }
    }

    private void HandleFileEvent(string harness, string fullPath)
    {
        try
        {
            if (!File.Exists(fullPath) || GitAndTomlPolicy.IsHardExcludedPath(fullPath)) return;
            var ev = IngestIncremental(new HarnessTranscriptSource(harness, fullPath, Path.GetFileName(Path.GetDirectoryName(fullPath) ?? "")));
            if (ev.BytesRead > 0) OnIngested?.Invoke(ev);
        }
        catch { /* Fail-closed per-event isolation */ }
    }

    public IReadOnlyList<IngestEvent> SyncAll(string? userProfile = null)
    {
        var events = new List<IngestEvent>();
        foreach (var src in DiscoverSessions(userProfile))
        {
            var info = new FileInfo(src.FilePath);
            if (info.Length > _store.GetCursor(src.FilePath))
                events.Add(IngestIncremental(src));
        }
        return events;
    }

    public IngestEvent IngestIncremental(HarnessTranscriptSource source, string validCommit = "")
    {
        var sw = Stopwatch.StartNew();
        var cursor = _store.GetCursor(source.FilePath);
        var fileLen = new FileInfo(source.FilePath).Length;
        if (fileLen < cursor) cursor = 0;

        byte[] chunk;
        using (var fs = new FileStream(source.FilePath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
        {
            fs.Seek(cursor, SeekOrigin.Begin);
            var remaining = (int)Math.Max(0, fs.Length - cursor);
            chunk = new byte[remaining];
            _ = fs.Read(chunk, 0, remaining);
        }
        var newOffset = cursor + chunk.Length;
        var linesRead = 0;
        var episodes = 0;
        var noise = 0;
        var dupes = 0;
        var seenFailures = new HashSet<string>(StringComparer.Ordinal);

        foreach (var rawLine in Encoding.UTF8.GetString(chunk).Split('\n'))
        {
            var line = rawLine.Trim();
            if (line.Length == 0) continue;
            linesRead++;
            JsonDocument? doc = null;
            try { doc = JsonDocument.Parse(line); } catch { continue; }
            using (doc)
            {
                var root = doc.RootElement;
                if (root.ValueKind != JsonValueKind.Object) continue;
                var text = ExtractText(root);
                if (string.IsNullOrEmpty(text)) continue;
                var textLines = text.Split('\n');
                string compact;
                if (textLines.Length > 25)
                {
                    noise += textLines.Length - 25;
                    compact = string.Join('\n', textLines.Take(10));
                }
                else
                {
                    compact = text;
                }
                var redacted = RedactorChain.Redact(compact).Text;
                var errMatch = ErrorSigRegex.Match(redacted);
                var errSig = errMatch.Success ? errMatch.Groups[1].Value : "";
                int? exitCode = TryGetInt(root, "exit_code") ?? TryGetInt(root, "exitCode") ?? TryGetInt(root, "returncode");
                var cited = TryGetString(root, "file_path") ?? TryGetString(root, "path") ?? "";
                if (GitAndTomlPolicy.IsHardExcludedPath(cited)) cited = "";
                // The transcript does not supply a trusted check receipt.

                if (exitCode is not null && exitCode != 0)
                {
                    var key = $"{errSig}|{cited}";
                    if (!seenFailures.Add(key)) dupes++;
                }

                var epId = "ep_" + ShortHash($"{source.FilePath}:{cursor}:{linesRead}");
                var title = redacted.Split('\n')[0];
                if (title.Length > 120) title = title[..120];
                _store.AppendEpisode(new EpisodicTurn(epId, source.HarnessId, source.RepoSlug, title, redacted[..Math.Min(2000, redacted.Length)], false, errSig, cited, newOffset, SQLiteBrainStore.UnixNow()));
                episodes++;
            }
        }

        _store.SetCursor(source.FilePath, newOffset, source.HarnessId, source.RepoSlug);
        sw.Stop();
        var ev = new IngestEvent("ing_" + ShortHash($"{source.FilePath}:{newOffset}:{sw.ElapsedTicks}"), source.HarnessId, source.FilePath, source.RepoSlug, linesRead, chunk.Length, episodes, 0, noise, dupes, newOffset, sw.Elapsed.TotalMilliseconds, SQLiteBrainStore.UnixNow());
        if (chunk.Length > 0) _store.RecordIngestEvent(ev);
        return ev;
    }

    private static string ExtractText(JsonElement obj)
    {
        var sb = new StringBuilder();
        foreach (var k in new[] { "text", "content", "message", "output", "stdout", "stderr", "error", "command", "summary" })
        {
            if (obj.TryGetProperty(k, out var el) && el.ValueKind == JsonValueKind.String)
                sb.AppendLine(el.GetString());
        }
        return sb.ToString().Trim();
    }

    private static int? TryGetInt(JsonElement obj, string key) =>
        obj.TryGetProperty(key, out var el) && el.ValueKind == JsonValueKind.Number && el.TryGetInt32(out var v) ? v : null;

    private static string? TryGetString(JsonElement obj, string key) =>
        obj.TryGetProperty(key, out var el) && el.ValueKind == JsonValueKind.String ? el.GetString() : null;

    private static string ShortHash(string s) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(s)))[..12].ToLowerInvariant();

    public void Dispose()
    {
        foreach (var w in _watchers) { w.EnableRaisingEvents = false; w.Dispose(); }
        _watchers.Clear();
    }
}
