import Foundation

// MARK: - Unified 4-Layer EIP Content-Based MemoryRouter & Shared RouteTrace Simulator

public struct RepoPolicy: Codable, Sendable, Equatable {
    public let repoMatch: String
    public let defaultVault: String
    public let maxRing: TrustRing
    public let synapseChannel: String
    public var ignoreGlobs: [String]

    public init(
        repoMatch: String,
        defaultVault: String,
        maxRing: TrustRing,
        synapseChannel: String,
        ignoreGlobs: [String] = []
    ) {
        self.repoMatch = repoMatch
        self.defaultVault = defaultVault
        self.maxRing = maxRing
        self.synapseChannel = synapseChannel
        self.ignoreGlobs = ignoreGlobs
    }

    enum CodingKeys: String, CodingKey {
        case repoMatch, defaultVault, maxRing, synapseChannel, ignoreGlobs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.repoMatch = try c.decode(String.self, forKey: .repoMatch)
        self.defaultVault = try c.decode(String.self, forKey: .defaultVault)
        self.maxRing = try c.decode(TrustRing.self, forKey: .maxRing)
        self.synapseChannel = try c.decode(String.self, forKey: .synapseChannel)
        self.ignoreGlobs = try c.decodeIfPresent([String].self, forKey: .ignoreGlobs) ?? []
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
    public var remoteUrl: String
    public var pathGlob: String
    public var atomKind: String
    public var tag: String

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
        isolated: Bool = false,
        remoteUrl: String = "",
        pathGlob: String = "",
        atomKind: String = "",
        tag: String = ""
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
        self.remoteUrl = remoteUrl
        self.pathGlob = pathGlob
        self.atomKind = atomKind
        self.tag = tag
    }

    enum CodingKeys: String, CodingKey {
        case id, gitOrg, pathContains, branch, harness, vaultId, ring, retentionTtlDays, airlockMode, isolated
        case remoteUrl, pathGlob, atomKind, tag
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.gitOrg = try c.decodeIfPresent(String.self, forKey: .gitOrg) ?? ""
        self.pathContains = try c.decodeIfPresent(String.self, forKey: .pathContains) ?? ""
        self.branch = try c.decodeIfPresent(String.self, forKey: .branch) ?? ""
        self.harness = try c.decodeIfPresent(String.self, forKey: .harness) ?? ""
        self.vaultId = try c.decode(String.self, forKey: .vaultId)
        self.ring = try c.decode(TrustRing.self, forKey: .ring)
        self.retentionTtlDays = try c.decodeIfPresent(Int.self, forKey: .retentionTtlDays) ?? 90
        self.airlockMode = try c.decodeIfPresent(AirlockMode.self, forKey: .airlockMode) ?? .dailyReview
        self.isolated = try c.decodeIfPresent(Bool.self, forKey: .isolated) ?? false
        self.remoteUrl = try c.decodeIfPresent(String.self, forKey: .remoteUrl) ?? ""
        self.pathGlob = try c.decodeIfPresent(String.self, forKey: .pathGlob) ?? ""
        self.atomKind = try c.decodeIfPresent(String.self, forKey: .atomKind) ?? ""
        self.tag = try c.decodeIfPresent(String.self, forKey: .tag) ?? ""
    }
}

extension RouteRule {
    /// A rule without any condition speaks for everything else. It gives defaults, but it limits nothing.
    public var isCatchAll: Bool {
        [gitOrg, pathContains, branch, harness, remoteUrl, pathGlob, atomKind, tag].allSatisfy(\.isEmpty)
    }
}

/// Where the rules put a memory.
public struct Placement: Sendable, Equatable {
    /// What applies when nobody chose.
    public let vaultId: String
    public let ring: TrustRing
    /// As far as the memory may travel, whoever chose.
    public let limit: TrustRing
    /// The rule that decided, if one of the user's rules did.
    public let ruleID: String?
    public var isIsolated: Bool { MemoryRouter.isIsolatedVault(vaultId) }

    /// The same memory, moved closer if it goes further than the rules allow.
    public func limiting(_ atom: MemoryAtom) -> MemoryAtom {
        var copy = atom
        if copy.ring.rawValue > limit.rawValue { copy.ring = limit }
        if isIsolated { copy.vaultId = vaultId }
        return copy
    }
}

/// What the person or agent left open when saving a memory.
public enum PlacementField: Sendable, Hashable {
    case vault, ring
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
        let low = path.lowercased().replacingOccurrences(of: "\\", with: "/")
        let base = (path as NSString).lastPathComponent.lowercased()
        if base == ".env" || base.hasPrefix(".env.") || low.contains("/.env") { return true }
        if base.hasSuffix(".pem") || base.hasSuffix(".key") || base == "id_rsa" || base == "id_ed25519" { return true }
        if low.contains("/.git/") || low.hasPrefix(".git/") { return true }
        if base == "credentials.json" || base == ".npmrc" || base == ".netrc" { return true }
        if low.contains("/.aws/credentials") || low.hasPrefix(".aws/credentials") { return true }
        if low.contains("/.kube/config") || low.hasPrefix(".kube/config") { return true }
        if base.hasPrefix("service-account") && base.hasSuffix(".json") { return true }
        if base == "agents.md" || base == "claude.md" || low.contains("/.claude/rules/") || low.contains("/.agents/rules/") { return true }
        return false
    }

    public static func isIsolatedVault(_ vaultId: String) -> Bool {
        vaultId.lowercased().contains("isolated")
    }

    /// Isolation is part of the name of a vault, so a memory stays isolated after its rule is gone.
    public static func isolatedVaultID(_ name: String) -> String {
        isIsolatedVault(name) ? name : "isolated-\(name.isEmpty ? "client" : name)"
    }

    /// Where this memory belongs. Of several files, the one with the strictest rule decides.
    public func placement(of atom: MemoryAtom, branch: String = "") throws -> Placement {
        let org = atom.repoSlug.split(separator: "/").first.map(String.init) ?? ""
        let placements = try (atom.citedPaths.isEmpty ? [""] : atom.citedPaths).map { path in
            let trace = routeExplain(path: path, gitOrg: org, branch: branch, harness: atom.harnessId, kind: atom.kind, remoteUrl: atom.repoSlug)
            guard !trace.blocked else {
                throw trace.matchedLayer == "ignore_policy" ? GuardedPipelineError.pathIgnored(path) : .secretPathExcluded(path)
            }
            let ring = TrustRing(rawValue: trace.ring) ?? .ring0Subconscious
            let rule = userRules.first { $0.id == trace.matchedRuleId }
            let policy = repoPolicies.first { path.contains($0.repoMatch) || atom.repoSlug.contains($0.repoMatch) }
            let isLimit = trace.matchedLayer == "user_rule" && rule?.isCatchAll != true
            return Placement(vaultId: trace.vaultId, ring: ring, limit: isLimit ? ring : policy?.maxRing ?? .ring3Ecosystem, ruleID: rule?.id)
        }
        return placements.min { a, b in
            (a.isIsolated ? 0 : 1, a.limit.rawValue, a.ring.rawValue) < (b.isIsolated ? 0 : 1, b.limit.rawValue, b.ring.rawValue)
        } ?? Placement(vaultId: "personal", ring: .ring1Personal, limit: .ring3Ecosystem, ruleID: nil)
    }

    /// Returns a router enriched with `<repoRoot>/.ferro-memories.toml` and `<repoRoot>/.memoriesignore`.
    public static func loadWithRepoPolicy(repoRoot: URL, base: MemoryRouter = .default) -> MemoryRouter {
        guard let loaded = TomlPolicyParser.loadRepoPolicy(from: repoRoot) else { return base }
        var copy = base
        copy.repoPolicies.removeAll { $0.repoMatch == loaded.policy.repoMatch }
        copy.repoPolicies.insert(loaded.policy, at: 0)
        if !loaded.rules.isEmpty {
            let existingIds = Set(loaded.rules.map(\.id))
            copy.userRules.removeAll { existingIds.contains($0.id) }
            copy.userRules.insert(contentsOf: loaded.rules, at: 0)
        }
        return copy
    }

    public mutating func addRule(_ rule: RouteRule, at index: Int = 0) {
        userRules.removeAll { $0.id == rule.id }
        let clamped = max(0, min(index, userRules.count))
        userRules.insert(rule, at: clamped)
    }

    public mutating func updateRule(_ rule: RouteRule) -> Bool {
        guard let idx = userRules.firstIndex(where: { $0.id == rule.id }) else { return false }
        userRules[idx] = rule
        return true
    }

    public mutating func moveRule(from sourceIndex: Int, to destinationIndex: Int) -> Bool {
        guard userRules.indices.contains(sourceIndex),
              destinationIndex >= 0,
              destinationIndex < userRules.count else {
            return false
        }
        if sourceIndex == destinationIndex { return true }
        let item = userRules.remove(at: sourceIndex)
        userRules.insert(item, at: destinationIndex)
        return true
    }

    @discardableResult
    public mutating func removeRule(id: String) -> Bool {
        let before = userRules.count
        userRules.removeAll { $0.id == id }
        return userRules.count < before
    }

    public func routeExplain(
        path: String,
        gitOrg: String = "Helms-AI",
        branch: String = "develop",
        harness: String = "claude",
        kind: AtomKind = .fixPlaybook,
        remoteUrl: String = "",
        tags: [String] = [],
        ignoreGlobs: [String] = []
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

        var combinedIgnore = ignoreGlobs
        if let policy = repoPolicies.first(where: { path.contains($0.repoMatch) || remoteUrl.contains($0.repoMatch) }) {
            matchedLayer = "in_repo_policy"
            matchedRuleId = ".ferro-memories.toml"
            vaultId = policy.defaultVault
            maxRing = policy.maxRing
            ring = policy.maxRing
            combinedIgnore.append(contentsOf: policy.ignoreGlobs)
            steps.append("L2 .ferro-memories.toml: matched default_vault=\(vaultId), max_ring=\(maxRing.rawValue)")
        }

        if !combinedIgnore.isEmpty && TomlPolicyParser.isIgnored(path: path, patterns: combinedIgnore) {
            steps.append("L2 .memoriesignore: BLOCKED (matched ignore_globs / .memoriesignore pattern)")
            return RouteTrace(
                schemaVersion: 1,
                path: path,
                matchedLayer: "ignore_policy",
                matchedRuleId: ".memoriesignore",
                vaultId: "none",
                ring: 0,
                retentionTtlDays: 0,
                airlockMode: AirlockMode.blocked.rawValue,
                blocked: true,
                blockedReason: "E_PATH_IGNORED",
                steps: steps
            )
        }

        let tagSet = Set(tags.map { $0.lowercased() })
        for rule in userRules {
            let orgOk = rule.gitOrg.isEmpty || rule.gitOrg.caseInsensitiveCompare(gitOrg) == .orderedSame
            let remoteOk = rule.remoteUrl.isEmpty || remoteUrl.localizedCaseInsensitiveContains(rule.remoteUrl)
            let pathOk = rule.pathContains.isEmpty || path.contains(rule.pathContains)
            let globOk = rule.pathGlob.isEmpty || TomlPolicyParser.matchesGlob(pattern: rule.pathGlob, path: path)
            let brOk = rule.branch.isEmpty || TomlPolicyParser.matchesGlob(pattern: rule.branch, path: branch) || rule.branch == branch
            let harOk = rule.harness.isEmpty || rule.harness.caseInsensitiveCompare(harness) == .orderedSame
            let kindOk = rule.atomKind.isEmpty || rule.atomKind.caseInsensitiveCompare(kind.rawValue) == .orderedSame
            let tagOk = rule.tag.isEmpty || tagSet.contains(rule.tag.lowercased())
            if orgOk && remoteOk && pathOk && globOk && brOk && harOk && kindOk && tagOk {
                ring = rule.isolated ? .ring0Subconscious : TrustRing(rawValue: min(rule.ring.rawValue, maxRing.rawValue)) ?? .ring0Subconscious
                // The project's own default vault is closer than a rule for everything else.
                if rule.isCatchAll && matchedLayer == "in_repo_policy" { break }
                matchedLayer = "user_rule"
                matchedRuleId = rule.id
                vaultId = rule.isolated ? Self.isolatedVaultID(rule.vaultId) : rule.vaultId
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
