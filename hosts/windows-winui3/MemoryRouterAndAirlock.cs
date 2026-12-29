using System.Text.RegularExpressions;

namespace FerroMemories.Windows;

public enum TrustRing { Ring0Subconscious = 0, Ring1Personal = 1, Ring2Team = 2, Ring3Ecosystem = 3 }

public sealed record RouteTrace(
    int SchemaVersion,
    string Path,
    string MatchedLayer,
    string VaultId,
    TrustRing Ring,
    bool Blocked,
    string BlockedReason,
    IReadOnlyList<string> Steps
);

public interface ICredentialSecretStore
{
    void SetSecret(string account, string secret);
    string? GetSecret(string account);
    void DeleteSecret(string account);
}

/// <summary>
/// Windows Credential Locker (`Windows.Security.Credentials.PasswordVault`) adapter boundary
/// for Tier-2 BYO API keys and Ed25519 Synapse identity keys.
/// </summary>
public sealed class WindowsCredentialLockerStore : ICredentialSecretStore
{
    private readonly Dictionary<string, string> _ephemeralFallback = new(StringComparer.Ordinal);
    public string ResourceName { get; } = "ai.helms.ferromemories";

    public void SetSecret(string account, string secret) => _ephemeralFallback[account] = secret;
    public string? GetSecret(string account) => _ephemeralFallback.TryGetValue(account, out var v) ? v : null;
    public void DeleteSecret(string account) => _ephemeralFallback.Remove(account);
}

public static partial class MemoryRouterAndAirlock
{
    [GeneratedRegex(@"(?:AKIA|ASIA)[0-9A-Z]{16}|(?:ghp_|gho_|github_pat_)[A-Za-z0-9_]{12,}|sk-(?:ant-[A-Za-z0-9_-]{8,}|[A-Za-z0-9_-]{16,})|eyJ[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}|-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z0-9 ]*PRIVATE KEY-----", RegexOptions.Compiled)]
    private static partial Regex SecretPattern();

    public static string RedactSecrets(string input) => SecretPattern().Replace(input, "[REDACTED]");

    public static bool IsHardExcludedPath(string path)
    {
        var norm = path.Replace('\\', '/').ToLowerInvariant();
        var file = Path.GetFileName(norm);
        return file == ".env" || file.StartsWith(".env.") || norm.Contains("/.env")
            || file.EndsWith(".pem") || file.EndsWith(".key") || file is "id_rsa" or "id_ed25519"
            || norm.Contains("/.git/") || file is "agents.md" or "claude.md";
    }

    public static RouteTrace RouteExplain(string path, string gitOrg = "Helms-AI")
    {
        if (IsHardExcludedPath(path))
        {
            return new RouteTrace(1, path, "hard_security_floor", "none", TrustRing.Ring0Subconscious, true, "E_SECRET_PATH_EXCLUDED",
                ["L1 HardSecurityFloor: BLOCKED (excluded secret/credentials/.git/projection path)"]);
        }
        var norm = path.Replace('\\', '/');
        if (norm.Contains("clients/", StringComparison.OrdinalIgnoreCase))
        {
            return new RouteTrace(1, path, "user_rule", "isolated-client", TrustRing.Ring0Subconscious, false, "",
                ["L1 HardSecurityFloor: PASS", "L3 UserRule[rule_clients_isolated]: isolated vault, Ring 0 local only"]);
        }
        var vault = gitOrg.Equals("Helms-AI", StringComparison.OrdinalIgnoreCase) ? "helms-ai" : "personal";
        var ring = vault == "helms-ai" ? TrustRing.Ring2Team : TrustRing.Ring1Personal;
        return new RouteTrace(1, path, "user_rule", vault, ring, false, "",
            ["L1 HardSecurityFloor: PASS", $"L3 UserRule: vault={vault} ring={(int)ring} airlock=DailyReview"]);
    }

    public static void AssertSynapseEgressAllowed(TrustRing ring, string vaultId)
    {
        if (ring == TrustRing.Ring0Subconscious)
            throw new InvalidOperationException("E_RING_VIOLATION: Ring 0 subconscious atom cannot leave local node.");
        if (vaultId.Contains("isolated", StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("E_ISOLATED_VAULT_EGRESS: Isolated vault cannot enter Synapse egress.");
    }
}
