using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Microsoft.Data.Sqlite;

namespace FerroMemories.Windows;

public enum AtomKind
{
    Decision,
    Gotcha,
    FixPlaybook,
    Architecture,
    Preference,
    OpenThread
}

public enum TrustRing
{
    Ring0Subconscious = 0,
    Ring1Personal = 1,
    Ring2Team = 2,
    Ring3Ecosystem = 3
}

public enum FreshnessState
{
    Fresh,
    Aged,
    Drifted,
    Orphaned
}

public enum TrustTier
{
    SelfAuthored,
    Codeowners,
    Corroborated,
    SinglePeer,
    ExternalPack
}

public sealed record RedactionResult(string Text, int Count);

public sealed record MemoryAtom(
    string Id,
    string ContentHash,
    AtomKind Kind,
    string Title,
    string Summary,
    string Body,
    string VaultId,
    TrustRing Ring,
    string HarnessId,
    string RepoSlug,
    string ValidAsOfCommit,
    IReadOnlyList<string> CitedPaths,
    string ErrorSig,
    double Confidence,
    double SynapticWeight,
    int RecallCount,
    bool Pinned,
    int CorroborationCount,
    TrustTier TrustTier,
    string? SupersededBy,
    FreshnessState Freshness,
    int DriftedFileCount,
    double CreatedAt,
    double LastRecalledAt
)
{
    public string FreshnessLabel => Freshness == FreshnessState.Drifted
        ? $"drifted({Math.Max(1, DriftedFileCount)})"
        : Freshness.ToString().ToLowerInvariant();

    public int CardTokens
    {
        get
        {
            var cited = string.Join(" ", CitedPaths);
            return 14 + SQLiteBrainStore.EstimateTokens(Title)
                      + SQLiteBrainStore.EstimateTokens(Summary)
                      + SQLiteBrainStore.EstimateTokens(cited);
        }
    }
}

public sealed record GraphEdge(string Id, string FromId, string ToId, string Relation, double Weight, double CreatedAt);

public sealed record EpisodicTurn(
    string Id,
    string HarnessId,
    string RepoSlug,
    string Title,
    string RawOutput,
    bool VerifiedFix,
    string ErrorSig,
    string CitedPath,
    long ByteOffset,
    double Timestamp
);

public sealed record IngestEvent(
    string Id,
    string HarnessId,
    string SourcePath,
    string RepoSlug,
    int LinesRead,
    long BytesRead,
    int EpisodesCount,
    int FixesPromoted,
    int NoiseStripped,
    int DuplicatesFolded,
    long ByteOffset,
    double LatencyMs,
    double Timestamp
);

public sealed record DeadLetterRecord(string Id, string Reason, string AtomId, string Detail, double Timestamp);

public sealed record AirlockEntry(string AtomHash, string PayloadJson, bool Approved, double CreatedAt);

public sealed record BrainCounts(
    int AtomsCount,
    int EdgesCount,
    int EpisodesCount,
    int AirlockPending,
    int DeadLettersCount,
    int RedactionsApplied
);

public sealed record ScoreBreakdown(double Bm25, double Vector, double Graph, double Freshness, double Trust, double Rrf);

public sealed record SearchHit(MemoryAtom Atom, ScoreBreakdown Scores, int CardTokens, string Freshness, string SourceAttribution);

public sealed record SearchResponse(
    int SchemaVersion,
    string ContractId,
    string Query,
    string Lens,
    int BudgetTokens,
    int UsedTokens,
    int TruncatedCards,
    int OmittedCount,
    double LatencyMs,
    IReadOnlyList<SearchHit> Hits
);

/// <summary>
/// Expanded fail-closed secret redactor (Hard Security Floor). Cannot be disabled.
/// </summary>
public static partial class RedactorChain
{
    private static readonly (Regex Pattern, string Replacement)[] Rules =
    [
        (new Regex(@"-----BEGIN [A-Z0-9 ]+-----.*?-----END [A-Z0-9 ]+-----", RegexOptions.Singleline | RegexOptions.Compiled), "[REDACTED:PEM_KEY]"),
        (new Regex(@"(""private_key""\s*:\s*)""(?!\[REDACTED:GCP_KEY\])[^""]+""", RegexOptions.Compiled), "$1\"[REDACTED:GCP_KEY]\""),
        (new Regex(@"((?:postgres|postgresql|mysql|mongodb\+srv|mongodb|redis)://)(?!\[REDACTED:DB_CREDS\]@)[^\s""'@]+@", RegexOptions.Compiled), "$1[REDACTED:DB_CREDS]@"),
        (new Regex(@"\b(?:AKIA|ASIA)[A-Z0-9]{8,}\b", RegexOptions.Compiled), "[REDACTED:AWS_KEY]"),
        (new Regex(@"(aws_secret_access_key\s*[:=]\s*['""]?)(?!\[REDACTED:)[A-Za-z0-9/+=]{20,}(['""]?)", RegexOptions.IgnoreCase | RegexOptions.Compiled), "$1[REDACTED:AWS_SECRET]$2"),
        (new Regex(@"\b(?:github_pat_[A-Za-z0-9_]{12,}|gh[po]_[A-Za-z0-9]{12,})\b", RegexOptions.Compiled), "[REDACTED:GH_TOKEN]"),
        (new Regex(@"\b(?:sk_live_|rk_live_)[A-Za-z0-9]{8,}\b", RegexOptions.Compiled), "[REDACTED:STRIPE_KEY]"),
        (new Regex(@"\bwhsec_[A-Za-z0-9]{8,}\b", RegexOptions.Compiled), "[REDACTED:STRIPE_WEBHOOK]"),
        (new Regex(@"\bxox[baprs]-[A-Za-z0-9\-]{8,}\b", RegexOptions.Compiled), "[REDACTED:SLACK_TOKEN]"),
        (new Regex(@"\bsk-(?:ant-)?[A-Za-z0-9\-_]{8,}\b", RegexOptions.Compiled), "[REDACTED:API_KEY]"),
        (new Regex(@"\beyJ[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]*\b", RegexOptions.Compiled), "[REDACTED:JWT]"),
        (new Regex(@"(Bearer\s+)(?!\[REDACTED:TOKEN\])[A-Za-z0-9._\-+/=]{8,}", RegexOptions.Compiled), "$1[REDACTED:TOKEN]"),
        (new Regex(@"(\bmachine\s+\S+.*?\bpassword\s+)(?!\[REDACTED:NETRC_PASS\])\S+", RegexOptions.IgnoreCase | RegexOptions.Singleline | RegexOptions.Compiled), "$1[REDACTED:NETRC_PASS]"),
    ];

    private static readonly Regex HighEntropyAssign = new(
        @"\b(token|secret|password|api_key|apikey|access_key)\s*([:=])\s*(['""]?)([A-Za-z0-9+/=_\-]{18,})(\3)",
        RegexOptions.IgnoreCase | RegexOptions.Compiled
    );

    public static RedactionResult Redact(string input)
    {
        if (string.IsNullOrEmpty(input)) return new RedactionResult("", 0);
        var current = input;
        var count = 0;
        foreach (var (pat, repl) in Rules)
        {
            var matches = pat.Matches(current);
            if (matches.Count > 0)
            {
                count += matches.Count;
                current = pat.Replace(current, repl);
            }
        }
        current = HighEntropyAssign.Replace(current, m =>
        {
            var val = m.Groups[4].Value;
            if (val.StartsWith("[REDACTED:", StringComparison.Ordinal) || ShannonEntropy(val) < 3.5)
                return m.Value;
            count++;
            return $"{m.Groups[1].Value}{m.Groups[2].Value}{m.Groups[3].Value}[REDACTED:HIGH_ENTROPY]{m.Groups[5].Value}";
        });
        return new RedactionResult(current, count);
    }

    public static bool HasSecretPattern(string input) => Redact(input).Count > 0;

    private static double ShannonEntropy(string value)
    {
        if (value.Length == 0) return 0.0;
        var freq = new Dictionary<char, int>();
        foreach (var ch in value) freq[ch] = freq.GetValueOrDefault(ch) + 1;
        var len = (double)value.Length;
        return -freq.Values.Sum(c => (c / len) * Math.Log2(c / len));
    }
}

/// <summary>
/// ACID multi-process SQLite WAL + FTS5 store matching macOS and Linux schemas column-for-column.
/// Zero seeded/demo data by default.
/// </summary>
public sealed class SQLiteBrainStore : IDisposable
{
    public const string ContractId = "@ferro/memories@1";
    public const string Version = "0.1.0";

    private readonly SqliteConnection _conn;
    private readonly object _gate = new();
    private readonly Dictionary<string, float[]> _vecCache = new(StringComparer.Ordinal);

    public string DatabasePath { get; }

    public static string DefaultDatabasePath()
    {
        var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        return Path.Combine(home, ".ferro-memories", "brain.db");
    }

    public SQLiteBrainStore(string? databasePath = null)
    {
        DatabasePath = databasePath ?? DefaultDatabasePath();
        if (!string.Equals(DatabasePath, ":memory:", StringComparison.Ordinal))
        {
            var dir = Path.GetDirectoryName(DatabasePath);
            if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
        }

        _conn = new SqliteConnection($"Data Source={DatabasePath};Cache=Shared");
        _conn.Open();
        ExecuteNonQuery("PRAGMA busy_timeout = 5000;");
        ExecuteNonQuery("PRAGMA foreign_keys = ON;");
        if (!string.Equals(DatabasePath, ":memory:", StringComparison.Ordinal))
        {
            ExecuteNonQuery("PRAGMA journal_mode = WAL;");
            ExecuteNonQuery("PRAGMA synchronous = NORMAL;");
        }
        Migrate();
    }

    private void ExecuteNonQuery(string sql)
    {
        using var cmd = _conn.CreateCommand();
        cmd.CommandText = sql;
        cmd.ExecuteNonQuery();
    }

    private void Migrate()
    {
        var now = UnixNow();
        ExecuteNonQuery($"""
            CREATE TABLE IF NOT EXISTS schema_migrations (
                version INTEGER PRIMARY KEY,
                applied_at REAL NOT NULL
            );
            CREATE TABLE IF NOT EXISTS atoms (
                id TEXT PRIMARY KEY,
                content_hash TEXT NOT NULL,
                kind TEXT NOT NULL,
                title TEXT NOT NULL,
                summary TEXT NOT NULL,
                body TEXT NOT NULL,
                vault_id TEXT NOT NULL,
                ring INTEGER NOT NULL,
                harness_id TEXT NOT NULL,
                repo_slug TEXT NOT NULL,
                valid_as_of_commit TEXT NOT NULL,
                cited_paths_json TEXT NOT NULL,
                error_sig TEXT NOT NULL,
                confidence REAL NOT NULL,
                synaptic_weight REAL NOT NULL,
                recall_count INTEGER NOT NULL,
                pinned INTEGER NOT NULL,
                corroboration_count INTEGER NOT NULL,
                trust_tier TEXT NOT NULL,
                superseded_by TEXT,
                freshness TEXT NOT NULL,
                drifted_file_count INTEGER NOT NULL,
                created_at REAL NOT NULL,
                last_recalled_at REAL NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_atoms_vault ON atoms(vault_id);
            CREATE INDEX IF NOT EXISTS idx_atoms_repo ON atoms(repo_slug);
            CREATE INDEX IF NOT EXISTS idx_atoms_hash ON atoms(content_hash);
            CREATE INDEX IF NOT EXISTS idx_atoms_freshness ON atoms(freshness);

            CREATE VIRTUAL TABLE IF NOT EXISTS atoms_fts USING fts5(
                id UNINDEXED,
                title,
                summary,
                body,
                error_sig,
                cited_paths,
                tokenize = "unicode61 tokenchars '_.-/'"
            );

            CREATE TABLE IF NOT EXISTS atom_vectors (
                atom_id TEXT NOT NULL,
                embedder_id TEXT NOT NULL,
                dims INTEGER NOT NULL,
                quantization TEXT NOT NULL,
                blob BLOB NOT NULL,
                scale REAL NOT NULL,
                updated_at REAL NOT NULL,
                PRIMARY KEY (atom_id, embedder_id),
                FOREIGN KEY (atom_id) REFERENCES atoms(id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS graph_edges (
                id TEXT PRIMARY KEY,
                from_id TEXT NOT NULL,
                to_id TEXT NOT NULL,
                relation TEXT NOT NULL,
                weight REAL NOT NULL,
                created_at REAL NOT NULL,
                UNIQUE(from_id, to_id, relation)
            );
            CREATE INDEX IF NOT EXISTS idx_edges_from ON graph_edges(from_id);
            CREATE INDEX IF NOT EXISTS idx_edges_to ON graph_edges(to_id);

            CREATE TABLE IF NOT EXISTS episodes (
                id TEXT PRIMARY KEY,
                harness_id TEXT NOT NULL,
                repo_slug TEXT NOT NULL,
                title TEXT NOT NULL,
                raw_output TEXT NOT NULL,
                verified_fix INTEGER NOT NULL,
                error_sig TEXT NOT NULL,
                cited_path TEXT NOT NULL,
                byte_offset INTEGER NOT NULL,
                timestamp REAL NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_episodes_ts ON episodes(timestamp DESC);

            CREATE TABLE IF NOT EXISTS ingest_events (
                id TEXT PRIMARY KEY,
                harness_id TEXT NOT NULL,
                source_path TEXT NOT NULL,
                repo_slug TEXT NOT NULL,
                lines_read INTEGER NOT NULL,
                bytes_read INTEGER NOT NULL,
                episodes_count INTEGER NOT NULL,
                fixes_promoted INTEGER NOT NULL,
                noise_stripped INTEGER NOT NULL,
                duplicates_folded INTEGER NOT NULL,
                byte_offset INTEGER NOT NULL,
                latency_ms REAL NOT NULL,
                timestamp REAL NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_ingest_ts ON ingest_events(timestamp DESC);

            CREATE TABLE IF NOT EXISTS jsonl_cursors (
                path TEXT PRIMARY KEY,
                byte_offset INTEGER NOT NULL,
                harness_id TEXT NOT NULL,
                repo_slug TEXT NOT NULL,
                updated_at REAL NOT NULL
            );

            CREATE TABLE IF NOT EXISTS airlock_envelopes (
                atom_hash TEXT PRIMARY KEY,
                payload_json TEXT NOT NULL,
                approved INTEGER NOT NULL,
                created_at REAL NOT NULL
            );

            CREATE TABLE IF NOT EXISTS dead_letters (
                id TEXT PRIMARY KEY,
                reason TEXT NOT NULL,
                atom_id TEXT NOT NULL,
                detail TEXT NOT NULL,
                timestamp REAL NOT NULL
            );

            CREATE TABLE IF NOT EXISTS route_rules (
                id TEXT PRIMARY KEY,
                sort_order INTEGER NOT NULL,
                rule_json TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS repo_policies (
                repo_match TEXT PRIMARY KEY,
                policy_json TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS peers (
                id TEXT PRIMARY KEY,
                peer_json TEXT NOT NULL,
                updated_at REAL NOT NULL
            );

            CREATE TABLE IF NOT EXISTS kv_meta (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL,
                updated_at REAL NOT NULL
            );

            INSERT OR IGNORE INTO schema_migrations(version, applied_at) VALUES (1, {now});
            """);
    }

    public static int EstimateTokens(string text) => string.IsNullOrEmpty(text) ? 0 : (text.Length + 3) / 4;

    public static double UnixNow() => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0;

    public static string ComputeContentHash(AtomKind kind, string title, string summary)
    {
        var raw = Encoding.UTF8.GetBytes($"{kind}|{title}|{summary}");
        return "sha256:" + Convert.ToHexString(SHA256.HashData(raw)).ToLowerInvariant();
    }

    public MemoryAtom Remember(MemoryAtom atom)
    {
        foreach (var cp in atom.CitedPaths)
        {
            if (GitAndTomlPolicy.IsHardExcludedPath(cp))
            {
                PushDeadLetter("E_SECRET_PATH_EXCLUDED", atom.Id, $"Blocked excluded path: {cp}");
                throw new InvalidOperationException("E_SECRET_PATH_EXCLUDED");
            }
        }

        var rt = RedactorChain.Redact(atom.Title);
        var rs = RedactorChain.Redact(atom.Summary);
        var rb = RedactorChain.Redact(atom.Body);
        var re = RedactorChain.Redact(atom.ErrorSig);
        var totalRed = rt.Count + rs.Count + rb.Count + re.Count;
        if (totalRed > 0) IncrementMetaInt("redactions_applied", totalRed);

        var clean = atom with
        {
            ContentHash = ComputeContentHash(atom.Kind, rt.Text, rs.Text),
            Title = rt.Text,
            Summary = rs.Text,
            Body = rb.Text,
            ErrorSig = re.Text,
        };

        lock (_gate)
        {
            using var tx = _conn.BeginTransaction();
            using var cmd = _conn.CreateCommand();
            cmd.Transaction = tx;
            cmd.CommandText = """
                INSERT INTO atoms (
                    id, content_hash, kind, title, summary, body, vault_id, ring,
                    harness_id, repo_slug, valid_as_of_commit, cited_paths_json, error_sig,
                    confidence, synaptic_weight, recall_count, pinned, corroboration_count,
                    trust_tier, superseded_by, freshness, drifted_file_count, created_at, last_recalled_at
                ) VALUES (
                    $id, $hash, $kind, $title, $summary, $body, $vault, $ring,
                    $harness, $repo, $commit, $cited, $err,
                    $conf, $weight, $recall, $pinned, $corrob,
                    $trust, $sup, $fresh, $drifted, $created, $last
                )
                ON CONFLICT(id) DO UPDATE SET
                    content_hash=excluded.content_hash, kind=excluded.kind, title=excluded.title,
                    summary=excluded.summary, body=excluded.body, vault_id=excluded.vault_id,
                    ring=excluded.ring, harness_id=excluded.harness_id, repo_slug=excluded.repo_slug,
                    valid_as_of_commit=excluded.valid_as_of_commit, cited_paths_json=excluded.cited_paths_json,
                    error_sig=excluded.error_sig, confidence=excluded.confidence,
                    synaptic_weight=excluded.synaptic_weight, recall_count=excluded.recall_count,
                    pinned=excluded.pinned, corroboration_count=excluded.corroboration_count,
                    trust_tier=excluded.trust_tier, superseded_by=excluded.superseded_by,
                    freshness=excluded.freshness, drifted_file_count=excluded.drifted_file_count,
                    created_at=excluded.created_at, last_recalled_at=excluded.last_recalled_at;
                """;
            cmd.Parameters.AddWithValue("$id", clean.Id);
            cmd.Parameters.AddWithValue("$hash", clean.ContentHash);
            cmd.Parameters.AddWithValue("$kind", clean.Kind.ToString());
            cmd.Parameters.AddWithValue("$title", clean.Title);
            cmd.Parameters.AddWithValue("$summary", clean.Summary);
            cmd.Parameters.AddWithValue("$body", clean.Body);
            cmd.Parameters.AddWithValue("$vault", clean.VaultId);
            cmd.Parameters.AddWithValue("$ring", (int)clean.Ring);
            cmd.Parameters.AddWithValue("$harness", clean.HarnessId);
            cmd.Parameters.AddWithValue("$repo", clean.RepoSlug);
            cmd.Parameters.AddWithValue("$commit", clean.ValidAsOfCommit);
            cmd.Parameters.AddWithValue("$cited", JsonSerializer.Serialize(clean.CitedPaths));
            cmd.Parameters.AddWithValue("$err", clean.ErrorSig);
            cmd.Parameters.AddWithValue("$conf", clean.Confidence);
            cmd.Parameters.AddWithValue("$weight", clean.SynapticWeight);
            cmd.Parameters.AddWithValue("$recall", clean.RecallCount);
            cmd.Parameters.AddWithValue("$pinned", clean.Pinned ? 1 : 0);
            cmd.Parameters.AddWithValue("$corrob", clean.CorroborationCount);
            cmd.Parameters.AddWithValue("$trust", clean.TrustTier.ToString().ToLowerInvariant());
            cmd.Parameters.AddWithValue("$sup", (object?)clean.SupersededBy ?? DBNull.Value);
            cmd.Parameters.AddWithValue("$fresh", clean.Freshness.ToString().ToLowerInvariant());
            cmd.Parameters.AddWithValue("$drifted", clean.DriftedFileCount);
            cmd.Parameters.AddWithValue("$created", clean.CreatedAt);
            cmd.Parameters.AddWithValue("$last", clean.LastRecalledAt);
            cmd.ExecuteNonQuery();

            using var delFts = _conn.CreateCommand();
            delFts.Transaction = tx;
            delFts.CommandText = "DELETE FROM atoms_fts WHERE id = $id;";
            delFts.Parameters.AddWithValue("$id", clean.Id);
            delFts.ExecuteNonQuery();

            using var insFts = _conn.CreateCommand();
            insFts.Transaction = tx;
            insFts.CommandText = "INSERT INTO atoms_fts (id, title, summary, body, error_sig, cited_paths) VALUES ($id, $t, $s, $b, $e, $c);";
            insFts.Parameters.AddWithValue("$id", clean.Id);
            insFts.Parameters.AddWithValue("$t", clean.Title);
            insFts.Parameters.AddWithValue("$s", clean.Summary);
            insFts.Parameters.AddWithValue("$b", clean.Body);
            insFts.Parameters.AddWithValue("$e", clean.ErrorSig);
            insFts.Parameters.AddWithValue("$c", string.Join(" ", clean.CitedPaths));
            insFts.ExecuteNonQuery();

            tx.Commit();
            _vecCache[clean.Id] = EmbedNgram($"{clean.Title} {clean.Summary} {clean.ErrorSig} {string.Join(" ", clean.CitedPaths)}");
        }
        return clean;
    }

    public List<MemoryAtom> ListAtoms()
    {
        var outList = new List<MemoryAtom>();
        lock (_gate)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = "SELECT * FROM atoms ORDER BY created_at DESC;";
            using var r = cmd.ExecuteReader();
            while (r.Read()) outList.Add(ReadAtom(r));
        }
        return outList;
    }

    public MemoryAtom? GetAtom(string id)
    {
        lock (_gate)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = "SELECT * FROM atoms WHERE id = $id;";
            cmd.Parameters.AddWithValue("$id", id);
            using var r = cmd.ExecuteReader();
            return r.Read() ? ReadAtom(r) : null;
        }
    }

    public bool DeleteAtom(string id)
    {
        lock (_gate)
        {
            using var tx = _conn.BeginTransaction();
            using var cmd = _conn.CreateCommand();
            cmd.Transaction = tx;
            cmd.CommandText = "DELETE FROM atoms WHERE id = $id;";
            cmd.Parameters.AddWithValue("$id", id);
            var n = cmd.ExecuteNonQuery();
            using var fts = _conn.CreateCommand();
            fts.Transaction = tx;
            fts.CommandText = "DELETE FROM atoms_fts WHERE id = $id;";
            fts.Parameters.AddWithValue("$id", id);
            fts.ExecuteNonQuery();
            tx.Commit();
            _vecCache.Remove(id);
            return n > 0;
        }
    }

    public MemoryAtom? SetPinned(string id, bool pinned)
    {
        lock (_gate)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = "UPDATE atoms SET pinned = $p WHERE id = $id;";
            cmd.Parameters.AddWithValue("$p", pinned ? 1 : 0);
            cmd.Parameters.AddWithValue("$id", id);
            if (cmd.ExecuteNonQuery() == 0) return null;
        }
        return GetAtom(id);
    }

    public MemoryAtom Supersede(string oldId, MemoryAtom newer)
    {
        var saved = Remember(newer);
        lock (_gate)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = "UPDATE atoms SET superseded_by = $sup, freshness = 'orphaned' WHERE id = $id;";
            cmd.Parameters.AddWithValue("$sup", saved.Id);
            cmd.Parameters.AddWithValue("$id", oldId);
            cmd.ExecuteNonQuery();
        }
        UpsertEdge(new GraphEdge($"edge_{saved.Id}_sup_{oldId}", saved.Id, oldId, "supersedes", 1.0, UnixNow()));
        return saved;
    }

    public void UpdateFreshness(string id, FreshnessState state, int driftedCount)
    {
        lock (_gate)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = "UPDATE atoms SET freshness = $f, drifted_file_count = $d WHERE id = $id;";
            cmd.Parameters.AddWithValue("$f", state.ToString().ToLowerInvariant());
            cmd.Parameters.AddWithValue("$d", driftedCount);
            cmd.Parameters.AddWithValue("$id", id);
            cmd.ExecuteNonQuery();
        }
    }

    public void UpsertEdge(GraphEdge edge)
    {
        lock (_gate)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = """
                INSERT INTO graph_edges (id, from_id, to_id, relation, weight, created_at)
                VALUES ($id, $f, $t, $r, $w, $ts)
                ON CONFLICT(from_id, to_id, relation) DO UPDATE SET weight=excluded.weight, created_at=excluded.created_at;
                """;
            cmd.Parameters.AddWithValue("$id", edge.Id);
            cmd.Parameters.AddWithValue("$f", edge.FromId);
            cmd.Parameters.AddWithValue("$t", edge.ToId);
            cmd.Parameters.AddWithValue("$r", edge.Relation);
            cmd.Parameters.AddWithValue("$w", edge.Weight);
            cmd.Parameters.AddWithValue("$ts", edge.CreatedAt);
            cmd.ExecuteNonQuery();
        }
    }

    public List<GraphEdge> ListEdges()
    {
        var list = new List<GraphEdge>();
        lock (_gate)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = "SELECT id, from_id, to_id, relation, weight, created_at FROM graph_edges ORDER BY created_at DESC;";
            using var r = cmd.ExecuteReader();
            while (r.Read())
                list.Add(new GraphEdge(r.GetString(0), r.GetString(1), r.GetString(2), r.GetString(3), r.GetDouble(4), r.GetDouble(5)));
        }
        return list;
    }

    public void AppendEpisode(EpisodicTurn ep)
    {
        lock (_gate)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = """
                INSERT OR REPLACE INTO episodes (id, harness_id, repo_slug, title, raw_output, verified_fix, error_sig, cited_path, byte_offset, timestamp)
                VALUES ($id, $h, $repo, $title, $raw, $vf, $err, $cp, $off, $ts);
                """;
            cmd.Parameters.AddWithValue("$id", ep.Id);
            cmd.Parameters.AddWithValue("$h", ep.HarnessId);
            cmd.Parameters.AddWithValue("$repo", ep.RepoSlug);
            cmd.Parameters.AddWithValue("$title", RedactorChain.Redact(ep.Title).Text);
            cmd.Parameters.AddWithValue("$raw", RedactorChain.Redact(ep.RawOutput).Text);
            cmd.Parameters.AddWithValue("$vf", ep.VerifiedFix ? 1 : 0);
            cmd.Parameters.AddWithValue("$err", RedactorChain.Redact(ep.ErrorSig).Text);
            cmd.Parameters.AddWithValue("$cp", ep.CitedPath);
            cmd.Parameters.AddWithValue("$off", ep.ByteOffset);
            cmd.Parameters.AddWithValue("$ts", ep.Timestamp);
            cmd.ExecuteNonQuery();
        }
    }

    public void RecordIngestEvent(IngestEvent ev)
    {
        lock (_gate)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = """
                INSERT OR REPLACE INTO ingest_events (
                    id, harness_id, source_path, repo_slug, lines_read, bytes_read,
                    episodes_count, fixes_promoted, noise_stripped, duplicates_folded,
                    byte_offset, latency_ms, timestamp
                ) VALUES ($id, $h, $sp, $repo, $lr, $br, $ec, $fp, $ns, $df, $off, $lat, $ts);
                """;
            cmd.Parameters.AddWithValue("$id", ev.Id);
            cmd.Parameters.AddWithValue("$h", ev.HarnessId);
            cmd.Parameters.AddWithValue("$sp", ev.SourcePath);
            cmd.Parameters.AddWithValue("$repo", ev.RepoSlug);
            cmd.Parameters.AddWithValue("$lr", ev.LinesRead);
            cmd.Parameters.AddWithValue("$br", ev.BytesRead);
            cmd.Parameters.AddWithValue("$ec", ev.EpisodesCount);
            cmd.Parameters.AddWithValue("$fp", ev.FixesPromoted);
            cmd.Parameters.AddWithValue("$ns", ev.NoiseStripped);
            cmd.Parameters.AddWithValue("$df", ev.DuplicatesFolded);
            cmd.Parameters.AddWithValue("$off", ev.ByteOffset);
            cmd.Parameters.AddWithValue("$lat", ev.LatencyMs);
            cmd.Parameters.AddWithValue("$ts", ev.Timestamp);
            cmd.ExecuteNonQuery();
        }
    }

    public long GetCursor(string path)
    {
        lock (_gate)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = "SELECT byte_offset FROM jsonl_cursors WHERE path = $p;";
            cmd.Parameters.AddWithValue("$p", path);
            var res = cmd.ExecuteScalar();
            return res is long l ? l : 0L;
        }
    }

    public void SetCursor(string path, long byteOffset, string harnessId, string repoSlug = "")
    {
        lock (_gate)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = """
                INSERT INTO jsonl_cursors (path, byte_offset, harness_id, repo_slug, updated_at)
                VALUES ($p, $o, $h, $r, $ts)
                ON CONFLICT(path) DO UPDATE SET byte_offset=excluded.byte_offset, harness_id=excluded.harness_id, repo_slug=excluded.repo_slug, updated_at=excluded.updated_at;
                """;
            cmd.Parameters.AddWithValue("$p", path);
            cmd.Parameters.AddWithValue("$o", byteOffset);
            cmd.Parameters.AddWithValue("$h", harnessId);
            cmd.Parameters.AddWithValue("$r", repoSlug);
            cmd.Parameters.AddWithValue("$ts", UnixNow());
            cmd.ExecuteNonQuery();
        }
    }

    public void StageAirlock(string atomHash, string payloadJson, bool approved = false)
    {
        lock (_gate)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = """
                INSERT INTO airlock_envelopes (atom_hash, payload_json, approved, created_at)
                VALUES ($h, $p, $a, $ts)
                ON CONFLICT(atom_hash) DO UPDATE SET payload_json=excluded.payload_json, approved=excluded.approved;
                """;
            cmd.Parameters.AddWithValue("$h", atomHash);
            cmd.Parameters.AddWithValue("$p", payloadJson);
            cmd.Parameters.AddWithValue("$a", approved ? 1 : 0);
            cmd.Parameters.AddWithValue("$ts", UnixNow());
            cmd.ExecuteNonQuery();
        }
    }

    public List<AirlockEntry> ListAirlock()
    {
        var outList = new List<AirlockEntry>();
        lock (_gate)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = "SELECT atom_hash, payload_json, approved, created_at FROM airlock_envelopes ORDER BY created_at DESC;";
            using var r = cmd.ExecuteReader();
            while (r.Read()) outList.Add(new AirlockEntry(r.GetString(0), r.GetString(1), r.GetInt32(2) != 0, r.GetDouble(3)));
        }
        return outList;
    }

    public bool SetAirlockApproved(string atomHash, bool approved)
    {
        lock (_gate)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = "UPDATE airlock_envelopes SET approved = $a WHERE atom_hash = $h;";
            cmd.Parameters.AddWithValue("$a", approved ? 1 : 0);
            cmd.Parameters.AddWithValue("$h", atomHash);
            return cmd.ExecuteNonQuery() > 0;
        }
    }

    public bool DeleteAirlock(string atomHash)
    {
        lock (_gate)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = "DELETE FROM airlock_envelopes WHERE atom_hash = $h;";
            cmd.Parameters.AddWithValue("$h", atomHash);
            return cmd.ExecuteNonQuery() > 0;
        }
    }

    public void PushDeadLetter(string reason, string atomId, string detail)
    {
        lock (_gate)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = "INSERT INTO dead_letters (id, reason, atom_id, detail, timestamp) VALUES ($id, $r, $a, $d, $ts);";
            cmd.Parameters.AddWithValue("$id", $"dlq_{DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()}_{atomId}");
            cmd.Parameters.AddWithValue("$r", reason);
            cmd.Parameters.AddWithValue("$a", atomId);
            cmd.Parameters.AddWithValue("$d", detail);
            cmd.Parameters.AddWithValue("$ts", UnixNow());
            cmd.ExecuteNonQuery();
        }
    }

    public List<RouteRule> ListRouteRules()
    {
        var outList = new List<RouteRule>();
        lock (_gate)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = "SELECT rule_json FROM route_rules ORDER BY sort_order ASC;";
            using var r = cmd.ExecuteReader();
            while (r.Read())
            {
                var rule = JsonSerializer.Deserialize<RouteRule>(r.GetString(0));
                if (rule is not null) outList.Add(rule);
            }
        }
        return outList;
    }

    public void SaveRouteRules(IReadOnlyList<RouteRule> rules)
    {
        lock (_gate)
        {
            using var tx = _conn.BeginTransaction();
            using var del = _conn.CreateCommand();
            del.Transaction = tx;
            del.CommandText = "DELETE FROM route_rules;";
            del.ExecuteNonQuery();
            for (var i = 0; i < rules.Count; i++)
            {
                using var ins = _conn.CreateCommand();
                ins.Transaction = tx;
                ins.CommandText = "INSERT INTO route_rules (id, sort_order, rule_json) VALUES ($id, $ord, $json);";
                ins.Parameters.AddWithValue("$id", rules[i].Id);
                ins.Parameters.AddWithValue("$ord", i);
                ins.Parameters.AddWithValue("$json", JsonSerializer.Serialize(rules[i]));
                ins.ExecuteNonQuery();
            }
            tx.Commit();
        }
    }

    public string GetMeta(string key, string fallback = "")
    {
        lock (_gate)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = "SELECT value FROM kv_meta WHERE key = $k;";
            cmd.Parameters.AddWithValue("$k", key);
            return cmd.ExecuteScalar() is string s ? s : fallback;
        }
    }

    public void SetMeta(string key, string value)
    {
        lock (_gate)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = "INSERT INTO kv_meta (key, value, updated_at) VALUES ($k, $v, $ts) ON CONFLICT(key) DO UPDATE SET value=excluded.value, updated_at=excluded.updated_at;";
            cmd.Parameters.AddWithValue("$k", key);
            cmd.Parameters.AddWithValue("$v", value);
            cmd.Parameters.AddWithValue("$ts", UnixNow());
            cmd.ExecuteNonQuery();
        }
    }

    public int IncrementMetaInt(string key, int delta)
    {
        var next = int.TryParse(GetMeta(key, "0"), out var cur) ? cur + delta : delta;
        SetMeta(key, next.ToString());
        return next;
    }

    public BrainCounts GetCounts()
    {
        lock (_gate)
        {
            int Scalar(string sql)
            {
                using var cmd = _conn.CreateCommand();
                cmd.CommandText = sql;
                return Convert.ToInt32(cmd.ExecuteScalar() ?? 0);
            }
            return new BrainCounts(
                AtomsCount: Scalar("SELECT COUNT(*) FROM atoms;"),
                EdgesCount: Scalar("SELECT COUNT(*) FROM graph_edges;"),
                EpisodesCount: Scalar("SELECT COUNT(*) FROM episodes;"),
                AirlockPending: Scalar("SELECT COUNT(*) FROM airlock_envelopes WHERE approved = 0;"),
                DeadLettersCount: Scalar("SELECT COUNT(*) FROM dead_letters;"),
                RedactionsApplied: int.TryParse(GetMeta("redactions_applied", "0"), out var r) ? r : 0
            );
        }
    }

    public SearchResponse HybridSearch(
        string query,
        string lens = "auto",
        string activeVault = "",
        string activeRepo = "",
        string activeFile = "",
        int budgetTokens = 600,
        int limit = 20
    )
    {
        var sw = System.Diagnostics.Stopwatch.StartNew();
        var atoms = ListAtoms();
        var ftsScores = new Dictionary<string, double>(StringComparer.Ordinal);
        var tokens = Regex.Matches(query.ToLowerInvariant(), @"[a-z0-9_.\-/]{2,}").Select(m => m.Value).Take(12).ToList();
        if (tokens.Count > 0)
        {
            var matchExpr = string.Join(" OR ", tokens.Select(t => $"\"{t.Replace("\"", "\"\"")}\"*"));
            lock (_gate)
            {
                try
                {
                    using var cmd = _conn.CreateCommand();
                    cmd.CommandText = "SELECT id, bm25(atoms_fts, 0.0, 3.0, 2.0, 1.0, 5.0, 3.0) AS rank FROM atoms_fts WHERE atoms_fts MATCH $q ORDER BY rank LIMIT 80;";
                    cmd.Parameters.AddWithValue("$q", matchExpr);
                    using var r = cmd.ExecuteReader();
                    while (r.Read())
                    {
                        var pos = Math.Max(0.0, -r.GetDouble(1));
                        ftsScores[r.GetString(0)] = pos / (1.0 + pos);
                    }
                }
                catch (SqliteException) { }
            }
        }

        var qVec = EmbedNgram(query);
        var scored = new List<(MemoryAtom Atom, ScoreBreakdown Score)>();
        foreach (var a in atoms)
        {
            if (!GitAndTomlPolicy.AtomVisibleInLens(a, lens, activeVault, activeRepo)) continue;
            var bm25 = ftsScores.GetValueOrDefault(a.Id);
            if (!_vecCache.TryGetValue(a.Id, out var aVec))
            {
                aVec = EmbedNgram($"{a.Title} {a.Summary} {a.ErrorSig} {string.Join(" ", a.CitedPaths)}");
                _vecCache[a.Id] = aVec;
            }
            var vec = Math.Max(0.0, Cosine(qVec, aVec));
            var graph = (!string.IsNullOrEmpty(activeFile) && a.CitedPaths.Any(cp => cp.Contains(activeFile, StringComparison.OrdinalIgnoreCase))) ? 0.75 : 0.0;
            var fresh = a.SupersededBy is not null ? 0.05 : a.Freshness switch
            {
                FreshnessState.Fresh => 1.0,
                FreshnessState.Aged => 0.75,
                FreshnessState.Drifted => 0.35,
                _ => 0.05,
            };
            var trust = a.TrustTier switch
            {
                TrustTier.SelfAuthored => 1.0,
                TrustTier.Codeowners => 0.90,
                TrustTier.Corroborated => 0.82,
                TrustTier.SinglePeer => 0.68,
                _ => 0.55,
            };
            var rrf = 0.42 * bm25 + 0.24 * vec + 0.14 * graph + 0.12 * fresh + 0.08 * trust;
            if (tokens.Count > 0 && bm25 == 0.0 && vec < 0.15 && graph == 0.0) continue;
            scored.Add((a, new ScoreBreakdown(bm25, vec, graph, fresh, trust, rrf)));
        }

        var hits = new List<SearchHit>();
        var used = 0;
        var omitted = 0;
        foreach (var (atom, score) in scored.OrderByDescending(x => x.Score.Rrf))
        {
            if (hits.Count >= limit) { omitted++; continue; }
            var tok = atom.CardTokens;
            if (used + tok <= budgetTokens)
            {
                used += tok;
                hits.Add(new SearchHit(atom, score, tok, atom.FreshnessLabel, $"{atom.HarnessId}@{(string.IsNullOrEmpty(atom.ValidAsOfCommit) ? "local" : atom.ValidAsOfCommit)}"));
            }
            else
            {
                omitted++;
            }
        }
        sw.Stop();
        return new SearchResponse(1, ContractId, query, lens, budgetTokens, used, 0, omitted, sw.Elapsed.TotalMilliseconds, hits);
    }

    private static float[] EmbedNgram(string text, int dims = 128)
    {
        var vec = new float[dims];
        var low = text.ToLowerInvariant();
        if (low.Length < 3)
        {
            foreach (var ch in low) vec[ch % dims] += 1f;
        }
        else
        {
            for (var i = 0; i <= low.Length - 3; i++)
            {
                var hash = SHA256.HashData(Encoding.UTF8.GetBytes(low.AsSpan(i, 3).ToString()));
                var h = BitConverter.ToUInt32(hash, 0);
                vec[h % dims] += (h & 0x80000000u) == 0 ? 1f : -1f;
            }
        }
        var norm = MathF.Sqrt(vec.Sum(v => v * v));
        if (norm > 0f) for (var i = 0; i < dims; i++) vec[i] /= norm;
        return vec;
    }

    private static double Cosine(float[] a, float[] b)
    {
        var dot = 0.0;
        for (var i = 0; i < a.Length; i++) dot += a[i] * b[i];
        return dot;
    }

    private static MemoryAtom ReadAtom(SqliteDataReader r)
    {
        var cited = JsonSerializer.Deserialize<List<string>>(r.GetString(11)) ?? [];
        var kind = Enum.TryParse<AtomKind>(r.GetString(2), true, out var k) ? k : AtomKind.OpenThread;
        var trust = r.GetString(18).ToLowerInvariant() switch
        {
            "self" or "selfauthored" => TrustTier.SelfAuthored,
            "codeowners" => TrustTier.Codeowners,
            "corroborated" => TrustTier.Corroborated,
            "peer" or "singlepeer" => TrustTier.SinglePeer,
            _ => TrustTier.ExternalPack,
        };
        var fresh = Enum.TryParse<FreshnessState>(r.GetString(20), true, out var f) ? f : FreshnessState.Fresh;
        return new MemoryAtom(
            Id: r.GetString(0),
            ContentHash: r.GetString(1),
            Kind: kind,
            Title: r.GetString(3),
            Summary: r.GetString(4),
            Body: r.GetString(5),
            VaultId: r.GetString(6),
            Ring: (TrustRing)Math.Clamp(r.GetInt32(7), 0, 3),
            HarnessId: r.GetString(8),
            RepoSlug: r.GetString(9),
            ValidAsOfCommit: r.GetString(10),
            CitedPaths: cited,
            ErrorSig: r.GetString(12),
            Confidence: r.GetDouble(13),
            SynapticWeight: r.GetDouble(14),
            RecallCount: r.GetInt32(15),
            Pinned: r.GetInt32(16) != 0,
            CorroborationCount: r.GetInt32(17),
            TrustTier: trust,
            SupersededBy: r.IsDBNull(19) ? null : r.GetString(19),
            Freshness: fresh,
            DriftedFileCount: r.GetInt32(21),
            CreatedAt: r.GetDouble(22),
            LastRecalledAt: r.GetDouble(23)
        );
    }

    public void Dispose() => _conn.Dispose();
}
