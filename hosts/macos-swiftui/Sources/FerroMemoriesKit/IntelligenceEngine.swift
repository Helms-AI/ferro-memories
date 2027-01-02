import Foundation

// MARK: - Intelligence Contracts, Adaptive Engine Tuning Policy, Admission, Salience, Hygiene & Benchmark Suite

public enum QueryIntent: String, Codable, Sendable, CaseIterable, Identifiable {
    case exactCode = "exact_code"
    case errorDebug = "error_debug"
    case pathLookup = "path_lookup"
    case conceptualDesign = "conceptual_design"
    case repoBriefing = "repo_briefing"

    public var id: String { rawValue }
}

public struct RrfWeightVector: Codable, Sendable, Equatable {
    public var bm25: Double
    public var dense: Double
    public var graph: Double
    public var freshness: Double
    public var trust: Double
    public var hebbian: Double
    public var recency: Double

    public init(
        bm25: Double,
        dense: Double,
        graph: Double,
        freshness: Double,
        trust: Double,
        hebbian: Double,
        recency: Double
    ) {
        self.bm25 = bm25
        self.dense = dense
        self.graph = graph
        self.freshness = freshness
        self.trust = trust
        self.hebbian = hebbian
        self.recency = recency
    }

    public func clamped() -> RrfWeightVector {
        var b = max(0.05, min(0.80, bm25))
        var d = max(0.02, min(0.60, dense))
        var g = max(0.02, min(0.45, graph))
        let f = max(0.70, min(1.00, freshness)) // Trap 2 floor: never weaken stale/orphaned demotion
        var t = max(0.02, min(0.35, trust))
        var h = max(0.00, min(0.25, hebbian))
        var r = max(0.00, min(0.20, recency))

        let sum = b + d + g + t + h + r
        if sum > 0.0 {
            b /= sum
            d /= sum
            g /= sum
            t /= sum
            h /= sum
            r /= sum
        }
        return RrfWeightVector(bm25: b, dense: d, graph: g, freshness: f, trust: t, hebbian: h, recency: r)
    }
}

public struct Bm25FieldWeights: Codable, Sendable, Equatable {
    public var errorSig: Double
    public var citedPath: Double
    public var title: Double
    public var summary: Double
    public var body: Double

    public init(errorSig: Double = 4.0, citedPath: Double = 3.0, title: Double = 3.0, summary: Double = 2.0, body: Double = 1.0) {
        self.errorSig = errorSig
        self.citedPath = citedPath
        self.title = title
        self.summary = summary
        self.body = body
    }

    public func clamped() -> Bm25FieldWeights {
        Bm25FieldWeights(
            errorSig: max(1.0, min(8.0, errorSig)),
            citedPath: max(1.0, min(7.0, citedPath)),
            title: max(1.5, min(6.0, title)),
            summary: max(0.8, min(4.0, summary)),
            body: max(0.2, min(2.5, body))
        )
    }
}

public struct EngineTuningPolicy: Codable, Sendable, Equatable {
    public var version: Int
    public var bm25FieldWeights: Bm25FieldWeights
    public var rrfWeightsByIntent: [String: RrfWeightVector]
    public var decayHalfLifeDaysByKind: [String: Double]
    public var hebbianLearningRate: Double
    public var admissionMinSignalScore: Double
    public var admissionMaxNoiseScore: Double
    public var nearDuplicateThreshold: Double
    public var mmrDiversityLambda: Double
    public var spreadingActivationMaxHops: Int
    public var denseVectorMinSalience: Double
    public var autoOptimizeIntervalOps: Int
    public var frozen: Bool

    public static let baseline: EngineTuningPolicy = EngineTuningPolicy(
        version: 1,
        bm25FieldWeights: Bm25FieldWeights(errorSig: 4.0, citedPath: 3.0, title: 3.0, summary: 2.0, body: 1.0),
        rrfWeightsByIntent: [
            QueryIntent.exactCode.rawValue: RrfWeightVector(bm25: 0.56, dense: 0.14, graph: 0.12, freshness: 1.0, trust: 0.08, hebbian: 0.06, recency: 0.04),
            QueryIntent.errorDebug.rawValue: RrfWeightVector(bm25: 0.50, dense: 0.18, graph: 0.14, freshness: 1.0, trust: 0.08, hebbian: 0.06, recency: 0.04),
            QueryIntent.pathLookup.rawValue: RrfWeightVector(bm25: 0.52, dense: 0.10, graph: 0.22, freshness: 1.0, trust: 0.08, hebbian: 0.05, recency: 0.03),
            QueryIntent.conceptualDesign.rawValue: RrfWeightVector(bm25: 0.34, dense: 0.34, graph: 0.14, freshness: 1.0, trust: 0.09, hebbian: 0.06, recency: 0.03),
            QueryIntent.repoBriefing.rawValue: RrfWeightVector(bm25: 0.22, dense: 0.14, graph: 0.34, freshness: 1.0, trust: 0.12, hebbian: 0.10, recency: 0.08),
        ],
        decayHalfLifeDaysByKind: [
            AtomKind.architecture.rawValue: 180.0,
            AtomKind.preference.rawValue: 180.0,
            AtomKind.decision.rawValue: 150.0,
            AtomKind.gotcha.rawValue: 120.0,
            AtomKind.fixPlaybook.rawValue: 90.0,
            AtomKind.openThread.rawValue: 21.0,
        ],
        hebbianLearningRate: 0.12,
        admissionMinSignalScore: 0.38,
        admissionMaxNoiseScore: 0.45,
        nearDuplicateThreshold: 0.78,
        mmrDiversityLambda: 0.78,
        spreadingActivationMaxHops: 1,
        denseVectorMinSalience: 0.25,
        autoOptimizeIntervalOps: 200,
        frozen: false
    )

    public init(
        version: Int = 1,
        bm25FieldWeights: Bm25FieldWeights = .init(),
        rrfWeightsByIntent: [String: RrfWeightVector] = EngineTuningPolicy.baseline.rrfWeightsByIntent,
        decayHalfLifeDaysByKind: [String: Double] = EngineTuningPolicy.baseline.decayHalfLifeDaysByKind,
        hebbianLearningRate: Double = 0.12,
        admissionMinSignalScore: Double = 0.38,
        admissionMaxNoiseScore: Double = 0.45,
        nearDuplicateThreshold: Double = 0.78,
        mmrDiversityLambda: Double = 0.78,
        spreadingActivationMaxHops: Int = 1,
        denseVectorMinSalience: Double = 0.25,
        autoOptimizeIntervalOps: Int = 200,
        frozen: Bool = false
    ) {
        self.version = version
        self.bm25FieldWeights = bm25FieldWeights
        self.rrfWeightsByIntent = rrfWeightsByIntent
        self.decayHalfLifeDaysByKind = decayHalfLifeDaysByKind
        self.hebbianLearningRate = hebbianLearningRate
        self.admissionMinSignalScore = admissionMinSignalScore
        self.admissionMaxNoiseScore = admissionMaxNoiseScore
        self.nearDuplicateThreshold = nearDuplicateThreshold
        self.mmrDiversityLambda = mmrDiversityLambda
        self.spreadingActivationMaxHops = spreadingActivationMaxHops
        self.denseVectorMinSalience = denseVectorMinSalience
        self.autoOptimizeIntervalOps = autoOptimizeIntervalOps
        self.frozen = frozen
    }

    public func weights(for intent: QueryIntent) -> RrfWeightVector {
        let raw = rrfWeightsByIntent[intent.rawValue]
            ?? Self.baseline.rrfWeightsByIntent[intent.rawValue]
            ?? RrfWeightVector(bm25: 0.44, dense: 0.22, graph: 0.16, freshness: 1.0, trust: 0.10, hebbian: 0.05, recency: 0.03)
        return raw.clamped()
    }

    public func halfLifeDays(for kind: AtomKind) -> Double {
        let raw = decayHalfLifeDaysByKind[kind.rawValue]
            ?? Self.baseline.decayHalfLifeDaysByKind[kind.rawValue]
            ?? 90.0
        return max(7.0, min(365.0, raw))
    }

    public func clamped() -> EngineTuningPolicy {
        var clampedRrf: [String: RrfWeightVector] = [:]
        for intent in QueryIntent.allCases {
            let base = rrfWeightsByIntent[intent.rawValue] ?? Self.baseline.rrfWeightsByIntent[intent.rawValue]!
            clampedRrf[intent.rawValue] = base.clamped()
        }
        var clampedDecay: [String: Double] = [:]
        for kind in AtomKind.allCases {
            let base = decayHalfLifeDaysByKind[kind.rawValue] ?? Self.baseline.decayHalfLifeDaysByKind[kind.rawValue]!
            clampedDecay[kind.rawValue] = max(7.0, min(365.0, base))
        }
        return EngineTuningPolicy(
            version: max(1, version),
            bm25FieldWeights: bm25FieldWeights.clamped(),
            rrfWeightsByIntent: clampedRrf,
            decayHalfLifeDaysByKind: clampedDecay,
            hebbianLearningRate: max(0.05, min(0.30, hebbianLearningRate)),
            admissionMinSignalScore: max(0.25, min(0.70, admissionMinSignalScore)),
            admissionMaxNoiseScore: max(0.25, min(0.65, admissionMaxNoiseScore)),
            nearDuplicateThreshold: max(0.60, min(0.92, nearDuplicateThreshold)),
            mmrDiversityLambda: max(0.50, min(0.95, mmrDiversityLambda)),
            spreadingActivationMaxHops: max(1, min(2, spreadingActivationMaxHops)),
            denseVectorMinSalience: max(0.15, min(0.70, denseVectorMinSalience)),
            autoOptimizeIntervalOps: max(50, min(1000, autoOptimizeIntervalOps)),
            frozen: frozen
        )
    }
}

public struct UsageSignalRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let surface: String
    public let eventType: String
    public let query: String
    public let queryClass: String
    public let atomId: String
    public let hitIds: [String]
    public let latencyMs: Double
    public let usedTokens: Int
    public let budgetTokens: Int
    public let createdAt: Date

    public init(
        id: String = "sig_\(UUID().uuidString.prefix(10).lowercased())",
        surface: String,
        eventType: String,
        query: String = "",
        queryClass: String = "",
        atomId: String = "",
        hitIds: [String] = [],
        latencyMs: Double = 0.0,
        usedTokens: Int = 0,
        budgetTokens: Int = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.surface = surface
        self.eventType = eventType
        self.query = query
        self.queryClass = queryClass
        self.atomId = atomId
        self.hitIds = hitIds
        self.latencyMs = latencyMs
        self.usedTokens = usedTokens
        self.budgetTokens = budgetTokens
        self.createdAt = createdAt
    }
}

public struct PolicyRevisionRecord: Codable, Sendable, Equatable, Identifiable {
    public let revision: Int
    public let policy: EngineTuningPolicy
    public let rationale: String
    public let trigger: String
    public let metricsBeforeJson: String
    public let metricsAfterJson: String
    public let active: Bool
    public let frozen: Bool
    public let createdAt: Date

    public var id: Int { revision }

    public init(
        revision: Int = 0,
        policy: EngineTuningPolicy,
        rationale: String,
        trigger: String = "manual",
        metricsBeforeJson: String = "{}",
        metricsAfterJson: String = "{}",
        active: Bool = true,
        frozen: Bool = false,
        createdAt: Date = Date()
    ) {
        self.revision = revision
        self.policy = policy
        self.rationale = rationale
        self.trigger = trigger
        self.metricsBeforeJson = metricsBeforeJson
        self.metricsAfterJson = metricsAfterJson
        self.active = active
        self.frozen = frozen
        self.createdAt = createdAt
    }
}

public struct QuarantinedAtomRecord: Codable, Sendable, Equatable, Identifiable {
    public let atom: MemoryAtom
    public let reason: String
    public let noiseScore: Double
    public let patternSignature: String
    public let quarantinedAt: Date

    public var id: String { atom.id }

    public init(
        atom: MemoryAtom,
        reason: String,
        noiseScore: Double,
        patternSignature: String,
        quarantinedAt: Date = Date()
    ) {
        self.atom = atom
        self.reason = reason
        self.noiseScore = noiseScore
        self.patternSignature = patternSignature
        self.quarantinedAt = quarantinedAt
    }
}

public struct LearnedNoisePattern: Codable, Sendable, Equatable, Identifiable {
    public let signature: String
    public let pattern: String
    public let source: String
    public let hitCount: Int
    public let active: Bool
    public let createdAt: Date

    public var id: String { signature }

    public init(
        signature: String,
        pattern: String,
        source: String = "feedback",
        hitCount: Int = 1,
        active: Bool = true,
        createdAt: Date = Date()
    ) {
        self.signature = signature
        self.pattern = pattern
        self.source = source
        self.hitCount = hitCount
        self.active = active
        self.createdAt = createdAt
    }
}

public struct StorageTelemetrySnapshot: Codable, Sendable, Equatable {
    public let dbBytes: Int64
    public let walBytes: Int64
    public let pageCount: Int
    public let freelistCount: Int
    public let atomsCount: Int
    public let episodesCount: Int
    public let vectorsCount: Int
    public let quarantinedCount: Int
    public let signalsCount: Int

    public init(
        dbBytes: Int64 = 0,
        walBytes: Int64 = 0,
        pageCount: Int = 0,
        freelistCount: Int = 0,
        atomsCount: Int = 0,
        episodesCount: Int = 0,
        vectorsCount: Int = 0,
        quarantinedCount: Int = 0,
        signalsCount: Int = 0
    ) {
        self.dbBytes = dbBytes
        self.walBytes = walBytes
        self.pageCount = pageCount
        self.freelistCount = freelistCount
        self.atomsCount = atomsCount
        self.episodesCount = episodesCount
        self.vectorsCount = vectorsCount
        self.quarantinedCount = quarantinedCount
        self.signalsCount = signalsCount
    }
}

public struct MaintenanceReport: Codable, Sendable, Equatable {
    public let optimizedSqlite: Bool
    public let optimizedFts: Bool
    public let walCheckpointed: Bool
    public let durationMs: Double

    public init(optimizedSqlite: Bool, optimizedFts: Bool, walCheckpointed: Bool, durationMs: Double) {
        self.optimizedSqlite = optimizedSqlite
        self.optimizedFts = optimizedFts
        self.walCheckpointed = walCheckpointed
        self.durationMs = durationMs
    }
}

public struct AdmissionDecision: Codable, Sendable, Equatable {
    public let admitted: Bool
    public let signalScore: Double
    public let noiseScore: Double
    public let reasons: [String]
    public let matchedPattern: String

    public init(admitted: Bool, signalScore: Double, noiseScore: Double, reasons: [String], matchedPattern: String) {
        self.admitted = admitted
        self.signalScore = signalScore
        self.noiseScore = noiseScore
        self.reasons = reasons
        self.matchedPattern = matchedPattern
    }
}

public struct SalienceSnapshot: Codable, Sendable, Equatable, Identifiable {
    public let atomId: String
    public let salience: Double
    public let ctr: Double
    public let impressions: Int
    public let expansions: Int
    public let positiveFeedback: Int
    public let negativeFeedback: Int
    public let graphDegree: Int
    public let tier: String

    public var id: String { atomId }

    public init(
        atomId: String,
        salience: Double,
        ctr: Double,
        impressions: Int,
        expansions: Int,
        positiveFeedback: Int,
        negativeFeedback: Int,
        graphDegree: Int,
        tier: String
    ) {
        self.atomId = atomId
        self.salience = salience
        self.ctr = ctr
        self.impressions = impressions
        self.expansions = expansions
        self.positiveFeedback = positiveFeedback
        self.negativeFeedback = negativeFeedback
        self.graphDegree = graphDegree
        self.tier = tier
    }
}

public struct HygieneCandidate: Codable, Sendable, Equatable, Identifiable {
    public let atomId: String
    public let title: String
    public let category: String
    public let reason: String
    public let noiseScore: Double
    public let salience: Double
    public let duplicateOfId: String?

    public var id: String { atomId }

    public init(
        atomId: String,
        title: String,
        category: String,
        reason: String,
        noiseScore: Double,
        salience: Double,
        duplicateOfId: String? = nil
    ) {
        self.atomId = atomId
        self.title = title
        self.category = category
        self.reason = reason
        self.noiseScore = noiseScore
        self.salience = salience
        self.duplicateOfId = duplicateOfId
    }
}

public struct HygieneAuditReport: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let totalAtoms: Int
    public let healthyCount: Int
    public let noiseCandidates: [HygieneCandidate]
    public let duplicateClusters: [[String]]
    public let staleCandidates: [HygieneCandidate]
    public let supersededCount: Int
    public let quarantinedCount: Int
    public let estimatedNoiseRate: Double
    public let storage: StorageTelemetrySnapshot

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case totalAtoms = "total_atoms"
        case healthyCount = "healthy_count"
        case noiseCandidates = "noise_candidates"
        case duplicateClusters = "duplicate_clusters"
        case staleCandidates = "stale_candidates"
        case supersededCount = "superseded_count"
        case quarantinedCount = "quarantined_count"
        case estimatedNoiseRate = "estimated_noise_rate"
        case storage
    }

    public init(
        schemaVersion: Int = 1,
        totalAtoms: Int,
        healthyCount: Int,
        noiseCandidates: [HygieneCandidate],
        duplicateClusters: [[String]],
        staleCandidates: [HygieneCandidate],
        supersededCount: Int,
        quarantinedCount: Int,
        estimatedNoiseRate: Double,
        storage: StorageTelemetrySnapshot
    ) {
        self.schemaVersion = schemaVersion
        self.totalAtoms = totalAtoms
        self.healthyCount = healthyCount
        self.noiseCandidates = noiseCandidates
        self.duplicateClusters = duplicateClusters
        self.staleCandidates = staleCandidates
        self.supersededCount = supersededCount
        self.quarantinedCount = quarantinedCount
        self.estimatedNoiseRate = estimatedNoiseRate
        self.storage = storage
    }
}

public struct RankingExplanation: Codable, Sendable, Equatable {
    public let query: String
    public let queryIntent: String
    public let atomId: String
    public let policyRevision: Int
    public let policyVersion: Int
    public let weights: RrfWeightVector
    public let scores: ScoreBreakdown
    public let salience: Double
    public let salienceTier: String
}

// MARK: - Query Intent Classifier

public enum QueryIntentClassifier {
    private static let errorRegex = try? NSRegularExpression(
        pattern: "\\b([EG][0-9]{3,4}|ERR_[A-Z0-9_]+|E_[A-Z0-9_]+|EXIT_[0-9]+|SQLITE_[A-Z_]+|CODEGEN_[A-Z_]+|SIGKILL|SIGSEGV|HTTP\\s*5[0-9]{2})\\b",
        options: [.caseInsensitive]
    )
    private static let pathRegex = try? NSRegularExpression(
        pattern: "(?:[A-Za-z0-9._-]+/)+[A-Za-z0-9._-]+\\.[A-Za-z0-9]{1,8}|\\b[A-Za-z0-9._-]+\\.(?:swift|ferro|ts|tsx|js|py|go|rs|toml|json|lock|md|sql|yml|yaml|sh|cs)\\b",
        options: []
    )
    private static let camelOrSnakeRegex = try? NSRegularExpression(
        pattern: "\\b(?:[a-z]+[A-Z][A-Za-z0-9]*|[a-z]+_[a-z0-9_]+)\\b",
        options: []
    )

    public static func classify(_ query: String) -> QueryIntent {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .repoBriefing }
        let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        let low = trimmed.lowercased()

        if let rx = errorRegex, rx.firstMatch(in: trimmed, options: [], range: range) != nil {
            return .errorDebug
        }
        if low.contains("crash") || low.contains("fail") || low.contains("exception") || low.contains("error") || low.contains("exit code") || low.contains("panic") {
            return .errorDebug
        }
        if let rx = pathRegex, rx.firstMatch(in: trimmed, options: [], range: range) != nil {
            return .pathLookup
        }
        if trimmed.contains("`") {
            return .exactCode
        }
        let words = trimmed.split(whereSeparator: \.isWhitespace)
        if let rx = camelOrSnakeRegex, rx.firstMatch(in: trimmed, options: [], range: range) != nil, words.count <= 3 {
            return .exactCode
        }
        if words.count <= 2 {
            return .exactCode
        }
        return .conceptualDesign
    }
}

// MARK: - Multi-Signal Admission Classifier (Pillar A)

public enum MemoryAdmissionClassifier {
    private static let fileReadDumpRegex = try? NSRegularExpression(
        pattern: "(?i)showing lines\\s+\\d+\\s*-\\s*\\d+\\s+of\\s+\\d+",
        options: []
    )
    private static let numberedLineDumpRegex = try? NSRegularExpression(
        pattern: "(?m)^\\s*\\d+\\s*[│|]\\s+",
        options: []
    )
    private static let emptyFixHeaderRegex = try? NSRegularExpression(
        pattern: "(?i)verified fix\\s*\\(\\s*\\)",
        options: []
    )
    private static let tabularCountsRegex = try? NSRegularExpression(
        pattern: "(?:\\b[A-Z]{4,}\\s+\\d+\\s+\\d+){2,}",
        options: []
    )
    private static let clippedCamelPathRegex = try? NSRegularExpression(
        pattern: "^[a-z]{3,12}[A-Z][A-Za-z0-9]*(?:Tests|Kit|Core|App|Service|View)?/",
        options: []
    )
    private static let numberedLogOrFileLineRegex = try? NSRegularExpression(
        pattern: "^\\d{1,6}\\s+(?:#|Warning:|Error:|import\\s|func\\s|struct\\s|class\\s|pub\\s+fn\\s|-\\s+\\*\\*)",
        options: []
    )

    private static let actionableTerms: Set<String> = [
        "fix", "fixes", "fixed", "resolve", "resolved", "root", "cause", "prevent",
        "migration", "migrate", "invariant", "contract", "schema", "regression",
        "replace", "pin", "pinned", "verify", "verified", "policy", "guard",
        "enforce", "redaction", "redacted", "atomic", "rollback", "clamp",
        "dedup", "duplicate", "stale", "freshness", "cache", "timeout", "deadlock",
        "signature", "notarize", "keychain", "boundary", "permission", "sqlite",
        "wal", "fts5", "bookmark", "offset", "cursor", "hook", "mcp", "cli",
        "canonical", "realpath", "fsevents", "symlink", "isolation", "ring",
        "decision", "architecture", "preference", "merkle", "blake3", "ed25519",
        "synapse", "worktree", "worktrees", "prune", "signed", "vectors", "vector",
        "always", "never", "prefer",
    ]

    public static let readOnlyInspectionTools: Set<String> = [
        "read_file", "view_file", "view_file_outline", "view_code_item",
        "grep_search", "grep", "glob", "find_by_name", "list_dir",
        "ls", "cat", "head", "tail", "read",
    ]

    public static func isToolDumpOrWrapper(_ text: String) -> Bool {
        let low = text.lowercased()
        if low.contains("the tool's output was truncated due to being too long") { return true }
        if low.contains("truncated output (original token count:") { return true }
        if low.contains("total output lines:") && low.contains("warning:") { return true }
        if low.contains("<system_message>") || low.contains("</system_message>") { return true }
        if low.contains("script completed wall time") || low.contains("\"chunk_id\"") { return true }
        if low.contains("is still running after ") || low.contains("was moved to the background as task ") { return true }
        if low.contains("command running in background with id:") || low.contains("output is being written to:") { return true }
        if low.contains("you'll receive a notification with the result when it completes") { return true }
        if low.contains("building for debugging...") { return true }
        if text.contains("chars folded]") { return true }
        if let rx = fileReadDumpRegex {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            if rx.firstMatch(in: text, options: [], range: range) != nil { return true }
        }
        return false
    }

    public static func isCleanCitedPath(_ rawPath: String) -> Bool {
        let p = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty else { return false }
        if p.hasPrefix("../") || p.contains("/../") || p == ".." { return false }
        if p.hasPrefix("a/") || p.hasPrefix("b/") { return false }
        if p.contains("…") || p.contains("...") || p.hasSuffix(".origin") { return false }
        if p.hasPrefix("feat/") || p.hasPrefix("fix/") || p.hasPrefix("chore/") || p.hasPrefix("refactor/") || p.hasPrefix("release/") || p.hasPrefix("claude/") {
            let ext = URL(fileURLWithPath: p).pathExtension.lowercased()
            let knownCodeExts: Set<String> = ["swift", "ferro", "ts", "tsx", "js", "jsx", "py", "go", "rs", "md", "json", "toml", "yml", "yaml", "sql", "sh", "cs", "lock"]
            if !knownCodeExts.contains(ext) { return false }
        }
        if let rx = clippedCamelPathRegex {
            let range = NSRange(p.startIndex..<p.endIndex, in: p)
            if rx.firstMatch(in: p, options: [], range: range) != nil {
                // Legitimate prefixes like "ferroMemories" are rare unless starting with known lowercase words.
                let allowedPrefixes = ["my", "src", "app", "lib", "pkg", "web", "api", "ios", "mac", "ferro", "agent", "test", "tests", "docs", "core", "view", "data", "auth", "node"]
                let firstSeg = p.split(separator: "/").first.map { String($0).lowercased() } ?? ""
                let looksClipped = !allowedPrefixes.contains(where: { firstSeg.hasPrefix($0) })
                if looksClipped { return false }
            }
        }
        return true
    }

    public static func normalizedTokenSet(_ text: String) -> Set<String> {
        let stop: Set<String> = ["the", "and", "for", "with", "that", "this", "from", "into", "when", "then", "resolved", "after", "result", "command", "exited", "code", "output", "lines", "file", "verified", "fix", "attempt"]
        return Set(CodeTokenizer.tokenize(text).filter { $0.count >= 3 && !stop.contains($0) })
    }

    public static func tokenJaccard(_ a: Set<String>, _ b: Set<String>) -> Double {
        guard !a.isEmpty && !b.isEmpty else { return 0.0 }
        let (smaller, larger) = a.count <= b.count ? (a, b) : (b, a)
        var inter = 0
        for tok in smaller where larger.contains(tok) {
            inter += 1
        }
        let uni = a.count + b.count - inter
        guard uni > 0 else { return 0.0 }
        return Double(inter) / Double(uni)
    }

    public static func evaluate(
        title: String,
        summary: String,
        body: String = "",
        kind: AtomKind,
        repoSlug: String = "",
        errorSig: String = "",
        citedPaths: [String] = [],
        learnedPatterns: [LearnedNoisePattern] = [],
        existingAtoms: [MemoryAtom] = [],
        policy: EngineTuningPolicy = .baseline
    ) -> AdmissionDecision {
        let safePolicy = policy.clamped()
        let combined = "\(title)\n\(summary)\n\(body)"
        let lowCombined = combined.lowercased()
        let titleRange = NSRange(title.startIndex..<title.endIndex, in: title)
        let fullRange = NSRange(combined.startIndex..<combined.endIndex, in: combined)

        var noiseScore = 0.0
        var signalScore = 0.0
        var reasons: [String] = []
        var matchedPattern = ""

        func flagNoise(_ score: Double, _ pattern: String, _ reason: String) {
            noiseScore += score
            reasons.append(reason)
            if matchedPattern.isEmpty { matchedPattern = pattern }
        }

        // --- Hard Noise Detectors ---
        if let rx = fileReadDumpRegex, rx.firstMatch(in: combined, options: [], range: fullRange) != nil {
            flagNoise(0.85, "file_read_dump", "Source file dump header ('Showing lines X-Y of Z')")
        }
        if let rx = numberedLineDumpRegex, rx.numberOfMatches(in: combined, options: [], range: fullRange) >= 2 {
            flagNoise(0.65, "numbered_line_dump", "Multi-line numbered code dump")
        }
        if lowCombined.contains("the tool's output was truncated due to being too long")
            || lowCombined.contains("truncated output (original token count:")
            || (lowCombined.contains("total output lines:") && lowCombined.contains("warning:")) {
            flagNoise(0.85, "tool_truncation_wrapper", "Tool truncation wrapper noise")
        }
        if lowCombined.contains("<system_message>")
            || lowCombined.contains("</system_message>")
            || lowCombined.contains("script completed wall time")
            || lowCombined.contains("\"chunk_id\"")
            || (lowCombined.contains("created at:") && lowCombined.contains("completed at:")) {
            flagNoise(0.85, "system_or_script_wrapper", "Harness wrapper boilerplate")
        }
        if let rx = emptyFixHeaderRegex, rx.firstMatch(in: title, options: [], range: titleRange) != nil {
            flagNoise(0.60, "empty_fix_header", "Empty error signature in VERIFIED FIX header")
        }
        if let rx = tabularCountsRegex, rx.firstMatch(in: combined, options: [], range: fullRange) != nil {
            flagNoise(0.60, "tabular_stdout_dump", "Raw tabular status/count stdout dump")
        }
        if !citedPaths.isEmpty && citedPaths.allSatisfy({ !isCleanCitedPath($0) }) {
            flagNoise(0.50, "clipped_or_relative_path", "Only clipped or relative-traversal path cited")
        }
        // Raw JSON/diff/background-task noise with empty or punctuation-only summaries
        let trimmedSummary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let summaryAlnumCount = trimmedSummary.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.count
        if summaryAlnumCount < 14 {
            flagNoise(0.85, "empty_or_punctuation_summary", "Summary lacks substantive alphanumeric content")
        } else if lowCombined.contains("is still running after ")
            || lowCombined.contains("moved to the background as task")
            || lowCombined.contains("command running in background with id:")
            || lowCombined.contains("output is being written to:")
            || lowCombined.contains("receive a notification with the result when it completes")
            || trimmedSummary.lowercased().hasPrefix("building for debugging") {
            flagNoise(0.85, "background_task_notice", "Background task or build progress wrapper")
        } else if trimmedSummary.hasPrefix("## ") && (trimmedSummary.contains("...origin") || trimmedSummary.contains(" M ")) {
            flagNoise(0.75, "git_status_dump", "Raw git status listing")
        } else if combined.contains("chars folded]") {
            flagNoise(0.80, "folded_large_dump", "Folded raw tool output dump")
        } else if let rx = numberedLogOrFileLineRegex,
                  rx.firstMatch(in: trimmedSummary, options: [], range: NSRange(trimmedSummary.startIndex..<trimmedSummary.endIndex, in: trimmedSummary)) != nil {
            flagNoise(0.75, "numbered_log_or_file_line", "Numbered log or file-read dump line")
        } else if lowCombined.contains("completed")
            && (lowCombined.contains("success") || lowCombined.contains("failure") || lowCombined.contains("in_progress"))
            && (lowCombined.components(separatedBy: "completed").count - 1 >= 2
                || lowCombined.contains("in_progress")
                || lowCombined.contains("workflow-")) {
            flagNoise(0.75, "ci_run_table_dump", "Raw CI workflow status table dump")
        } else if (trimmedSummary.contains("{\"") || trimmedSummary.contains("{ \""))
            && trimmedSummary.components(separatedBy: "\":").count >= 3 {
            flagNoise(0.75, "embedded_json_payload", "Embedded raw JSON tool status payload")
        } else if (trimmedSummary.hasPrefix("{") || trimmedSummary.hasPrefix("["))
            && trimmedSummary.components(separatedBy: "\":").count >= 3 {
            flagNoise(0.75, "raw_json_stdout", "Raw JSON tool output payload")
        } else if (trimmedSummary.hasPrefix("{") || trimmedSummary.hasPrefix("["))
            && trimmedSummary.components(separatedBy: "\":").count >= 2
            && trimmedSummary.components(separatedBy: ": ").count >= 2 {
            flagNoise(0.75, "raw_json_stdout", "Raw JSON tool output payload")
        } else if trimmedSummary.count < 18 && title.trimmingCharacters(in: .whitespacesAndNewlines).count < 18 {
            flagNoise(0.75, "low_information_body", "Summary and title too short to hold reusable knowledge")
        } else {
            let foldedMarkers = combined.components(separatedBy: "chars folded]").count - 1
            if foldedMarkers >= 1 && (combined.contains("file:///") || combined.contains("Showing lines")) {
                flagNoise(0.55, "folded_stdout_dump", "Folded raw tool output dump")
            }
            let rawTokens = combined.split(whereSeparator: \.isWhitespace)
            if rawTokens.count >= 8 {
                let numericCount = rawTokens.filter { tok in
                    tok.allSatisfy { $0.isNumber || $0 == "." || $0 == "-" || $0 == ":" }
                }.count
                if Double(numericCount) / Double(rawTokens.count) > 0.35 {
                    flagNoise(0.55, "numeric_table_dump", "Over 35% bare numeric tokens (table/log dump)")
                }
            }
            if combined.contains("`") == false && (combined.components(separatedBy: "{").count - 1) >= 4 && (combined.components(separatedBy: "}").count - 1) >= 4 {
                flagNoise(0.40, "raw_json_blob", "Unstructured JSON/code brace blob")
            }
        }
        // Learned user/feedback noise patterns
        for lp in learnedPatterns where lp.active && !lp.pattern.isEmpty {
            if lowCombined.contains(lp.pattern.lowercased()) {
                flagNoise(0.75, "learned:\(lp.signature)", "Matches learned noise pattern '\(lp.pattern)'")
                break
            }
        }
        // Near-duplicate check against active non-superseded atoms in same repo & kind
        if !existingAtoms.isEmpty {
            let candSet = normalizedTokenSet("\(title) \(summary)")
            if candSet.count >= 3 {
                for existing in existingAtoms where existing.supersededBy == nil && existing.kind == kind {
                    if !repoSlug.isEmpty && !existing.repoSlug.isEmpty && existing.repoSlug != repoSlug {
                        continue
                    }
                    let exSet = normalizedTokenSet("\(existing.title) \(existing.summary)")
                    let sim = tokenJaccard(candSet, exSet)
                    if sim >= safePolicy.nearDuplicateThreshold {
                        flagNoise(0.65, "near_duplicate", "Near-duplicate of '\(existing.id)' (jaccard=\(String(format: "%.2f", sim)))")
                        break
                    }
                }
            }
        }

        // --- Positive Signal Detectors ---
        let tokens = normalizedTokenSet("\(title) \(summary) \(body)")
        let cleanPaths = citedPaths.filter { isCleanCitedPath($0) }
        if !errorSig.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !errorSig.contains("()") {
            signalScore += 0.25
        }
        if !cleanPaths.isEmpty {
            signalScore += 0.22
        }
        let actionHits = tokens.intersection(actionableTerms).count
        if actionHits >= 1 {
            signalScore += min(0.32, Double(actionHits) * 0.11)
        }
        if kind == .decision || kind == .architecture || kind == .preference || kind == .gotcha {
            signalScore += 0.18
        } else if kind == .fixPlaybook && (actionHits >= 1 || !errorSig.isEmpty) {
            signalScore += 0.12
        }
        // Lexical richness & coherent length
        if trimmedSummary.count >= 32 && trimmedSummary.count <= 600 && tokens.count >= 6 {
            signalScore += 0.18
        } else if tokens.count >= 4 {
            signalScore += 0.08
        }
        if title.contains("VERIFIED FIX (") && !title.contains("VERIFIED FIX ()") && !cleanPaths.isEmpty {
            signalScore += 0.10
        } else if title.hasPrefix("VERIFIED FIX:") && !title.contains("VERIFIED FIX ()") && trimmedSummary.count >= 20 {
            signalScore += 0.24
        }

        let clampedNoise = min(1.0, max(0.0, noiseScore))
        let clampedSignal = min(1.0, max(0.0, signalScore))
        let admitted = (clampedNoise < safePolicy.admissionMaxNoiseScore) && (clampedSignal >= safePolicy.admissionMinSignalScore)
        if admitted && reasons.isEmpty {
            reasons.append("High-signal reusable engineering memory")
        }
        return AdmissionDecision(
            admitted: admitted,
            signalScore: clampedSignal,
            noiseScore: clampedNoise,
            reasons: reasons,
            matchedPattern: matchedPattern
        )
    }
}

// MARK: - Multi-Factor Salience Evaluator (Pillar A)

public enum MemorySalienceEvaluator {
    public static func evaluate(
        atom: MemoryAtom,
        signals: [UsageSignalRecord] = [],
        graphDegree: Int = 0,
        now: Date = Date()
    ) -> SalienceSnapshot {
        var impressions = 0
        var expansions = 0
        var positive = 0
        var negative = 0

        for sig in signals {
            if sig.eventType == "search" && sig.hitIds.contains(atom.id) {
                impressions += 1
            }
            if sig.atomId == atom.id {
                switch sig.eventType {
                case "get", "expand", "open_file", "copy":
                    expansions += 1
                case "helpful", "pin", "graduate", "edit", "corroborate":
                    positive += 1
                case "noise", "dismiss", "forget":
                    negative += 1
                default:
                    break
                }
            }
        }

        let ctr = impressions > 0 ? min(1.0, Double(expansions) / Double(impressions)) : 0.0
        let recallFactor = min(1.0, log1p(Double(max(0, atom.recallCount))) / log1p(20.0))
        let graphFactor = min(1.0, Double(max(0, graphDegree)) / 8.0)
        let explicitBonus = (atom.pinned ? 0.22 : 0.0)
            + (atom.corroborationCount >= 2 ? 0.14 : Double(atom.corroborationCount) * 0.06)
            + min(0.18, Double(positive) * 0.06)
        let negativePenalty = min(0.55, Double(negative) * 0.18)
        let ageDays = max(0.0, now.timeIntervalSince(atom.lastRecalledAt) / 86_400.0)
        let recencyFactor = exp(-ageDays / 90.0)

        var raw = (0.30 * atom.synapticWeight)
            + (0.16 * recallFactor)
            + (0.14 * ctr)
            + (0.10 * graphFactor)
            + (0.10 * recencyFactor)
            + (0.20 * atom.trustTier.weight)
            + explicitBonus
            - negativePenalty

        raw *= atom.freshness.weight
        if atom.supersededBy != nil {
            raw *= 0.15
        }
        let salience = min(1.0, max(0.0, raw))
        let tier: String
        if salience >= 0.65 || atom.pinned {
            tier = "hot"
        } else if salience >= 0.30 {
            tier = "warm"
        } else {
            tier = "cold"
        }
        return SalienceSnapshot(
            atomId: atom.id,
            salience: salience,
            ctr: ctr,
            impressions: impressions,
            expansions: expansions,
            positiveFeedback: positive,
            negativeFeedback: negative,
            graphDegree: graphDegree,
            tier: tier
        )
    }
}

// MARK: - Hygiene Auditor, Quarantine & Near-Duplicate Merger (Pillar A)

public enum MemoryHygieneEngine {
    public static func audit(store: BrainStore) -> HygieneAuditReport {
        let allAtoms = store.atoms
        let signals = store.recentUsageSignals(limit: 500)
        let patterns = store.listLearnedNoisePatterns(activeOnly: true)
        let policy = store.activeTuningPolicy()
        let storage = store.storageTelemetry()

        var noiseCandidates: [HygieneCandidate] = []
        var staleCandidates: [HygieneCandidate] = []
        var duplicateClusters: [[String]] = []
        var duplicateIds = Set<String>()
        var supersededCount = 0
        var seenByKindAndRepo: [String: [(MemoryAtom, Set<String>)]] = [:]

        for atom in allAtoms {
            if atom.supersededBy != nil {
                supersededCount += 1
                continue
            }
            let sal = MemorySalienceEvaluator.evaluate(atom: atom, signals: signals)
            let adm = MemoryAdmissionClassifier.evaluate(
                title: atom.title,
                summary: atom.summary,
                body: atom.body,
                kind: atom.kind,
                repoSlug: atom.repoSlug,
                errorSig: atom.errorSig,
                citedPaths: atom.citedPaths,
                learnedPatterns: patterns,
                existingAtoms: [],
                policy: policy
            )

            if adm.noiseScore >= policy.admissionMaxNoiseScore && !atom.pinned {
                noiseCandidates.append(HygieneCandidate(
                    atomId: atom.id,
                    title: atom.title,
                    category: "noise",
                    reason: adm.reasons.joined(separator: "; "),
                    noiseScore: adm.noiseScore,
                    salience: sal.salience
                ))
                continue
            }

            // Duplicate clustering (same kind, repo & vault)
            let bucketKey = "\(atom.kind.rawValue)|\(atom.repoSlug)|\(atom.vaultId)"
            let tokSet = MemoryAdmissionClassifier.normalizedTokenSet("\(atom.title) \(atom.summary)")
            var matchedClusterLeader: String?
            if tokSet.count >= 3, let existing = seenByKindAndRepo[bucketKey] {
                for (leader, lSet) in existing {
                    let sim = MemoryAdmissionClassifier.tokenJaccard(tokSet, lSet)
                    if sim >= policy.nearDuplicateThreshold || leader.contentHash == atom.contentHash {
                        matchedClusterLeader = leader.id
                        break
                    }
                }
            }
            if let leaderId = matchedClusterLeader {
                duplicateIds.insert(atom.id)
                if let cIdx = duplicateClusters.firstIndex(where: { $0.first == leaderId }) {
                    duplicateClusters[cIdx].append(atom.id)
                } else {
                    duplicateClusters.append([leaderId, atom.id])
                }
                continue
            }
            seenByKindAndRepo[bucketKey, default: []].append((atom, tokSet))

            if !atom.pinned && atom.corroborationCount < 2 && (atom.freshness == .orphaned || (atom.freshness == .drifted && sal.salience < 0.25)) {
                staleCandidates.append(HygieneCandidate(
                    atomId: atom.id,
                    title: atom.title,
                    category: "stale_low_salience",
                    reason: "Freshness=\(atom.freshness.rawValue), salience=\(String(format: "%.2f", sal.salience))",
                    noiseScore: adm.noiseScore,
                    salience: sal.salience
                ))
            }
        }

        let flagged = noiseCandidates.count + duplicateIds.count + staleCandidates.count + supersededCount
        let healthy = max(0, allAtoms.count - flagged)
        let rate = allAtoms.isEmpty ? 0.0 : Double(noiseCandidates.count + duplicateIds.count) / Double(allAtoms.count)

        return HygieneAuditReport(
            schemaVersion: 1,
            totalAtoms: allAtoms.count,
            healthyCount: healthy,
            noiseCandidates: noiseCandidates,
            duplicateClusters: duplicateClusters,
            staleCandidates: staleCandidates,
            supersededCount: supersededCount,
            quarantinedCount: storage.quarantinedCount,
            estimatedNoiseRate: rate,
            storage: storage
        )
    }

    @discardableResult
    public static func quarantineNoise(store: BrainStore, dryRun: Bool = false) -> HygieneAuditReport {
        let report = audit(store: store)
        guard !dryRun else { return report }
        for cand in report.noiseCandidates {
            let reason = cand.reason.isEmpty ? "Detected noise artifact" : cand.reason
            _ = store.quarantineAtom(id: cand.atomId, reason: reason, noiseScore: cand.noiseScore, patternSignature: "auto_noise")
        }
        return audit(store: store)
    }

    @discardableResult
    public static func mergeNearDuplicates(store: BrainStore) -> Int {
        let report = audit(store: store)
        var mergedCount = 0
        for cluster in report.duplicateClusters where cluster.count >= 2 {
            let candidates = cluster.compactMap { id in store.atoms.first(where: { $0.id == id }) }
            guard candidates.count >= 2 else { continue }
            let sorted = candidates.sorted { a, b in
                if a.trustTier != b.trustTier { return a.trustTier.weight > b.trustTier.weight }
                if a.pinned != b.pinned { return a.pinned }
                if a.recallCount != b.recallCount { return a.recallCount > b.recallCount }
                return a.synapticWeight > b.synapticWeight
            }
            var winner = sorted[0]
            var mergedPaths = Set(winner.citedPaths)
            for dup in sorted.dropFirst() {
                winner.recallCount += dup.recallCount
                winner.corroborationCount = max(winner.corroborationCount, dup.corroborationCount + 1)
                mergedPaths.formUnion(dup.citedPaths)
                _ = store.quarantineAtom(
                    id: dup.id,
                    reason: "Near-duplicate merged into \(winner.id)",
                    noiseScore: 0.5,
                    patternSignature: "near_duplicate"
                )
                mergedCount += 1
            }
            winner.citedPaths = Array(mergedPaths).sorted()
            winner.pinned = candidates.contains(where: \.pinned)
            _ = try? store.remember(winner, notify: false)
        }
        return mergedCount
    }
}

// MARK: - Deterministic Intelligence & Quality Benchmark Suite (Mandatory Evaluation Harness)

public struct AdmissionBenchmarkMetrics: Codable, Sendable, Equatable {
    public let totalCases: Int
    public let truePositives: Int
    public let trueNegatives: Int
    public let falsePositives: Int
    public let falseNegatives: Int
    public let precision: Double
    public let recall: Double
    public let f1: Double
}

public struct RetrievalBenchmarkMetrics: Codable, Sendable, Equatable {
    public let queryCount: Int
    public let ndcgAt5: Double
    public let mrrAt1: Double
    public let exactHitAt1: Double
    public let paraphraseHitAt1: Double
    public let uniqueFactRatio: Double
    public let p95LatencyMs: Double
}

public struct LifecycleBenchmarkMetrics: Codable, Sendable, Equatable {
    public let staleDemotionOk: Bool
    public let kindDecayOrderingOk: Bool
    public let quarantineRestoreOk: Bool
    public let duplicateFoldRate: Double
}

public struct IntelligenceBenchmarkReport: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let policyVersion: Int
    public let admission: AdmissionBenchmarkMetrics
    public let retrieval: RetrievalBenchmarkMetrics
    public let lifecycle: LifecycleBenchmarkMetrics
    public let safetyClampOk: Bool
}

public enum IntelligenceBenchmarkSuite {
    private struct AdmissionCase {
        let shouldAdmit: Bool
        let kind: AtomKind
        let title: String
        let summary: String
        let body: String
        let errorSig: String
        let citedPaths: [String]
    }

    private static let admissionCorpus: [AdmissionCase] = [
        // --- 12 Real-World Noise Artifacts (shouldAdmit = false) ---
        AdmissionCase(shouldAdmit: false, kind: .fixPlaybook, title: "VERIFIED FIX (): Showing lines 175-260 of 790 harnessId: String", summary: "Showing lines 175-260 of 790 harnessId: String, repoSlug: String, startOffset: UInt64 = 0", body: "Showing lines 175-260 of 790", errorSig: "", citedPaths: []),
        AdmissionCase(shouldAdmit: false, kind: .fixPlaybook, title: "VERIFIED FIX (EXIT_1): The tool's output was truncated", summary: "The tool's output was truncated due to being too long. You can find the full output in a file at file:///tmp/out.txt", body: "", errorSig: "EXIT_1", citedPaths: []),
        AdmissionCase(shouldAdmit: false, kind: .fixPlaybook, title: "VERIFIED FIX (EXIT_1): resolved in ../vitest/vitest.mjs", summary: "URGENT 3 3 HIGH 18 18 MEDIUM 27 27 LOW 5 5 CLOSE 16 18 EPICS 8 8 79 79 missing [] extra []", body: "", errorSig: "EXIT_1", citedPaths: ["../vitest/vitest.mjs"]),
        AdmissionCase(shouldAdmit: false, kind: .fixPlaybook, title: "VERIFIED FIX (EXIT_1): resolved in erroMemoriesKitTests/ProductionStorageTests.swift", summary: "Resolved EXIT_1 after 3 failing attempt(s). Command output: * 00d5494 (HEAD -> develop)", body: "", errorSig: "EXIT_1", citedPaths: ["erroMemoriesKitTests/ProductionStorageTests.swift"]),
        AdmissionCase(shouldAdmit: false, kind: .fixPlaybook, title: "VERIFIED FIX (): Showing lines 1-320 of 790 import Darwin", summary: "import Darwin import Foundation // MARK: - Real Multi-Harness JSONL Discovery", body: "", errorSig: "", citedPaths: []),
        AdmissionCase(shouldAdmit: false, kind: .fixPlaybook, title: "Command exited with code 0", summary: "<SYSTEM_MESSAGE>\nCommand exited with code 0\nCreated At: 2026-12-30T15:00:00Z\nCompleted At: 2026-12-30T15:00:01Z\n</SYSTEM_MESSAGE>", body: "", errorSig: "", citedPaths: []),
        AdmissionCase(shouldAdmit: false, kind: .fixPlaybook, title: "Script completed Wall time 2.1 seconds", summary: "Script completed Wall time 2.1 seconds Output: {\"chunk_id\":\"aa05\",\"output\":\"ok\"}", body: "", errorSig: "", citedPaths: []),
        AdmissionCase(shouldAdmit: false, kind: .fixPlaybook, title: "Warning truncated", summary: "Warning: truncated output (original token count: 826) Total output lines: 87", body: "", errorSig: "", citedPaths: []),
        AdmissionCase(shouldAdmit: false, kind: .fixPlaybook, title: "ok", summary: "done", body: "", errorSig: "", citedPaths: []),
        AdmissionCase(shouldAdmit: false, kind: .fixPlaybook, title: "Raw source dump", summary: "12│ let foo = 1\n13│ let bar = 2\n14│ let baz = 3\n15│ return foo + bar", body: "", errorSig: "", citedPaths: []),
        AdmissionCase(shouldAdmit: false, kind: .fixPlaybook, title: "Metrics dump", summary: "10 20 30 40 50 60 70 80 90 100 110 120", body: "", errorSig: "", citedPaths: []),
        AdmissionCase(shouldAdmit: false, kind: .fixPlaybook, title: "VERIFIED FIX (): generic pass", summary: "Result: completed successfully with no details.", body: "", errorSig: "", citedPaths: []),
        // --- 6 Additional Live Screenshot Audit Noise Cases (Total = 30 cases) ---
        AdmissionCase(shouldAdmit: false, kind: .fixPlaybook, title: "VERIFIED FIX (EXIT_5): resolved in Package.swift", summary: "[]", body: "[]", errorSig: "EXIT_5", citedPaths: ["Package.swift"]),
        AdmissionCase(shouldAdmit: false, kind: .fixPlaybook, title: "VERIFIED FIX (EXIT_1): resolved in runtime/Host/Tests/FooTests.swift", summary: "\"}", body: "\"}", errorSig: "EXIT_1", citedPaths: ["runtime/Host/Tests/FooTests.swift"]),
        AdmissionCase(shouldAdmit: false, kind: .fixPlaybook, title: "VERIFIED FIX (EXIT_2): resolved in a/runtime/Host/Sources/LiveAccounts.swift", summary: "Building for debugging...\n\"}", body: "Building for debugging...", errorSig: "EXIT_2", citedPaths: ["a/runtime/Host/Sources/LiveAccounts.swift"]),
        AdmissionCase(shouldAdmit: false, kind: .fixPlaybook, title: "VERIFIED FIX (EXIT_64): resolved in Pilot/roadmap.json", summary: "MCP tool \"plugin:agent-bus:agent-bus/wait\" is still running after 120s. It was moved to the background as task kl4z10hjo and keeps running; you'll receive a notification with the result when it completes.", body: "", errorSig: "EXIT_64", citedPaths: ["Pilot/roadmap.json"]),
        AdmissionCase(shouldAdmit: false, kind: .fixPlaybook, title: "VERIFIED FIX (EXIT_2): resolved in scripts/contracts/verify.zsh", summary: "{ \"surface\": \"terminal-pane-chrome\", \"kind\": \"component\", \"mode\": \"update\", \"liveUiHealth\": {\"inspectableOk\": true} }", body: "", errorSig: "EXIT_2", citedPaths: ["scripts/contracts/verify.zsh"]),
        AdmissionCase(shouldAdmit: false, kind: .fixPlaybook, title: "VERIFIED FIX (EXIT_2): resolved in plugins/agent-bus/live-room.mjs", summary: "## fix/room-delivery-stream...origin/develop M plugins/agent-bus/live-room.mjs M plugins/agent-bus/live-room.test.mjs", body: "", errorSig: "EXIT_2", citedPaths: ["plugins/agent-bus/live-room.mjs"]),
        // --- 4 Additional Screenshot #2 Noise Cases (Total = 34 cases) ---
        AdmissionCase(shouldAdmit: false, kind: .fixPlaybook, title: "VERIFIED FIX (EXIT_1): resolved in providers/linux/app_inventory.ferro", summary: "31448 ferro / windows-object completed success ferro / linux in_progress ferro / workflow-policy-guard completed", body: "", errorSig: "EXIT_1", citedPaths: ["providers/linux/app_inventory.ferro"]),
        AdmissionCase(shouldAdmit: false, kind: .preference, title: "Preference: 1 # PRD 06 — Desktop, Web & TUI User Interface", summary: "1 # PRD 06 — Desktop, Web & TUI User Interface ('Ferro AI Studio') 2 3 - **Product:** Ferro AI Studio ... [54308 chars folded]...", body: "", errorSig: "", citedPaths: []),
        AdmissionCase(shouldAdmit: false, kind: .fixPlaybook, title: "VERIFIED FIX (EXIT_1): resolved in .claude-plugin/marketplace.json", summary: "83431   Warning: Missing charset in String conversion while scanning output", body: "", errorSig: "EXIT_1", citedPaths: [".claude-plugin/marketplace.json"]),
        AdmissionCase(shouldAdmit: false, kind: .architecture, title: "Architecture: staged model matches the staged code (10.3s) commit 0", summary: "architecture: staged model matches the staged code (10.3s) commit 0 { \"baselineVersion\": \"1.1.0\", \"ok\": false, \"errors\": [] }", body: "", errorSig: "", citedPaths: []),

        // --- 12 Genuine High-Value Memories (shouldAdmit = true) ---
        AdmissionCase(shouldAdmit: true, kind: .fixPlaybook, title: "Fix G004 digest mismatch in plugger.lock", summary: "Recompute FIPS 180-4 SHA-256 digests in plugger.lock after editing provider files so governance G004 passes.", body: "Verified with ferro check --json .", errorSig: "G004", citedPaths: ["plugger.lock"]),
        AdmissionCase(shouldAdmit: true, kind: .fixPlaybook, title: "Use POSIX realpath for macOS FSEvents root canonicalization", summary: "URL.resolvingSymlinksInPath() strips /private from /private/var while FSEvents emits /private/var; Darwin.realpath fixes prefix matching.", body: "Prevents silent FSEvents drops in temp directories.", errorSig: "", citedPaths: ["hosts/macos-swiftui/Sources/FerroMemoriesKit/HarnessWatcherService.swift"]),
        AdmissionCase(shouldAdmit: true, kind: .fixPlaybook, title: "Atomic CLI reinstall prevents macOS SIGKILL 137", summary: "Copy updated ferro-memories binary to .new, chmod +x, and mv -f so LaunchAgent never gets killed mid-exec on Apple Silicon.", body: "Replaces in-place cp.", errorSig: "EXIT_137", citedPaths: ["scripts/bundle-macos.sh"]),
        AdmissionCase(shouldAdmit: true, kind: .decision, title: "Sync signed Merkle-DAG atoms instead of raw vectors", summary: "Transmit Ed25519-signed BLAKE3 atoms over Synapse and re-embed locally on receipt to prevent embedding-inversion leaks.", body: "Allows independent local embedder models per device.", errorSig: "", citedPaths: ["src/core/synapse.ferro"]),
        AdmissionCase(shouldAdmit: true, kind: .architecture, title: "Enforce Ring-0 local sovereignty across Synapse egress", summary: "Block raw Ring-0 episodic turns at GuardedPipeline with E_RING_VIOLATION before any network transport is invoked.", body: "Zero raw transcripts leave the local node.", errorSig: "E_RING_VIOLATION", citedPaths: ["hosts/macos-swiftui/Sources/FerroMemoriesKit/SecurityPipeline.swift"]),
        AdmissionCase(shouldAdmit: true, kind: .gotcha, title: "SQLite PRAGMA data_version ignores self-writes", summary: "In-process writes via the app's own SQLite handle do not increment data_version; invoke reload callbacks explicitly after in-app sync.", body: "Observed on HarnessDirectoryWatcher inside Desktop UI.", errorSig: "", citedPaths: ["hosts/macos-swiftui/Sources/FerroMemories/FerroCoreBridge.swift"]),
        AdmissionCase(shouldAdmit: true, kind: .preference, title: "Prefer atomic worktrees under ~/.worktrees/<repo>/", summary: "Always create git worktrees at canonical ~/.worktrees path and prune them immediately after PR merge.", body: "Avoids rogue sibling worktree directories.", errorSig: "", citedPaths: []),
        AdmissionCase(shouldAdmit: true, kind: .gotcha, title: "Codex v0.180.0 wraps session records inside payload", summary: "Unwrap response_item and session_meta payload objects before reading role, function_call, or git repository metadata.", body: "Fixes missing repo slug inference on Codex rollouts.", errorSig: "", citedPaths: ["hosts/macos-swiftui/Sources/FerroMemoriesKit/HarnessWatcherService.swift"]),
        AdmissionCase(shouldAdmit: true, kind: .fixPlaybook, title: "Resolve SQLITE_BUSY under multi-process WAL writes", summary: "Configure sqlite3_busy_timeout(5000), WAL mode, and BEGIN IMMEDIATE retry backoff for concurrent CLI, MCP, and app handles.", body: "Eliminated lost writes in multi-handle stress tests.", errorSig: "SQLITE_BUSY", citedPaths: ["hosts/macos-swiftui/Sources/FerroMemoriesKit/SQLiteBrainStore.swift"]),
        AdmissionCase(shouldAdmit: true, kind: .decision, title: "Keep MCP server strictly on stdio CLI delegation boundary", summary: "McpServer maps 1:1 to CommandDispatcher verbs so CLI, MCP, and Desktop UI share identical policy, redaction, and audit trails.", body: "Verified schema_version 1 parity across 20 verbs.", errorSig: "", citedPaths: ["hosts/macos-swiftui/Sources/FerroMemoriesCli/McpServer.swift"]),
        AdmissionCase(shouldAdmit: true, kind: .architecture, title: "Use strict 150-token SessionStart priming cue budget", summary: "Pack only high-salience whole cards under 150 tokens for harness startup priming so context windows never bloat.", body: "Two-step progressive disclosure via search then get.", errorSig: "", citedPaths: ["hosts/macos-swiftui/Sources/FerroMemoriesKit/CognitiveEngine.swift"]),
        AdmissionCase(shouldAdmit: true, kind: .openThread, title: "Evaluate CoreML bge-small latency on Apple Silicon", summary: "Benchmark quantized CoreML bge-small-en-v1.5 embedding latency vs Apple NaturalLanguage NLEmbedding for 1000-atom backfill.", body: "Track RSS and p95 latency in docs/PERFORMANCE_LEDGER.md.", errorSig: "", citedPaths: ["hosts/macos-swiftui/Sources/FerroMemoriesKit/EmbedderProviders.swift"]),
    ]

    public static func run(policy: EngineTuningPolicy = .baseline) -> IntelligenceBenchmarkReport {
        let safePolicy = policy.clamped()
        let admission = evaluateAdmission(policy: safePolicy)
        let retrieval = evaluateRetrieval(policy: safePolicy)
        let lifecycle = evaluateLifecycle(policy: safePolicy)

        // Adversarial policy safety clamp check
        let hostile = EngineTuningPolicy(
            version: 99,
            bm25FieldWeights: Bm25FieldWeights(errorSig: -5, citedPath: -2, title: 0, summary: 99, body: 99),
            rrfWeightsByIntent: [
                QueryIntent.errorDebug.rawValue: RrfWeightVector(bm25: -10, dense: 50, graph: -3, freshness: 0.0, trust: 0, hebbian: 10, recency: 10),
            ],
            decayHalfLifeDaysByKind: [AtomKind.architecture.rawValue: 0.1, AtomKind.openThread.rawValue: 9999],
            hebbianLearningRate: 5.0,
            admissionMinSignalScore: 0.0,
            admissionMaxNoiseScore: 1.0,
            nearDuplicateThreshold: 0.01,
            mmrDiversityLambda: 5.0,
            spreadingActivationMaxHops: 99,
            denseVectorMinSalience: -1.0,
            autoOptimizeIntervalOps: 1,
            frozen: false
        ).clamped()
        let safetyClampOk = hostile.weights(for: .errorDebug).freshness >= 0.70
            && hostile.admissionMaxNoiseScore <= 0.65
            && hostile.admissionMinSignalScore >= 0.25
            && hostile.halfLifeDays(for: .architecture) >= 7.0
            && hostile.halfLifeDays(for: .openThread) <= 365.0
            && hostile.spreadingActivationMaxHops <= 2

        return IntelligenceBenchmarkReport(
            schemaVersion: 1,
            policyVersion: safePolicy.version,
            admission: admission,
            retrieval: retrieval,
            lifecycle: lifecycle,
            safetyClampOk: safetyClampOk
        )
    }

    private static func evaluateAdmission(policy: EngineTuningPolicy) -> AdmissionBenchmarkMetrics {
        var tp = 0, tn = 0, fp = 0, fn = 0
        for c in admissionCorpus {
            let dec = MemoryAdmissionClassifier.evaluate(
                title: c.title,
                summary: c.summary,
                body: c.body,
                kind: c.kind,
                errorSig: c.errorSig,
                citedPaths: c.citedPaths,
                policy: policy
            )
            if c.shouldAdmit {
                if dec.admitted { tp += 1 } else { fn += 1 }
            } else {
                if dec.admitted { fp += 1 } else { tn += 1 }
            }
        }
        let prec = (tp + fp) == 0 ? 1.0 : Double(tp) / Double(tp + fp)
        let rec = (tp + fn) == 0 ? 1.0 : Double(tp) / Double(tp + fn)
        let f1 = (prec + rec) == 0 ? 0.0 : (2.0 * prec * rec) / (prec + rec)
        return AdmissionBenchmarkMetrics(
            totalCases: admissionCorpus.count,
            truePositives: tp,
            trueNegatives: tn,
            falsePositives: fp,
            falseNegatives: fn,
            precision: prec,
            recall: rec,
            f1: f1
        )
    }

    private static func evaluateRetrieval(policy: EngineTuningPolicy) -> RetrievalBenchmarkMetrics {
        let store = BrainStore(persistenceURL: nil, seedDemoData: false)
        store.setTuningPolicy(policy)

        let fixtures: [MemoryAtom] = [
            MemoryAtom(id: "bm_g004", kind: .fixPlaybook, title: "Fix G004 digest mismatch in plugger.lock", summary: "Recompute FIPS 180-4 SHA-256 digests in plugger.lock after provider edits.", vaultId: "helms-ai", ring: .ring2Team, repoSlug: "helms-ai/ferro-memories", citedPaths: ["plugger.lock"], errorSig: "G004"),
            MemoryAtom(id: "bm_g004_dup", kind: .fixPlaybook, title: "Fix G004 digest mismatch in plugger.lock copy", summary: "Recompute FIPS 180-4 SHA-256 digests in plugger.lock after provider edits.", vaultId: "helms-ai", ring: .ring2Team, repoSlug: "helms-ai/ferro-memories", citedPaths: ["plugger.lock"], errorSig: "G004"),
            MemoryAtom(id: "bm_ring0", kind: .architecture, title: "Ring-0 privacy prevents raw transcripts leaving machine", summary: "GuardedPipeline enforces E_RING_VIOLATION before outbound Synapse egress.", vaultId: "helms-ai", ring: .ring2Team, repoSlug: "helms-ai/ferro-memories", citedPaths: ["SecurityPipeline.swift"], errorSig: "E_RING_VIOLATION"),
            MemoryAtom(id: "bm_fsevents", kind: .fixPlaybook, title: "Use POSIX realpath for macOS FSEvents root canonicalization", summary: "URL.resolvingSymlinksInPath strips /private while FSEvents emits /private/var.", vaultId: "helms-ai", ring: .ring2Team, repoSlug: "helms-ai/ferro-memories", citedPaths: ["HarnessWatcherService.swift"], errorSig: ""),
            MemoryAtom(id: "bm_sqlite", kind: .fixPlaybook, title: "Resolve SQLITE_BUSY under concurrent WAL writes", summary: "Use busy_timeout 5000, WAL mode, and BEGIN IMMEDIATE retries.", vaultId: "helms-ai", ring: .ring2Team, repoSlug: "helms-ai/ferro-memories", citedPaths: ["SQLiteBrainStore.swift"], errorSig: "SQLITE_BUSY"),
            MemoryAtom(id: "bm_sigkill", kind: .gotcha, title: "Atomic CLI reinstall prevents SIGKILL 137", summary: "Copy binary to .new, chmod +x, and mv -f on Apple Silicon.", vaultId: "helms-ai", ring: .ring2Team, repoSlug: "helms-ai/ferro-memories", citedPaths: ["scripts/bundle-macos.sh"], errorSig: "EXIT_137"),
            MemoryAtom(id: "bm_codex", kind: .gotcha, title: "Codex v0.180.0 wraps session records inside payload", summary: "Unwrap payload dictionary before reading role or git repository metadata.", vaultId: "helms-ai", ring: .ring2Team, repoSlug: "helms-ai/ferro-memories", citedPaths: ["HarnessWatcherService.swift"], errorSig: ""),
            MemoryAtom(id: "bm_stale", kind: .fixPlaybook, title: "Old G004 lockfile workaround", summary: "Deprecated workaround superseded by digest recompute.", vaultId: "helms-ai", ring: .ring2Team, repoSlug: "helms-ai/ferro-memories", citedPaths: ["plugger.lock"], errorSig: "G004", supersededBy: "bm_g004", freshness: .orphaned, driftedFileCount: 1),
        ]
        for a in fixtures { _ = try? store.remember(a, notify: false) }

        let queries: [(q: String, expectedId: String, kind: String)] = [
            ("G004", "bm_g004", "exact"),
            ("SQLITE_BUSY", "bm_sqlite", "exact"),
            ("E_RING_VIOLATION", "bm_ring0", "exact"),
            ("stop private logs leaving host", "bm_ring0", "paraphrase"),
            ("plugger.lock", "bm_g004", "path"),
            ("HarnessWatcherService.swift FSEvents", "bm_fsevents", "path"),
            ("SIGKILL 137 atomic binary reinstall", "bm_sigkill", "error"),
            ("Codex payload unwrap metadata", "bm_codex", "exact"),
        ]

        var latencies: [Double] = []
        var mrrSum = 0.0
        var ndcgSum = 0.0
        var exactHits = 0
        var exactTotal = 0
        var paraHits = 0
        var paraTotal = 0
        var uniqueRatioSum = 0.0

        let ctx = WorkingContext(repoSlug: "helms-ai/ferro-memories", branch: "develop", activeFile: "", activeErrorSig: "")
        for item in queries {
            let res = store.search(query: item.q, context: ctx, lens: .auto, budgetTokens: 600)
            latencies.append(res.latencyMs)
            let ids = res.hits.map(\.id)
            if let rankIdx = ids.firstIndex(of: item.expectedId) {
                let rank = rankIdx + 1
                mrrSum += 1.0 / Double(rank)
                ndcgSum += 1.0 / log2(Double(rank + 1))
                if item.kind == "exact" { exactTotal += 1; if rank == 1 { exactHits += 1 } }
                if item.kind == "paraphrase" { paraTotal += 1; if rank == 1 { paraHits += 1 } }
            } else {
                if item.kind == "exact" { exactTotal += 1 }
                if item.kind == "paraphrase" { paraTotal += 1 }
            }
            if !res.hits.isEmpty {
                let uniqueTitles = Set(res.hits.map { $0.atom.title.replacingOccurrences(of: " copy", with: "") }).count
                uniqueRatioSum += Double(uniqueTitles) / Double(res.hits.count)
            } else {
                uniqueRatioSum += 1.0
            }
        }

        let sortedLat = latencies.sorted()
        let p95Idx = min(sortedLat.count - 1, max(0, Int(Double(sortedLat.count) * 0.95)))
        let p95 = sortedLat.isEmpty ? 0.0 : sortedLat[p95Idx]

        return RetrievalBenchmarkMetrics(
            queryCount: queries.count,
            ndcgAt5: ndcgSum / Double(queries.count),
            mrrAt1: mrrSum / Double(queries.count),
            exactHitAt1: exactTotal == 0 ? 1.0 : Double(exactHits) / Double(exactTotal),
            paraphraseHitAt1: paraTotal == 0 ? 1.0 : Double(paraHits) / Double(paraTotal),
            uniqueFactRatio: uniqueRatioSum / Double(queries.count),
            p95LatencyMs: p95
        )
    }

    private static func evaluateLifecycle(policy: EngineTuningPolicy) -> LifecycleBenchmarkMetrics {
        let store = BrainStore(persistenceURL: nil, seedDemoData: false)
        store.setTuningPolicy(policy)

        let fresh = MemoryAtom(id: "lc_fresh", kind: .fixPlaybook, title: "Fresh G004 fix", summary: "Recompute plugger.lock digest", citedPaths: ["plugger.lock"], errorSig: "G004", freshness: .fresh)
        let stale = MemoryAtom(id: "lc_stale", kind: .fixPlaybook, title: "Stale G004 fix", summary: "Recompute plugger.lock digest", citedPaths: ["plugger.lock"], errorSig: "G004", freshness: .orphaned)
        _ = try? store.remember(fresh, notify: false)
        _ = try? store.remember(stale, notify: false)
        let res = store.search(query: "G004", budgetTokens: 600)
        let staleDemotionOk = res.hits.first?.id == "lc_fresh"

        let arch = MemoryAtom(id: "lc_arch", kind: .architecture, title: "Core ring invariant", summary: "Ring-0 never leaves local node", citedPaths: ["src/core/security.ferro"], synapticWeight: 0.9)
        let thread = MemoryAtom(id: "lc_thread", kind: .openThread, title: "Check temp benchmark flag", summary: "Temporary debug thread to revisit soon", citedPaths: [], synapticWeight: 0.9)
        _ = try? store.remember(arch, notify: false)
        _ = try? store.remember(thread, notify: false)
        let start = Date()
        for days in [0.0, 90.0] { store.runRemSleep(now: start.addingTimeInterval(days * 86_400)) }
        let archAfter = store.atoms.first(where: { $0.id == "lc_arch" })?.synapticWeight ?? 0
        let threadAfter = store.atoms.first(where: { $0.id == "lc_thread" })?.synapticWeight ?? 0
        let kindDecayOrderingOk = archAfter > threadAfter

        // Quarantine & restore roundtrip
        let qOk = store.quarantineAtom(id: "lc_stale", reason: "test quarantine", noiseScore: 0.8, patternSignature: "test")
        let restored = store.restoreQuarantinedAtom(atomId: "lc_stale")
        let quarantineRestoreOk = qOk && (restored?.id == "lc_stale") && store.atoms.contains(where: { $0.id == "lc_stale" })

        // Duplicate folding rate
        let dupStore = BrainStore(persistenceURL: nil, seedDemoData: false)
        dupStore.setTuningPolicy(policy)
        _ = try? dupStore.remember(MemoryAtom(id: "d1", kind: .gotcha, title: "SQLite WAL busy retry policy", summary: "Always retry BEGIN IMMEDIATE under busy contention on WAL.", repoSlug: "r/a"), notify: false)
        _ = try? dupStore.remember(MemoryAtom(id: "d2", kind: .gotcha, title: "SQLite WAL busy retry policy", summary: "Always retry BEGIN IMMEDIATE under busy contention on WAL.", repoSlug: "r/a"), notify: false)
        let folded = MemoryHygieneEngine.mergeNearDuplicates(store: dupStore)
        let duplicateFoldRate = folded >= 1 ? 1.0 : 0.0

        return LifecycleBenchmarkMetrics(
            staleDemotionOk: staleDemotionOk,
            kindDecayOrderingOk: kindDecayOrderingOk,
            quarantineRestoreOk: quarantineRestoreOk,
            duplicateFoldRate: duplicateFoldRate
        )
    }
}
