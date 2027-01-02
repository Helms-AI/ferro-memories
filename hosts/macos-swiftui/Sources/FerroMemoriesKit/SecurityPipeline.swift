import Foundation
import os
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
    case pathIgnored(String)
    case ringViolation(String)
    case isolatedVaultEgress(String)
    case secretBlockedOnWire(String)
    case vectorEgressForbidden

    public var code: String {
        switch self {
        case .secretPathExcluded: return "E_SECRET_PATH_EXCLUDED"
        case .pathIgnored: return "E_PATH_IGNORED"
        case .ringViolation: return "E_RING_VIOLATION"
        case .isolatedVaultEgress: return "E_ISOLATED_VAULT_EGRESS"
        case .secretBlockedOnWire: return "E_SECRET_BLOCKED"
        case .vectorEgressForbidden: return "E_VECTOR_EGRESS_FORBIDDEN"
        }
    }

    public var errorDescription: String? {
        switch self {
        case .secretPathExcluded(let p): return "Hard Security Floor blocked excluded secret path: \(p)"
        case .pathIgnored(let p): return "The project's .memoriesignore or .ferro-memories.toml keeps this path out of memory: \(p)"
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
    private let assignmentRegex: NSRegularExpression?
    private let entropyThreshold: Double = 3.4

    private init() {
        let patterns: [(String, String)] = [
            // Private keys (PEM, SSH, PGP, encrypted)
            ("[REDACTED:PEM_KEY]", "-----BEGIN [A-Z0-9 ]*PRIVATE KEY(?: BLOCK)?-----[\\s\\S]*?(?:-----END [A-Z0-9 ]*PRIVATE KEY(?: BLOCK)?-----|$)"),
            // GCP service-account JSON private_key field
            ("\"private_key\": \"[REDACTED:GCP_KEY]\"", "\"private_key\"\\s*:\\s*\"(?!\\[REDACTED:)(?:\\\\.|[^\"\\\\]){16,}\""),
            // AWS access key IDs
            ("[REDACTED:AWS_KEY]", "(?:AKIA|ASIA)[0-9A-Z]{16}"),
            // AWS secret access key assignments
            ("$1[REDACTED:AWS_SECRET]$3", "(?i)(aws_secret_access_key\\s*[:=]\\s*['\"]?)(?!\\[REDACTED:)([A-Za-z0-9/+=]{32,48})(['\"]?)"),
            // GitHub tokens
            ("[REDACTED:GH_TOKEN]", "(?:ghp_|gho_|ghu_|ghs_|ghr_|github_pat_)[A-Za-z0-9_]{12,}"),
            // Stripe live/restricted/webhook keys
            ("[REDACTED:STRIPE_KEY]", "(?:sk_live_|rk_live_|whsec_)[A-Za-z0-9_]{12,}"),
            // Slack bot/app/user/refresh/session tokens
            ("[REDACTED:SLACK_TOKEN]", "xox[baprs]-[A-Za-z0-9-]{10,}"),
            // OpenAI / Anthropic style API keys
            ("[REDACTED:API_KEY]", "sk-(?:ant-[A-Za-z0-9_-]{8,}|[A-Za-z0-9_-]{16,})"),
            // JWTs
            ("[REDACTED:JWT]", "eyJ[A-Za-z0-9_-]{6,}\\.[A-Za-z0-9_-]{6,}\\.[A-Za-z0-9_-]{6,}"),
            // Bearer tokens
            ("Bearer [REDACTED:TOKEN]", "Bearer\\s+(?!\\[REDACTED:)[A-Za-z0-9._\\-]{12,}"),
            // Database & broker URIs with embedded passwords
            ("$1://[REDACTED:DB_CREDENTIALS]@", "(?i)(postgres(?:ql)?|mysql|mongodb(?:\\+srv)?|redis(?:s)?|amqp(?:s)?)://(?!\\[REDACTED:)[^:\\s/]+:[^@\\s/]+@"),
            // .netrc password tokens
            ("$1[REDACTED:NETRC_PASSWORD]", "(?i)\\b(password\\s+)(?!\\[REDACTED:)([^\\s'\"]{6,})"),
        ]
        self.rules = patterns.compactMap { label, pat in
            guard let rx = try? NSRegularExpression(pattern: pat, options: []) else { return nil }
            return Rule(label: label, regex: rx)
        }
        self.assignmentRegex = try? NSRegularExpression(
            pattern: "(?i)\\b((?:api_?key|access_?token|auth_?token|client_?secret|secret|token|password|passwd)\\s*[:=]\\s*['\"]?)(?!\\[REDACTED:)([^\\s'\",;]{16,})(['\"]?)",
            options: []
        )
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
        if let rx = assignmentRegex {
            let range = NSRange(current.startIndex..<current.endIndex, in: current)
            let matches = rx.matches(in: current, options: [], range: range)
            if !matches.isEmpty {
                var mutable = current
                for match in matches.reversed() {
                    guard match.numberOfRanges >= 4,
                          let valRange = Range(match.range(at: 2), in: mutable),
                          let fullRange = Range(match.range, in: mutable),
                          let prefixRange = Range(match.range(at: 1), in: mutable),
                          let suffixRange = Range(match.range(at: 3), in: mutable) else {
                        continue
                    }
                    let candidate = String(mutable[valRange])
                    if candidate.hasPrefix("[REDACTED:") { continue }
                    if Self.shannonEntropy(candidate) >= entropyThreshold {
                        let replacement = "\(mutable[prefixRange])[REDACTED:HIGH_ENTROPY]\(mutable[suffixRange])"
                        mutable.replaceSubrange(fullRange, with: replacement)
                        total += 1
                    }
                }
                current = mutable
            }
        }
        return RedactionResult(text: current, redactionCount: total)
    }

    public func containsSecret(_ input: String) -> Bool {
        let range = NSRange(input.startIndex..<input.endIndex, in: input)
        if rules.contains(where: { $0.regex.firstMatch(in: input, options: [], range: range) != nil }) {
            return true
        }
        if let rx = assignmentRegex {
            let matches = rx.matches(in: input, options: [], range: range)
            for match in matches where match.numberOfRanges >= 3 {
                if let valRange = Range(match.range(at: 2), in: input) {
                    let candidate = String(input[valRange])
                    if !candidate.hasPrefix("[REDACTED:") && Self.shannonEntropy(candidate) >= entropyThreshold {
                        return true
                    }
                }
            }
        }
        return false
    }

    /// Shannon entropy in bits per character for secret-assignment detection.
    public static func shannonEntropy(_ text: String) -> Double {
        let scalars = Array(text.utf8)
        guard !scalars.isEmpty else { return 0.0 }
        var counts: [UInt8: Int] = [:]
        counts.reserveCapacity(min(scalars.count, 64))
        for b in scalars { counts[b, default: 0] += 1 }
        let total = Double(scalars.count)
        var entropy = 0.0
        for (_, count) in counts {
            let p = Double(count) / total
            entropy -= p * log2(p)
        }
        return entropy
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
                return "~"
            }
        }
        return rawPath
    }

    public func generalizeText(_ text: String, repoSlug: String) -> String {
        // Anywhere in the text: in quotes, brackets, backticks, after "=" or in a file address.
        text.replacing(#/(^|[^A-Za-z0-9_.\-])(/(?:Users|home)/[^\s`"'()\[\]{}<>,;]+)/#) { match in
            "\(match.output.1)\(generalizePath(String(match.output.2), repoSlug: repoSlug))"
        }
    }
}

// MARK: - OS Secret Store Abstraction (macOS Keychain)

public protocol SecretStoreProtocol: Sendable {
    func setSecret(_ value: String, account: String) throws
    func getSecret(account: String) -> String?
    func hasSecret(account: String) -> Bool
    func deleteSecret(account: String)
}

public extension SecretStoreProtocol {
    func hasSecret(account: String) -> Bool {
        getSecret(account: account) != nil
    }
}

public final class KeychainSecretStore: SecretStoreProtocol, @unchecked Sendable {
    private let service: String
    private let useInMemory: Bool
    private static let testStorage = OSAllocatedUnfairLock(initialState: [String: String]())

    private static var shouldUseInMemoryFallback: Bool {
        let env = ProcessInfo.processInfo.environment
        if env["FERRO_MEMORIES_KEYCHAIN_IN_MEMORY"] == "1" { return true }
        if env["XCTestConfigurationFilePath"] != nil { return true }
        return NSClassFromString("XCTestCase") != nil
    }

    public init(service: String = "ai.helms.ferromemories") {
        self.service = service
        self.useInMemory = Self.shouldUseInMemoryFallback
    }

    private func storageKey(_ account: String) -> String {
        "\(service)::\(account)"
    }

    public func setSecret(_ value: String, account: String) throws {
        if useInMemory {
            let key = storageKey(account)
            Self.testStorage.withLock { $0[key] = value }
            return
        }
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

    /// Checks whether an item exists via metadata attributes only (`kSecReturnAttributes: true`),
    /// avoiding decryption / Keychain ACL password prompts during UI status checks.
    public func hasSecret(account: String) -> Bool {
        if useInMemory {
            let key = storageKey(account)
            return Self.testStorage.withLock { $0[key] != nil }
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    public func getSecret(account: String) -> String? {
        if useInMemory {
            let key = storageKey(account)
            return Self.testStorage.withLock { $0[key] }
        }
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
        if useInMemory {
            let key = storageKey(account)
            Self.testStorage.withLock { _ = $0.removeValue(forKey: key) }
            return
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
