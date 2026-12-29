import Foundation

// MARK: - Unified 4-Layer EIP Content-Based MemoryRouter & Shared RouteTrace Simulator

public struct RepoPolicy: Codable, Sendable, Equatable {
    public let repoMatch: String
    public let defaultVault: String
    public let maxRing: TrustRing
    public let synapseChannel: String

    public init(repoMatch: String, defaultVault: String, maxRing: TrustRing, synapseChannel: String) {
        self.repoMatch = repoMatch
        self.defaultVault = defaultVault
        self.maxRing = maxRing
        self.synapseChannel = synapseChannel
    }
}

public struct RouteRule: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public var gitOrg: String
    public var pathContains: String
    public var branch: String
    public var harness: String
    public var vaultId: String
    public var ring: TrustRing
    public var retentionTtlDays: Int
    public var airlockMode: AirlockMode
    public var isolated: Bool

    public init(
        id: String,
        gitOrg: String = "",
        pathContains: String = "",
        branch: String = "",
        harness: String = "",
        vaultId: String,
        ring: TrustRing,
        retentionTtlDays: Int = 90,
        airlockMode: AirlockMode = .dailyReview,
        isolated: Bool = false
    ) {
        self.id = id
        self.gitOrg = gitOrg
        self.pathContains = pathContains
        self.branch = branch
        self.harness = harness
        self.vaultId = vaultId
        self.ring = ring
        self.retentionTtlDays = retentionTtlDays
        self.airlockMode = airlockMode
        self.isolated = isolated
    }
}

public struct RouteTrace: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let path: String
    public let matchedLayer: String
    public let matchedRuleId: String
    public let vaultId: String
    public let ring: Int
    public let retentionTtlDays: Int
    public let airlockMode: String
    public let blocked: Bool
    public let blockedReason: String
    public let steps: [String]

    enum CodingKeys: String, CodingKey {
        case path, ring, blocked, steps
        case schemaVersion = "schema_version"
        case matchedLayer = "matched_layer"
        case matchedRuleId = "matched_rule_id"
        case vaultId = "vault_id"
        case retentionTtlDays = "retention_ttl_days"
        case airlockMode = "airlock_mode"
        case blockedReason = "blocked_reason"
    }
}

public struct MemoryRouter: Codable, Sendable, Equatable {
    public var repoPolicies: [RepoPolicy]
    public var userRules: [RouteRule]

    public init(repoPolicies: [RepoPolicy], userRules: [RouteRule]) {
        self.repoPolicies = repoPolicies
        self.userRules = userRules
    }

    public static let `default` = MemoryRouter(
        repoPolicies: [
            RepoPolicy(
                repoMatch: "ferro-memories",
                defaultVault: "helms-ai",
                maxRing: .ring2Team,
                synapseChannel: "helms-ai/ferro-memories"
            ),
        ],
        userRules: [
            RouteRule(
                id: "rule_clients_isolated",
                pathContains: "clients/",
                vaultId: "isolated-client",
                ring: .ring0Subconscious,
                retentionTtlDays: 30,
                airlockMode: .localOnly,
                isolated: true
            ),
            RouteRule(
                id: "rule_helms_org",
                gitOrg: "Helms-AI",
                vaultId: "helms-ai",
                ring: .ring2Team,
                retentionTtlDays: 90,
                airlockMode: .dailyReview,
                isolated: false
            ),
            RouteRule(
                id: "rule_personal_default",
                vaultId: "personal",
                ring: .ring1Personal,
                retentionTtlDays: 180,
                airlockMode: .dailyReview,
                isolated: false
            ),
        ]
    )

    public static func isHardExcludedPath(_ path: String) -> Bool {
        let low = path.lowercased()
        let base = (path as NSString).lastPathComponent.lowercased()
        if base == ".env" || base.hasPrefix(".env.") || low.contains("/.env") { return true }
        if base.hasSuffix(".pem") || base.hasSuffix(".key") || base == "id_rsa" || base == "id_ed25519" { return true }
        if low.contains("/.git/") || low.hasPrefix(".git/") { return true }
        if base == "credentials.json" || base == ".npmrc" { return true }
        if base == "agents.md" || base == "claude.md" || low.contains("/.claude/rules/") || low.contains("/.agents/rules/") { return true }
        return false
    }

    public static func isIsolatedVault(_ vaultId: String) -> Bool {
        vaultId.lowercased().contains("isolated")
    }

    public func routeExplain(
        path: String,
        gitOrg: String = "Helms-AI",
        branch: String = "develop",
        harness: String = "claude",
        kind: AtomKind = .fixPlaybook
    ) -> RouteTrace {
        var steps: [String] = []
        if Self.isHardExcludedPath(path) {
            steps.append("L1 HardSecurityFloor: BLOCKED (excluded secret/credentials/.git/projection path)")
            return RouteTrace(
                schemaVersion: 1,
                path: path,
                matchedLayer: "hard_security_floor",
                matchedRuleId: "floor_secret_path",
                vaultId: "none",
                ring: 0,
                retentionTtlDays: 0,
                airlockMode: AirlockMode.blocked.rawValue,
                blocked: true,
                blockedReason: "E_SECRET_PATH_EXCLUDED",
                steps: steps
            )
        }
        steps.append("L1 HardSecurityFloor: PASS (no excluded secret path or credential pattern)")

        var matchedLayer = "default"
        var matchedRuleId = "default_local"
        var vaultId = "personal"
        var ring = TrustRing.ring1Personal
        var maxRing = TrustRing.ring2Team
        var ttl = 90
        var airlock = AirlockMode.dailyReview

        if let policy = repoPolicies.first(where: { path.contains($0.repoMatch) }) {
            matchedLayer = "in_repo_policy"
            matchedRuleId = ".ferro-memories.toml"
            vaultId = policy.defaultVault
            maxRing = policy.maxRing
            ring = policy.maxRing
            steps.append("L2 .ferro-memories.toml: matched default_vault=\(vaultId), max_ring=\(maxRing.rawValue)")
        }

        for rule in userRules {
            let orgOk = rule.gitOrg.isEmpty || rule.gitOrg.caseInsensitiveCompare(gitOrg) == .orderedSame
            let pathOk = rule.pathContains.isEmpty || path.contains(rule.pathContains)
            let brOk = rule.branch.isEmpty || rule.branch == branch
            let harOk = rule.harness.isEmpty || rule.harness == harness
            if orgOk && pathOk && brOk && harOk {
                matchedLayer = "user_rule"
                matchedRuleId = rule.id
                vaultId = rule.vaultId
                ring = TrustRing(rawValue: min(rule.ring.rawValue, maxRing.rawValue)) ?? .ring0Subconscious
                ttl = rule.retentionTtlDays
                airlock = rule.airlockMode
                steps.append("L3 UserRule[\(rule.id)]: vault=\(vaultId) ring=\(ring.rawValue) airlock=\(airlock.rawValue)")
                break
            }
        }

        let isolated = Self.isIsolatedVault(vaultId)
        steps.append("L4 LensCheck: atom_kind=\(kind.rawValue) isolated=\(isolated)")
        return RouteTrace(
            schemaVersion: 1,
            path: path,
            matchedLayer: matchedLayer,
            matchedRuleId: matchedRuleId,
            vaultId: vaultId,
            ring: ring.rawValue,
            retentionTtlDays: ttl,
            airlockMode: airlock.rawValue,
            blocked: false,
            blockedReason: "",
            steps: steps
        )
    }

    public static func isAtomVisible(_ atom: MemoryAtom, lens: ContextLens, activeVault: String, activeRepo: String) -> Bool {
        let iso = isIsolatedVault(atom.vaultId)
        if lens == .isolated {
            return atom.vaultId == activeVault
        }
        if iso { return false }
        switch lens {
        case .repoOnly:
            return atom.repoSlug == activeRepo
        case .vault:
            return atom.vaultId == activeVault
        case .allWork:
            return atom.vaultId != "personal"
        case .auto:
            return true
        case .isolated:
            return atom.vaultId == activeVault
        }
    }
}
