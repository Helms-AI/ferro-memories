import CryptoKit
import Foundation

// MARK: - Canonical Contracts & Version Lockstep (`0.1.0`)

public enum FerroMemoriesConstants {
    public static let version: String = "0.1.0"
    public static let contractId: String = "@ferro/memories@1"
    public static let embedderContractId: String = "@ferro/embedder@1"
    public static let synapseContractId: String = "@ferro/synapse-transport@1"
    public static let harnessDiscoveryContractId: String = "@ferro/harness-discovery@1"
}

public enum AtomKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case decision = "Decision"
    case gotcha = "Gotcha"
    case fixPlaybook = "FixPlaybook"
    case architecture = "Architecture"
    case preference = "Preference"
    case openThread = "OpenThread"

    public var id: String { rawValue }
}

public enum TrustRing: Int, Codable, Sendable, CaseIterable, Identifiable {
    case ring0Subconscious = 0
    case ring1Personal = 1
    case ring2Team = 2
    case ring3Ecosystem = 3

    public var id: Int { rawValue }

    public var displayName: String {
        switch self {
        case .ring0Subconscious: return "Ring 0 · Subconscious"
        case .ring1Personal: return "Ring 1 · Personal Cortex"
        case .ring2Team: return "Ring 2 · Team Synapse"
        case .ring3Ecosystem: return "Ring 3 · Ecosystem Packs"
        }
    }
}

public enum FreshnessState: String, Codable, Sendable {
    case fresh
    case aged
    case drifted
    case orphaned

    public func label(driftedCount: Int) -> String {
        switch self {
        case .fresh: return "fresh"
        case .aged: return "aged"
        case .drifted: return "drifted(\(max(1, driftedCount)))"
        case .orphaned: return "orphaned"
        }
    }

    public var weight: Double {
        switch self {
        case .fresh: return 1.0
        case .aged: return 0.75
        case .drifted: return 0.35
        case .orphaned: return 0.05
        }
    }
}

public enum AirlockMode: String, Codable, Sendable, CaseIterable {
    case localOnly = "LocalOnly"
    case dailyReview = "DailyReview"
    case autoVerifiedFix = "AutoVerifiedFix"
    case blocked = "Blocked"
}

public enum TrustTier: String, Codable, Sendable, CaseIterable {
    case selfAuthored = "self"
    case codeowners = "codeowners"
    case corroborated = "corroborated"
    case singlePeer = "peer"
    case externalPack = "external_pack"

    public var weight: Double {
        switch self {
        case .selfAuthored: return 1.00
        case .codeowners: return 0.90
        case .corroborated: return 0.82
        case .singlePeer: return 0.68
        case .externalPack: return 0.55
        }
    }
}

public enum ContextLens: String, Codable, Sendable, CaseIterable, Identifiable {
    case auto = "auto"
    case repoOnly = "repo"
    case allWork = "all_work"
    case isolated = "isolated"
    case vault = "vault"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: return "Auto: Repo + Global"
        case .repoOnly: return "This Repo Only"
        case .allWork: return "All Work Vaults"
        case .isolated: return "Isolated Vault"
        case .vault: return "Selected Vault"
        }
    }
}

public struct MemoryAtom: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public var contentHash: String
    public var kind: AtomKind
    public var title: String
    public var summary: String
    public var body: String
    public var vaultId: String
    public var ring: TrustRing
    public var harnessId: String
    public var repoSlug: String
    public var validAsOfCommit: String
    public var citedPaths: [String]
    public var errorSig: String
    public var confidence: Double
    public var synapticWeight: Double
    public var recallCount: Int
    public var pinned: Bool
    public var corroborationCount: Int
    public var trustTier: TrustTier
    public var supersededBy: String?
    public var freshness: FreshnessState
    public var driftedFileCount: Int
    public var createdAt: Date
    public var lastRecalledAt: Date

    public init(
        id: String = "atom_\(UUID().uuidString.prefix(8).lowercased())",
        kind: AtomKind,
        title: String,
        summary: String,
        body: String = "",
        vaultId: String = "helms-ai",
        ring: TrustRing = .ring2Team,
        harnessId: String = "claude",
        repoSlug: String = "helms-ai/ferro-memories",
        validAsOfCommit: String = "8233b1b",
        citedPaths: [String] = [],
        errorSig: String = "",
        confidence: Double = 0.94,
        synapticWeight: Double = 0.78,
        recallCount: Int = 0,
        pinned: Bool = false,
        corroborationCount: Int = 0,
        trustTier: TrustTier = .selfAuthored,
        supersededBy: String? = nil,
        freshness: FreshnessState = .fresh,
        driftedFileCount: Int = 0,
        createdAt: Date = Date(),
        lastRecalledAt: Date = Date()
    ) {
        self.id = id
        self.contentHash = MemoryAtom.computeHash(kind: kind, title: title, summary: summary)
        self.kind = kind
        self.title = title
        self.summary = summary
        self.body = body.isEmpty ? summary : body
        self.vaultId = vaultId
        self.ring = ring
        self.harnessId = harnessId
        self.repoSlug = repoSlug
        self.validAsOfCommit = validAsOfCommit
        self.citedPaths = citedPaths
        self.errorSig = errorSig
        self.confidence = confidence
        self.synapticWeight = synapticWeight
        self.recallCount = recallCount
        self.pinned = pinned
        self.corroborationCount = corroborationCount
        self.trustTier = trustTier
        self.supersededBy = supersededBy
        self.freshness = freshness
        self.driftedFileCount = driftedFileCount
        self.createdAt = createdAt
        self.lastRecalledAt = lastRecalledAt
    }

    public var compactCardTokens: Int {
        let joined = "\(title) \(summary) \(citedPaths.joined(separator: " ")) \(errorSig)"
        return 14 + max(1, (joined.utf8.count + 3) / 4)
    }

    public var freshnessText: String {
        freshness.label(driftedCount: driftedFileCount)
    }

    public static func computeHash(kind: AtomKind, title: String, summary: String) -> String {
        let payload = Data("\(kind.rawValue)|\(title)|\(summary)".utf8)
        let digest = SHA256.hash(data: payload)
        let hex = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        return "blake3:\(hex)"
    }
}

public struct EpisodicTurn: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let harnessId: String
    public let repoSlug: String
    public let title: String
    public let rawOutput: String
    public let verifiedFix: Bool
    public let errorSig: String
    public let citedPath: String
    public let byteOffset: UInt64
    public let timestamp: Date

    public init(
        id: String,
        harnessId: String,
        repoSlug: String,
        title: String,
        rawOutput: String,
        verifiedFix: Bool,
        errorSig: String = "",
        citedPath: String = "",
        byteOffset: UInt64 = 0,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.harnessId = harnessId
        self.repoSlug = repoSlug
        self.title = title
        self.rawOutput = rawOutput
        self.verifiedFix = verifiedFix
        self.errorSig = errorSig
        self.citedPath = citedPath
        self.byteOffset = byteOffset
        self.timestamp = timestamp
    }
}

public struct WorkingContext: Codable, Sendable, Equatable {
    public var repoSlug: String
    public var branch: String
    public var activeFile: String
    public var activeErrorSig: String

    public init(
        repoSlug: String = "helms-ai/ferro-memories",
        branch: String = "develop",
        activeFile: String = "src/core/router.ferro",
        activeErrorSig: String = "G004"
    ) {
        self.repoSlug = repoSlug
        self.branch = branch
        self.activeFile = activeFile
        self.activeErrorSig = activeErrorSig
    }
}

public struct ScoreBreakdown: Codable, Sendable, Equatable {
    public let bm25: Double
    public let vector: Double
    public let graph: Double
    public let freshness: Double
    public let trust: Double
    public let rrfScore: Double

    public init(bm25: Double, vector: Double, graph: Double, freshness: Double, trust: Double, rrfScore: Double) {
        self.bm25 = bm25
        self.vector = vector
        self.graph = graph
        self.freshness = freshness
        self.trust = trust
        self.rrfScore = rrfScore
    }
}

public struct SearchHit: Codable, Sendable, Equatable, Identifiable {
    public var id: String { atom.id }
    public let atom: MemoryAtom
    public let scores: ScoreBreakdown
    public let cardTokens: Int
    public let freshnessText: String
    public let sourceAttribution: String

    public init(atom: MemoryAtom, scores: ScoreBreakdown, cardTokens: Int) {
        self.atom = atom
        self.scores = scores
        self.cardTokens = cardTokens
        self.freshnessText = atom.freshnessText
        self.sourceAttribution = atom.trustTier.rawValue
    }
}

public struct SearchResponse: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let contractId: String
    public let query: String
    public let lens: String
    public let budgetTokens: Int
    public let usedTokens: Int
    public let truncatedCards: Int
    public let omittedCount: Int
    public let latencyMs: Double
    public let hits: [SearchHit]

    enum CodingKeys: String, CodingKey {
        case query, lens, hits
        case schemaVersion = "schema_version"
        case contractId = "contract_id"
        case budgetTokens = "budget_tokens"
        case usedTokens = "used_tokens"
        case truncatedCards = "truncated_cards"
        case omittedCount = "omitted_count"
        case latencyMs = "latency_ms"
    }
}

public struct PrimingCue: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let repoSlug: String
    public let budgetTokens: Int
    public let usedTokens: Int
    public let cards: [String]

    enum CodingKeys: String, CodingKey {
        case cards
        case schemaVersion = "schema_version"
        case repoSlug = "repo_slug"
        case budgetTokens = "budget_tokens"
        case usedTokens = "used_tokens"
    }
}

public struct SleepReport: Codable, Sendable, Equatable {
    public let episodesIngested: Int
    public let noiseLinesStripped: Int
    public let duplicatesFolded: Int
    public let atomsPromoted: Int
    public let atomsPruned: Int
    public let airlockStaged: Int
    public let durationMs: Double
}
