using System.Diagnostics;
using System.Text.RegularExpressions;

namespace FerroMemories.Windows;

public enum AirlockMode
{
    LocalOnly,
    DailyReview,
    AutoVerifiedFix,
    Blocked
}

public sealed record RouteRule(
    string Id,
    string GitOrg,
    string RemoteUrl,
    string PathGlob,
    string Branch,
    string Harness,
    string VaultId,
    TrustRing Ring,
    int RetentionTtlDays,
    AirlockMode AirlockMode,
    bool Isolated
);

public sealed record RepoPolicy(
    string RepoMatch,
    string DefaultVault,
    TrustRing MaxRing,
    string SynapseChannel,
    IReadOnlyList<string> IgnoreGlobs
);

public sealed record RouteTrace(
    int SchemaVersion,
    string Path,
    string MatchedLayer,
    string MatchedRuleId,
    string VaultId,
    TrustRing Ring,
    int RetentionTtlDays,
    AirlockMode AirlockMode,
    bool Blocked,
    string BlockedReason,
    IReadOnlyList<string> Steps
);

public sealed record WorkingContext(
    string RepoSlug,
    string RepoRoot,
    string Branch,
    string HeadCommit,
    string RemoteUrl,
    IReadOnlyList<string> Codeowners
);

/// <summary>
/// Real git freshness, CODEOWNERS parser, .ferro-memories.toml/.memoriesignore loader, and 4-layer MemoryRouter.
/// </summary>
public static class GitAndTomlPolicy
{
    public static bool IsHardExcludedPath(string path)
    {
        var norm = path.Replace('\\', '/');
        var name = Path.GetFileName(norm);
        if (name.Equals(".env", StringComparison.OrdinalIgnoreCase) || name.StartsWith(".env.", StringComparison.OrdinalIgnoreCase) || norm.Contains("/.env", StringComparison.OrdinalIgnoreCase))
            return true;
        if (norm.EndsWith(".pem", StringComparison.OrdinalIgnoreCase) || norm.EndsWith(".key", StringComparison.OrdinalIgnoreCase) || norm.Contains("id_rsa", StringComparison.OrdinalIgnoreCase) || norm.Contains("id_ed25519", StringComparison.OrdinalIgnoreCase))
            return true;
        if (norm.StartsWith(".git/", StringComparison.OrdinalIgnoreCase) || norm.Contains("/.git/", StringComparison.OrdinalIgnoreCase))
            return true;
        foreach (var bad in new[] { "credentials.json", ".npmrc", ".netrc", ".aws/credentials", ".kube/config", "service-account" })
        {
            if (norm.Contains(bad, StringComparison.OrdinalIgnoreCase)) return true;
        }
        return name is "AGENTS.md" or "CLAUDE.md"
               || norm.Contains("/.claude/rules/", StringComparison.OrdinalIgnoreCase)
               || norm.Contains("/.agents/rules/", StringComparison.OrdinalIgnoreCase);
    }

    public static bool IsIsolatedVaultId(string vaultId) => vaultId.Contains("isolated", StringComparison.OrdinalIgnoreCase);

    public static bool AtomVisibleInLens(MemoryAtom atom, string lens, string activeVault, string activeRepo)
    {
        var iso = IsIsolatedVaultId(atom.VaultId);
        if (lens.Equals("isolated", StringComparison.OrdinalIgnoreCase))
            return string.IsNullOrEmpty(activeVault) ? iso : atom.VaultId == activeVault;
        if (iso) return false;
        if (lens.Equals("repo", StringComparison.OrdinalIgnoreCase))
            return !string.IsNullOrEmpty(activeRepo) && atom.RepoSlug == activeRepo;
        if (lens.Equals("vault", StringComparison.OrdinalIgnoreCase))
            return atom.VaultId == activeVault;
        if (lens.Equals("all_work", StringComparison.OrdinalIgnoreCase))
            return atom.VaultId != "personal";
        return true;
    }

    public static bool GlobMatch(string path, string pattern)
    {
        var p = path.Replace('\\', '/').TrimStart('.', '/');
        var pat = pattern.Replace('\\', '/').TrimStart('.', '/');
        if (string.IsNullOrEmpty(pat)) return true;
        if (pat.EndsWith('/')) return p.Contains(pat, StringComparison.OrdinalIgnoreCase);
        var rx = "^" + Regex.Escape(pat).Replace(@"\*\*/", "(?:.*/)?").Replace(@"\*\*", ".*").Replace(@"\*", "[^/]*").Replace(@"\?", ".") + "$";
        return Regex.IsMatch(p, rx, RegexOptions.IgnoreCase);
    }

    public static (RepoPolicy? Policy, List<RouteRule> Rules) LoadTomlPolicy(string repoRoot)
    {
        var ignores = new List<string>();
        var ignoreFile = Path.Combine(repoRoot, ".memoriesignore");
        if (File.Exists(ignoreFile))
        {
            foreach (var raw in File.ReadAllLines(ignoreFile))
            {
                var line = raw.Trim();
                if (line.Length > 0 && !line.StartsWith('#')) ignores.Add(line);
            }
        }

        var tomlFile = Path.Combine(repoRoot, ".ferro-memories.toml");
        if (!File.Exists(tomlFile))
            return (ignores.Count > 0 ? new RepoPolicy("", "personal", TrustRing.Ring2Team, "", ignores) : null, []);

        var defaultVault = "personal";
        var maxRing = TrustRing.Ring2Team;
        var channel = "";
        var rules = new List<RouteRule>();
        Dictionary<string, string>? currentRule = null;

        void FlushRule()
        {
            if (currentRule is null) return;
            rules.Add(new RouteRule(
                Id: currentRule.GetValueOrDefault("id", $"toml_rule_{rules.Count}"),
                GitOrg: currentRule.GetValueOrDefault("git_org", ""),
                RemoteUrl: currentRule.GetValueOrDefault("remote_url", ""),
                PathGlob: currentRule.GetValueOrDefault("path_glob", ""),
                Branch: currentRule.GetValueOrDefault("branch", ""),
                Harness: currentRule.GetValueOrDefault("harness", ""),
                VaultId: currentRule.GetValueOrDefault("vault_id", defaultVault),
                Ring: (TrustRing)Math.Clamp(int.TryParse(currentRule.GetValueOrDefault("ring", "1"), out var rv) ? rv : 1, 0, 3),
                RetentionTtlDays: int.TryParse(currentRule.GetValueOrDefault("retention_ttl_days", "90"), out var ttl) ? ttl : 90,
                AirlockMode: Enum.TryParse<AirlockMode>(currentRule.GetValueOrDefault("airlock_mode", "DailyReview"), true, out var am) ? am : AirlockMode.DailyReview,
                Isolated: currentRule.GetValueOrDefault("isolated", "false").Equals("true", StringComparison.OrdinalIgnoreCase)
            ));
            currentRule = null;
        }

        foreach (var raw in File.ReadAllLines(tomlFile))
        {
            var line = raw.Trim();
            if (line.Length == 0 || line.StartsWith('#')) continue;
            if (line == "[[rules]]") { FlushRule(); currentRule = new(StringComparer.OrdinalIgnoreCase); continue; }
            var eq = line.IndexOf('=');
            if (eq <= 0) continue;
            var k = line[..eq].Trim();
            var v = line[(eq + 1)..].Trim().Trim('"');
            if (currentRule is not null) { currentRule[k] = v; continue; }
            if (k == "default_vault") defaultVault = v;
            else if (k == "max_ring" && int.TryParse(v, out var mr)) maxRing = (TrustRing)Math.Clamp(mr, 0, 3);
            else if (k == "synapse_channel") channel = v;
            else if (k == "ignore_globs")
            {
                foreach (var g in v.Trim('[', ']').Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
                    ignores.Add(g.Trim('"'));
            }
        }
        FlushRule();
        return (new RepoPolicy("", defaultVault, maxRing, channel, ignores.Distinct().ToList()), rules);
    }

    public static RouteTrace RouteExplain(
        IReadOnlyList<RepoPolicy> policies,
        IReadOnlyList<RouteRule> rules,
        string path,
        string gitOrg = "",
        string remoteUrl = "",
        string branch = "",
        string harness = ""
    )
    {
        var steps = new List<string>();
        if (IsHardExcludedPath(path))
        {
            steps.Add("L1 HardSecurityFloor: BLOCKED (excluded secret/credentials/.git/projection path)");
            return new RouteTrace(1, path, "hard_security_floor", "floor_secret_path", "none", TrustRing.Ring0Subconscious, 0, AirlockMode.Blocked, true, "E_SECRET_PATH_EXCLUDED", steps);
        }
        steps.Add("L1 HardSecurityFloor: PASS");

        var layer = "default";
        var ruleId = "default_local";
        var vault = "personal";
        var ring = TrustRing.Ring1Personal;
        var maxRing = TrustRing.Ring3Ecosystem;
        var ttl = 90;
        var airlock = AirlockMode.DailyReview;

        foreach (var pol in policies)
        {
            if (string.IsNullOrEmpty(pol.RepoMatch) || path.Contains(pol.RepoMatch, StringComparison.OrdinalIgnoreCase))
            {
                foreach (var ig in pol.IgnoreGlobs)
                {
                    if (GlobMatch(path, ig))
                    {
                        steps.Add($"L2 .memoriesignore: BLOCKED by {ig}");
                        return new RouteTrace(1, path, "in_repo_policy", $"ignore:{ig}", "none", TrustRing.Ring0Subconscious, 0, AirlockMode.Blocked, true, "E_REPO_IGNORED", steps);
                    }
                }
                layer = "in_repo_policy";
                ruleId = ".ferro-memories.toml";
                vault = pol.DefaultVault;
                maxRing = pol.MaxRing;
                ring = (TrustRing)Math.Min((int)ring, (int)maxRing);
                steps.Add($"L2 .ferro-memories.toml: vault={vault} max_ring={(int)maxRing}");
                break;
            }
        }

        foreach (var r in rules)
        {
            if (!string.IsNullOrEmpty(r.GitOrg) && r.GitOrg != gitOrg) continue;
            if (!string.IsNullOrEmpty(r.RemoteUrl) && !remoteUrl.Contains(r.RemoteUrl, StringComparison.OrdinalIgnoreCase)) continue;
            if (!string.IsNullOrEmpty(r.PathGlob) && !GlobMatch(path, r.PathGlob)) continue;
            if (!string.IsNullOrEmpty(r.Branch) && r.Branch != branch) continue;
            if (!string.IsNullOrEmpty(r.Harness) && r.Harness != harness) continue;
            layer = "user_rule";
            ruleId = r.Id;
            vault = r.VaultId;
            ring = (TrustRing)Math.Min((int)r.Ring, (int)maxRing);
            ttl = r.RetentionTtlDays;
            airlock = r.AirlockMode;
            steps.Add($"L3 UserRule[{r.Id}]: vault={vault} ring={(int)ring}");
            break;
        }
        steps.Add($"L4 LensCheck: isolated={IsIsolatedVaultId(vault).ToString().ToLowerInvariant()}");
        return new RouteTrace(1, path, layer, ruleId, vault, ring, ttl, airlock, false, "", steps);
    }

    public static WorkingContext DetectWorkingContext(string repoRoot)
    {
        var root = RunGit(repoRoot, "rev-parse --show-toplevel") ?? repoRoot;
        var head = RunGit(root, "rev-parse --short HEAD") ?? "";
        var branch = RunGit(root, "rev-parse --abbrev-ref HEAD") ?? "";
        var remote = RunGit(root, "remote get-url origin") ?? "";
        var slug = Path.GetFileName(root);
        var m = Regex.Match(remote, @"[:/]([^/]+/[^/]+?)(?:\.git)?$");
        if (m.Success) slug = m.Groups[1].Value;
        return new WorkingContext(slug, root, branch, head, remote, ParseCodeowners(root));
    }

    public static int RefreshGitFreshness(SQLiteBrainStore store, string repoRoot)
    {
        var ctx = DetectWorkingContext(repoRoot);
        if (string.IsNullOrEmpty(ctx.HeadCommit)) return 0;
        var changed = 0;
        foreach (var atom in store.ListAtoms())
        {
            if (string.IsNullOrEmpty(atom.ValidAsOfCommit) || atom.CitedPaths.Count == 0 || atom.SupersededBy is not null) continue;
            var diff = RunGit(repoRoot, $"diff --name-status {atom.ValidAsOfCommit}..HEAD");
            if (diff is null) continue;
            var deleted = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var modified = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var line in diff.Split('\n', StringSplitOptions.RemoveEmptyEntries))
            {
                var parts = line.Split('\t');
                if (parts.Length < 2) continue;
                if (parts[0].StartsWith('D')) deleted.Add(parts[1].Trim());
                else modified.Add(parts[1].Trim());
            }
            var delCount = atom.CitedPaths.Count(deleted.Contains);
            var modCount = atom.CitedPaths.Count(modified.Contains);
            var (nextState, nextDrifted) = delCount > 0 ? (FreshnessState.Orphaned, delCount + modCount)
                                         : modCount > 0 ? (FreshnessState.Drifted, modCount)
                                         : (FreshnessState.Fresh, 0);
            if (nextState != atom.Freshness || nextDrifted != atom.DriftedFileCount)
            {
                store.UpdateFreshness(atom.Id, nextState, nextDrifted);
                changed++;
            }
        }
        return changed;
    }

    public static IReadOnlyList<string> ParseCodeowners(string repoRoot)
    {
        foreach (var rel in new[] { "CODEOWNERS", Path.Combine(".github", "CODEOWNERS"), Path.Combine("docs", "CODEOWNERS") })
        {
            var p = Path.Combine(repoRoot, rel);
            if (!File.Exists(p)) continue;
            return File.ReadAllLines(p)
                .Select(l => l.Trim())
                .Where(l => l.Length > 0 && !l.StartsWith('#'))
                .Select(l => l.Split(' ', StringSplitOptions.RemoveEmptyEntries)[0])
                .ToList();
        }
        return [];
    }

    private static string? RunGit(string repoRoot, string args)
    {
        try
        {
            using var proc = Process.Start(new ProcessStartInfo("git", $"-C \"{repoRoot}\" {args}")
            {
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                UseShellExecute = false,
                CreateNoWindow = true,
            });
            if (proc is null) return null;
            var output = proc.StandardOutput.ReadToEnd().Trim();
            proc.WaitForExit(5000);
            return proc.ExitCode == 0 ? output : null;
        }
        catch { return null; }
    }
}
