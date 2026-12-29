import Foundation
import Security

// MARK: - EIP GuardedPipeline, RedactorChain, DeadLetterSink & OS Keychain Secret Store

public struct RedactionResult: Sendable, Equatable {
    public let text: String
    public let redactionCount: Int
}

public struct DeadLetterEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let reason: String
    public let atomId: String
    public let detail: String
    public let timestamp: Date

    public init(reason: String, atomId: String, detail: String, timestamp: Date = Date()) {
        self.id = "dlq_\(UUID().uuidString.prefix(8).lowercased())"
        self.reason = reason
        self.atomId = atomId
        self.detail = detail
        self.timestamp = timestamp
    }
}

public enum GuardedPipelineError: Error, Sendable, Equatable, LocalizedError {
    case secretPathExcluded(String)
    case ringViolation(String)
    case isolatedVaultEgress(String)
    case secretBlockedOnWire(String)
    case vectorEgressForbidden

    public var code: String {
        switch self {
        case .secretPathExcluded: return "E_SECRET_PATH_EXCLUDED"
        case .ringViolation: return "E_RING_VIOLATION"
        case .isolatedVaultEgress: return "E_ISOLATED_VAULT_EGRESS"
        case .secretBlockedOnWire: return "E_SECRET_BLOCKED"
        case .vectorEgressForbidden: return "E_VECTOR_EGRESS_FORBIDDEN"
        }
    }

    public var errorDescription: String? {
        switch self {
        case .secretPathExcluded(let p): return "Hard Security Floor blocked excluded secret path: \(p)"
        case .ringViolation(let id): return "E_RING_VIOLATION: Ring 0 subconscious atom (\(id)) cannot leave the local node."
        case .isolatedVaultEgress(let v): return "E_ISOLATED_VAULT_EGRESS: Isolated vault (\(v)) cannot enter Synapse egress."
        case .secretBlockedOnWire(let id): return "E_SECRET_BLOCKED: Residual secret pattern blocked on outbound wire (\(id))."
        case .vectorEgressForbidden: return "E_VECTOR_EGRESS_FORBIDDEN: Raw embedding vectors are never transmitted over Synapse."
        }
    }
}

/// Precompiled fail-closed secret/PII redactor chain (zero per-call regex compile).
public final class RedactorChain: Sendable {
    public static let shared = RedactorChain()

    private struct Rule: Sendable {
        let label: String
        let regex: NSRegularExpression
    }

    private let rules: [Rule]

    private init() {
        let patterns: [(String, String)] = [
            ("[REDACTED:PEM_KEY]", "-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\\s\\S]*?-----END [A-Z0-9 ]*PRIVATE KEY-----"),
            ("[REDACTED:AWS_KEY]", "(?:AKIA|ASIA)[0-9A-Z]{16}"),
            ("[REDACTED:GH_TOKEN]", "(?:ghp_|gho_|github_pat_)[A-Za-z0-9_]{12,}"),
            ("[REDACTED:API_KEY]", "sk-(?:ant-[A-Za-z0-9_-]{8,}|[A-Za-z0-9_-]{16,})"),
            ("[REDACTED:JWT]", "eyJ[A-Za-z0-9_-]{6,}\\.[A-Za-z0-9_-]{6,}\\.[A-Za-z0-9_-]{6,}"),
            ("Bearer [REDACTED:TOKEN]", "Bearer\\s+[A-Za-z0-9._\\-]{12,}"),
        ]
        self.rules = patterns.compactMap { label, pat in
            guard let rx = try? NSRegularExpression(pattern: pat, options: []) else { return nil }
            return Rule(label: label, regex: rx)
        }
    }

    public func redact(_ input: String) -> RedactionResult {
        guard !input.isEmpty else { return RedactionResult(text: input, redactionCount: 0) }
        var current = input
        var total = 0
        for rule in rules {
            let range = NSRange(current.startIndex..<current.endIndex, in: current)
            let matches = rule.regex.numberOfMatches(in: current, options: [], range: range)
            if matches > 0 {
                total += matches
                current = rule.regex.stringByReplacingMatches(in: current, options: [], range: range, withTemplate: rule.label)
            }
        }
        return RedactionResult(text: current, redactionCount: total)
    }

    public func containsSecret(_ input: String) -> Bool {
        let range = NSRange(input.startIndex..<input.endIndex, in: input)
        return rules.contains { $0.regex.firstMatch(in: input, options: [], range: range) != nil }
    }

    /// Gate 2: Path & Username Generalizer for Synapse outbound airlock.
    public func generalizePath(_ rawPath: String, repoSlug: String) -> String {
        if !repoSlug.isEmpty {
            let fullNeedle = "/\(repoSlug)/"
            if let r = rawPath.range(of: fullNeedle) {
                return String(rawPath[r.upperBound...])
            }
            if let leaf = repoSlug.split(separator: "/").last {
                let leafNeedle = "/\(leaf)/"
                if let r = rawPath.range(of: leafNeedle) {
                    return String(rawPath[r.upperBound...])
                }
            }
        }
        for prefix in ["/Users/", "/home/"] {
            if rawPath.hasPrefix(prefix) {
                let rest = rawPath.dropFirst(prefix.count)
                if let slashIdx = rest.firstIndex(of: "/") {
                    return String(rest[rest.index(after: slashIdx)...])
                }
            }
        }
        return rawPath
    }

    public func generalizeText(_ text: String, repoSlug: String) -> String {
        guard text.contains("/Users/") || text.contains("/home/") else { return text }
        let tokens = text.split(separator: " ", omittingEmptySubsequences: false)
        return tokens.map { tok in
            let s = String(tok)
            if s.hasPrefix("/Users/") || s.hasPrefix("/home/") {
                return generalizePath(s, repoSlug: repoSlug)
            }
            return s
        }.joined(separator: " ")
    }
}

// MARK: - OS Secret Store Abstraction (macOS Keychain)

public protocol SecretStoreProtocol: Sendable {
    func setSecret(_ value: String, account: String) throws
    func getSecret(account: String) -> String?
    func deleteSecret(account: String)
}

public final class KeychainSecretStore: SecretStoreProtocol, @unchecked Sendable {
    private let service: String

    public init(service: String = "ai.helms.ferromemories") {
        self.service = service
    }

    public func setSecret(_ value: String, account: String) throws {
        deleteSecret(account: account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    public func getSecret(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    public func deleteSecret(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
