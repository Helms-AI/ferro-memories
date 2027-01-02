import CryptoKit
import Foundation

// MARK: - Canonical Contracts & Version

public enum FerroMemoriesConstants {
    public static let version: String = BuildIdentity.version
    public static let contractId: String = "@ferro/memories@1"
    public static let embedderContractId: String = "@ferro/embedder@1"
    public static let synapseContractId: String = "@ferro/synapse-transport@1"
    public static let harnessDiscoveryContractId: String = "@ferro/harness-discovery@1"
    public static let dbChangedNotification: String = "\(BuildIdentity.bundleID).dbchanged"
    public static let prefsChangedNotification: String = "\(BuildIdentity.bundleID).prefschanged"
    public static let auditChangedNotification: String = "\(BuildIdentity.bundleID).auditchanged"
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
    /// Read from a session log. Nobody confirmed it.
    case observed = "observed"
    case externalPack = "external_pack"

    public var weight: Double {
        switch self {
        case .selfAuthored: return 1.00
        case .codeowners: return 0.90
        case .corroborated: return 0.82
        case .singlePeer: return 0.68
        case .observed: return 0.60
        case .externalPack: return 0.55
        }
    }

    /// A newer version may have saved a level this one doesn't know. It must never count as written by the person.
    public init(stored: String) { self = TrustTier(rawValue: stored) ?? .observed }

    public init(from decoder: Decoder) throws {
        self.init(stored: try decoder.singleValueContainer().decode(String.self))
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
        validAsOfCommit: String = "",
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

    /// Whether another Mac would read the same thing. A commit, a pin or a use count changes nothing for the reader.
    func sharesSameContent(as other: MemoryAtom) -> Bool {
        kind == other.kind && title == other.title && summary == other.summary && ring == other.ring
            && vaultId == other.vaultId && citedPaths.first == other.citedPaths.first
    }

    public static func computeHash(kind: AtomKind, title: String, summary: String) -> String {
        let payload = Data("\(kind.rawValue)|\(title)|\(summary)".utf8)
        let digest = SHA256.hash(data: payload)
        let hex = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        return "blake3:\(hex)"
    }
}

/// The trusted check adapter supplies receipts independently of transcript parsers.
public struct FixEvidence: Codable, Sendable, Equatable {
    public struct Receipt: Codable, Sendable, Equatable {
        public let check: String
        public let revision: String
        public let passed: Bool
        public let reference: String

        public init(check: String, revision: String, passed: Bool, reference: String) {
            self.check = check
            self.revision = revision
            self.passed = passed
            self.reference = reference
        }
    }

    public let failure: Receipt
    public let success: Receipt

    public init(failure: Receipt, success: Receipt) {
        self.failure = failure
        self.success = success
    }

    var matches: Bool {
        guard !failure.passed, success.passed, failure.check == success.check,
              failure.revision == success.revision, failure.reference != success.reference else { return false }
        return [failure.check, failure.revision, failure.reference, success.reference].allSatisfy {
            $0.wholeMatch(of: /[a-zA-Z0-9][a-zA-Z0-9._:\/-]{0,255}/) != nil &&
                RedactorChain.shared.redact($0).text == $0
        }
    }
}

public struct EpisodicTurn: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let harnessId: String
    public let repoSlug: String
    public let title: String
    public let rawOutput: String
    public let evidence: FixEvidence?
    public var verifiedFix: Bool { evidence?.matches == true }
    /// A session log shows something worth remembering. This is an observation: it never counts as verified.
    public let teaches: Bool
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
        timestamp: Date = Date(),
        evidence: FixEvidence? = nil,
        teaches: Bool = false
    ) {
        self.teaches = teaches
        self.id = id
        self.harnessId = harnessId
        self.repoSlug = repoSlug
        self.title = title
        self.rawOutput = rawOutput
        self.evidence = verifiedFix && evidence?.matches == true ? evidence : nil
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

    public init(
        episodesIngested: Int,
        noiseLinesStripped: Int,
        duplicatesFolded: Int,
        atomsPromoted: Int,
        atomsPruned: Int,
        airlockStaged: Int,
        durationMs: Double
    ) {
        self.episodesIngested = episodesIngested
        self.noiseLinesStripped = noiseLinesStripped
        self.duplicatesFolded = duplicatesFolded
        self.atomsPromoted = atomsPromoted
        self.atomsPruned = atomsPruned
        self.airlockStaged = airlockStaged
        self.durationMs = durationMs
    }
}

public struct GraphEdge: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let fromId: String
    public let toId: String
    public let relation: String
    public let weight: Double
    public let createdAt: Date

    public init(
        id: String = "edge_\(UUID().uuidString.prefix(8).lowercased())",
        fromId: String,
        toId: String,
        relation: String,
        weight: Double = 1.0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.fromId = fromId
        self.toId = toId
        self.relation = relation
        self.weight = weight
        self.createdAt = createdAt
    }
}

public struct IngestEvent: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let harnessId: String
    public let sourcePath: String
    public let repoSlug: String
    public let linesRead: Int
    public let bytesRead: Int
    public let episodesCount: Int
    public let fixesPromoted: Int
    public let noiseStripped: Int
    public let duplicatesFolded: Int
    public let byteOffset: UInt64
    public let latencyMs: Double
    public let timestamp: Date

    public init(
        id: String = "ing_\(UUID().uuidString.prefix(8).lowercased())",
        harnessId: String,
        sourcePath: String,
        repoSlug: String,
        linesRead: Int,
        bytesRead: Int,
        episodesCount: Int,
        fixesPromoted: Int,
        noiseStripped: Int,
        duplicatesFolded: Int,
        byteOffset: UInt64,
        latencyMs: Double,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.harnessId = harnessId
        self.sourcePath = sourcePath
        self.repoSlug = repoSlug
        self.linesRead = linesRead
        self.bytesRead = bytesRead
        self.episodesCount = episodesCount
        self.fixesPromoted = fixesPromoted
        self.noiseStripped = noiseStripped
        self.duplicatesFolded = duplicatesFolded
        self.byteOffset = byteOffset
        self.latencyMs = latencyMs
        self.timestamp = timestamp
    }
}

public struct AtomVectorRecord: Codable, Sendable, Equatable {
    public let atomId: String
    public let embedderId: String
    public let dims: Int
    public let quantization: String
    public let blob: Data
    public let scale: Float
    public let updatedAt: Date

    public init(
        atomId: String,
        embedderId: String,
        dims: Int,
        quantization: String = "float32",
        blob: Data,
        scale: Float = 1.0,
        updatedAt: Date = Date()
    ) {
        self.atomId = atomId
        self.embedderId = embedderId
        self.dims = dims
        self.quantization = quantization
        self.blob = blob
        self.scale = scale
        self.updatedAt = updatedAt
    }

    public static func fromFloats(atomId: String, embedderId: String, vector: [Float]) -> AtomVectorRecord {
        let data = vector.withUnsafeBufferPointer { Data(buffer: $0) }
        return AtomVectorRecord(
            atomId: atomId,
            embedderId: embedderId,
            dims: vector.count,
            quantization: "float32",
            blob: data,
            scale: 1.0
        )
    }

    public static func fromInt8(atomId: String, embedderId: String, vector: [Int8], scale: Float) -> AtomVectorRecord {
        let data = vector.withUnsafeBufferPointer { Data(buffer: $0) }
        return AtomVectorRecord(
            atomId: atomId,
            embedderId: embedderId,
            dims: vector.count,
            quantization: "int8",
            blob: data,
            scale: scale
        )
    }

    public func decodeFloats() -> [Float] {
        guard quantization == "float32" else {
            return decodeInt8().map { Float($0) * scale }
        }
        return blob.withUnsafeBytes { raw in
            Array(raw.bindMemory(to: Float.self))
        }
    }

    public func decodeInt8() -> [Int8] {
        blob.withUnsafeBytes { raw in
            Array(raw.bindMemory(to: Int8.self))
        }
    }
}

public struct StoredPeerRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public var displayName: String
    public var publicKeyHex: String
    public var fingerprint: String
    public var transport: String
    public var endpoint: String
    public var trustedRings: [Int]
    public var verified: Bool
    public var addedAt: Date
    public var lastSeenAt: Date?

    public init(
        id: String,
        displayName: String,
        publicKeyHex: String,
        fingerprint: String,
        transport: String = "git-ref",
        endpoint: String = "",
        trustedRings: [Int] = [2],
        verified: Bool = false,
        addedAt: Date = Date(),
        lastSeenAt: Date? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.publicKeyHex = publicKeyHex
        self.fingerprint = fingerprint
        self.transport = transport
        self.endpoint = endpoint
        self.trustedRings = trustedRings
        self.verified = verified
        self.addedAt = addedAt
        self.lastSeenAt = lastSeenAt
    }
}

public struct AuditEvent: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let timestamp: Date
    public let command: String
    public let harness: String
    public let atomId: String
    public let detail: String
    public let ok: Bool
    public let errorCode: String
    public let latencyMs: Double

    public init(
        id: String = "aud_\(UUID().uuidString.prefix(8).lowercased())",
        timestamp: Date = Date(),
        command: String,
        harness: String = "app",
        atomId: String = "",
        detail: String = "",
        ok: Bool = true,
        errorCode: String = "",
        latencyMs: Double = 0
    ) {
        self.id = id
        self.timestamp = timestamp
        self.command = command
        self.harness = harness
        self.atomId = atomId
        self.detail = detail
        self.ok = ok
        self.errorCode = errorCode
        self.latencyMs = latencyMs
    }
}
