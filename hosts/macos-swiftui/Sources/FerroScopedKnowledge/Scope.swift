import Foundation

public enum ReadFailure: String, Error, Sendable {
    case denied = "PERMISSION_DENIED"
    case invalid = "INVALID_PARAMS"
    case unsupported = "UNSUPPORTED_OP"
    case unavailable = "UNAVAILABLE"
    case mismatch = "SCHEMA_MISMATCH"
    case timeout = "TIMEOUT"
    case conflict = "CONFLICT"
}

public enum ReadOperation: String, Sendable { case lookup, expand }
public enum ReadMode: String, Codable, Sendable { case read, preview, explain, replay }
public enum Selection: Equatable, Sendable { case query(String), reference(String) }

public struct ReadScope: Codable, Equatable, Sendable {
    public struct Dimension: Codable, Equatable, Sendable {
        public let id, valueRef: String
        public let mandatory: Bool
    }

    public let scopeRef, bindingId, providerId, contractVersion, purpose: String
    public let permittedSources: [String]
    public let revision, expiresAt: String
    public let revocationGeneration: UInt64
    public let dimensions: [Dimension]
}

/// The authority resolves the reference from a trusted session for this specific operation.
public struct ReadLease: Sendable {
    public let scope: ReadScope
    public let generation, snapshot: UInt64
    public let now: String

    public init(scope: ReadScope, generation: UInt64, snapshot: UInt64, now: String) {
        self.scope = scope
        self.generation = generation
        self.snapshot = snapshot
        self.now = now
    }
}

public struct SummaryRequest: Sendable {
    let call: LedgerCall
    public let scope: ReadScope
    public let selection: Selection
    public let mode: ReadMode
    public let maxTokens: Int
    public let snapshot: UInt64
}

/// No private record, raw body, path, grant, vector or credentials cross this boundary.
public struct KnowledgeSummary: Codable, Equatable, Sendable {
    public enum Freshness: String, Codable, Sendable { case current, drifted, unknown, conflicting }
    public enum Evidence: String, Codable, Sendable { case observed, proposed, reproduced, verified, reviewed, adopted }
    public let ref, kind, sourceId, owner, revision, observedAt, summary: String
    public let freshness: Freshness
    public let evidenceState: Evidence
    public let evidenceRef: String?
}

public struct SummaryPage: Sendable {
    public let omitted: Bool
    public let scope: ReadScope
    public let snapshot: UInt64
    public let cards: [KnowledgeSummary]

    public init(scope: ReadScope, snapshot: UInt64, cards: [KnowledgeSummary], omitted: Bool = false) {
        self.scope = scope
        self.snapshot = snapshot
        self.cards = cards
        self.omitted = omitted
    }
}

@MainActor
public protocol SummaryAuthority: AnyObject {
    /// Require a verified, selected installation, all mandatory stages and a live operation-specific grant.
    func resolve(_ reference: String, operation: ReadOperation) throws -> ReadLease
    /// Query only the immutable view for this authorized revision. Never fetch full records.
    func summaries(_ request: SummaryRequest) async throws -> SummaryPage
    /// Check the exact summary, vault, provenance and evidence against the current authorized view.
    func permits(_ card: KnowledgeSummary, for request: SummaryRequest) -> Bool
}

func validRef(_ text: String) -> Bool {
    text.wholeMatch(of: /[a-zA-Z0-9][a-zA-Z0-9._:\/-]{0,255}/) != nil
}

func validName(_ text: String) -> Bool {
    text.utf8.count <= 160 && text.wholeMatch(of: /[a-z0-9][a-z0-9.-]*\/[a-z0-9][a-z0-9._-]*/) != nil
}

func validDate(_ text: String) -> Bool {
    let formatter = ISO8601DateFormatter()
    guard let date = formatter.date(from: text) else { return false }
    return formatter.string(from: date) == text
}

extension ReadScope {
    func isValid(for provider: String, dimensions supported: [String]) -> Bool {
        providerId == provider && validRef(bindingId) && contractVersion == ScopedReader.revision &&
        validRef(scopeRef) && validRef(revision) && validName(purpose) && validDate(expiresAt) &&
        (1...64).contains(permittedSources.count) && Set(permittedSources).count == permittedSources.count &&
        permittedSources.allSatisfy(validRef) && (1...64).contains(dimensions.count) &&
        Set(dimensions.map(\.id)).count == dimensions.count &&
        dimensions.allSatisfy { supported.contains($0.id) && validRef($0.valueRef) }
    }

    func matches(_ grant: ReadScope) -> Bool {
        guard scopeRef == grant.scopeRef, bindingId == grant.bindingId, providerId == grant.providerId,
              purpose == grant.purpose, revision == grant.revision, expiresAt == grant.expiresAt,
              revocationGeneration == grant.revocationGeneration, contractVersion == grant.contractVersion,
              (1...64).contains(grant.permittedSources.count),
              Set(grant.permittedSources).count == grant.permittedSources.count,
              Set(permittedSources).isSubset(of: Set(grant.permittedSources)),
              grant.permittedSources.allSatisfy(validRef),
              dimensions.count == grant.dimensions.count else { return false }
        return dimensions.allSatisfy { grant.dimensions.contains($0) }
    }
}
