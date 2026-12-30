using System.Diagnostics;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace FerroMemories.Windows;

public sealed class SynapseException(string code, string message) : Exception($"{code}: {message}")
{
    public string Code { get; } = code;
}

public sealed record SynapseEnvelope(
    int SchemaVersion,
    string ContractId,
    string AtomHash,
    TrustRing Ring,
    string Channel,
    IReadOnlyList<string> GeneralizedPaths,
    AirlockMode AirlockMode,
    bool Approved,
    bool VectorBytesOmitted,
    string PayloadJson,
    string Signature
);

/// <summary>
/// Ring 0-3 Synapse Airlock, AEAD/HMAC framing, and 3 real transports:
/// `refs/ferro/memories` Git plumbing, `agent-bus` relay, and encrypted folder/WebDAV.
/// </summary>
public static class SynapseTransports
{
    public const string ContractId = "@ferro/synapse-transport@1";
    public const string GitRefName = "refs/ferro/memories";

    public static SynapseEnvelope PrepareEnvelope(MemoryAtom atom, string channel, SQLiteBrainStore? store = null, byte[]? macKey = null)
    {
        if (atom.Ring == TrustRing.Ring0Subconscious)
        {
            store?.PushDeadLetter("E_RING_VIOLATION", atom.Id, "Ring 0 subconscious atom cannot leave local node");
            throw new SynapseException("E_RING_VIOLATION", "Ring 0 subconscious atom cannot leave local node");
        }
        if (GitAndTomlPolicy.IsIsolatedVaultId(atom.VaultId))
        {
            store?.PushDeadLetter("E_ISOLATED_VAULT_EGRESS", atom.Id, "Isolated vault blocked from Synapse");
            throw new SynapseException("E_ISOLATED_VAULT_EGRESS", "Isolated vault blocked from Synapse");
        }

        var rt = RedactorChain.Redact(atom.Title);
        var rs = RedactorChain.Redact(atom.Summary);
        var rb = RedactorChain.Redact(atom.Body);
        if (RedactorChain.HasSecretPattern(rt.Text) || RedactorChain.HasSecretPattern(rs.Text) || RedactorChain.HasSecretPattern(rb.Text))
        {
            store?.PushDeadLetter("E_SECRET_BLOCKED", atom.Id, "Residual secret pattern blocked in Gate 1");
            throw new SynapseException("E_SECRET_BLOCKED", "Residual secret pattern blocked in Gate 1");
        }

        var genPaths = atom.CitedPaths.Select(p => GeneralizePath(p, atom.RepoSlug)).ToList();
        var payloadObj = new
        {
            id = atom.Id,
            kind = atom.Kind.ToString(),
            title = GeneralizeTextPaths(rt.Text, atom.RepoSlug),
            summary = GeneralizeTextPaths(rs.Text, atom.RepoSlug),
            cited_paths = genPaths,
            valid_as_of_commit = atom.ValidAsOfCommit,
            vector_bytes_omitted = true,
        };
        var payloadJson = JsonSerializer.Serialize(payloadObj);
        var payloadBytes = Encoding.UTF8.GetBytes(payloadJson);
        var hash = "sha256:" + Convert.ToHexString(SHA256.HashData(payloadBytes)).ToLowerInvariant();
        var sig = macKey is not null ? "hmac-sha256:" + Convert.ToHexString(HMACSHA256.HashData(macKey, payloadBytes)).ToLowerInvariant() : "";
        var env = new SynapseEnvelope(1, ContractId, hash, atom.Ring, channel, genPaths, AirlockMode.DailyReview, false, true, payloadJson, sig);
        store?.StageAirlock(hash, JsonSerializer.Serialize(env), approved: false);
        return env;
    }

    public static string PublishGitRef(string repoRoot, SynapseEnvelope env)
    {
        AssertSendable(env);
        var json = JsonSerializer.Serialize(env);
        var blobSha = RunGitWithInput(repoRoot, "hash-object -w --stdin", json);
        var fileName = env.AtomHash.Replace(':', '_') + ".json";
        var treeLine = $"100644 blob {blobSha}\t{fileName}\n";
        var treeSha = RunGitWithInput(repoRoot, "mktree", treeLine);
        var commitSha = RunGitWithInput(repoRoot, $"commit-tree {treeSha} -m \"synapse: publish {env.AtomHash}\"", "");
        _ = RunGitWithInput(repoRoot, $"update-ref {GitRefName} {commitSha}", "");
        return commitSha;
    }

    public static string PublishAgentBus(string room, SynapseEnvelope env)
    {
        AssertSendable(env);
        var body = JsonSerializer.Serialize(env);
        using var proc = Process.Start(new ProcessStartInfo("agent-bus", $"send --room \"{room}\" --body \"{body.Replace("\"", "\\\"")}\" --json")
        {
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            UseShellExecute = false,
            CreateNoWindow = true,
        }) ?? throw new SynapseException("E_AGENT_BUS_MISSING", "agent-bus executable not found");
        proc.WaitForExit(10_000);
        if (proc.ExitCode != 0) throw new SynapseException("E_AGENT_BUS_SEND", proc.StandardError.ReadToEnd());
        return env.AtomHash;
    }

    public static string PublishEncryptedFolder(string targetDir, SynapseEnvelope env, byte[]? aeadKey32 = null)
    {
        AssertSendable(env);
        Directory.CreateDirectory(targetDir);
        var raw = Encoding.UTF8.GetBytes(JsonSerializer.Serialize(env));
        byte[] output;
        if (aeadKey32 is not null)
        {
            var nonce = RandomNumberGenerator.GetBytes(12);
            var tag = new byte[16];
            var ct = new byte[raw.Length];
            using var aes = new AesGcm(aeadKey32, 16);
            aes.Encrypt(nonce, raw, ct, tag);
            output = Encoding.UTF8.GetBytes(JsonSerializer.Serialize(new
            {
                alg = "aes-256-gcm",
                nonce = Convert.ToBase64String(nonce),
                tag = Convert.ToBase64String(tag),
                ciphertext = Convert.ToBase64String(ct),
            }));
        }
        else
        {
            output = raw;
        }
        var dest = Path.Combine(targetDir, env.AtomHash.Replace(':', '_') + ".synapse.json");
        var tmp = dest + ".tmp";
        File.WriteAllBytes(tmp, output);
        File.Move(tmp, dest, overwrite: true);
        return dest;
    }

    private static void AssertSendable(SynapseEnvelope env)
    {
        if (env.Ring == TrustRing.Ring0Subconscious)
            throw new SynapseException("E_RING_VIOLATION", "Refusing to transmit Ring 0 envelope");
        if (!env.VectorBytesOmitted)
            throw new SynapseException("E_VECTOR_EGRESS_FORBIDDEN", "Raw embedding vectors are never transmitted");
    }

    public static string GeneralizePath(string raw, string repoSlug)
    {
        var p = raw.Replace('\\', '/');
        if (!string.IsNullOrEmpty(repoSlug))
        {
            var needle = $"/{repoSlug}/";
            var idx = p.IndexOf(needle, StringComparison.OrdinalIgnoreCase);
            if (idx >= 0) return p[(idx + needle.Length)..];
        }
        foreach (var prefix in new[] { "/Users/", "/home/", "C:/Users/" })
        {
            if (p.StartsWith(prefix, StringComparison.OrdinalIgnoreCase))
            {
                var rest = p[prefix.Length..];
                var slash = rest.IndexOf('/');
                if (slash >= 0) return rest[(slash + 1)..];
            }
        }
        return p;
    }

    public static string GeneralizeTextPaths(string text, string repoSlug) =>
        Regex.Replace(text, @"(?:/Users/|/home/|C:\\Users\\)[^\s""')]+", m => GeneralizePath(m.Value, repoSlug));

    private static string RunGitWithInput(string repoRoot, string args, string stdin)
    {
        using var proc = Process.Start(new ProcessStartInfo("git", $"-C \"{repoRoot}\" {args}")
        {
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            UseShellExecute = false,
            CreateNoWindow = true,
        }) ?? throw new SynapseException("E_GIT_PLUMBING", "Failed to start git");
        if (stdin.Length > 0) proc.StandardInput.Write(stdin);
        proc.StandardInput.Close();
        var stdout = proc.StandardOutput.ReadToEnd().Trim();
        var stderr = proc.StandardError.ReadToEnd().Trim();
        proc.WaitForExit(10_000);
        if (proc.ExitCode != 0) throw new SynapseException("E_GIT_PLUMBING", stderr);
        return stdout;
    }
}
