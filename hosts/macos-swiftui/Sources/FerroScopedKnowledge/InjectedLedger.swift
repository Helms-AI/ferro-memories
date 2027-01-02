import Foundation

public struct LedgerCall: Sendable {
    public let operation: ReadOperation
    public let payload: Data
    public let snapshot: UInt64
}

public struct LedgerResult: Sendable {
    public let snapshot: UInt64
    public let payload: Data

    public init(snapshot: UInt64, payload: Data) {
        self.snapshot = snapshot
        self.payload = payload
    }
}

/// Adapts a provider-owned read_shared_summary operation to the installed reader.
/// Callbacks are bound to one authenticated session by the installing host.
@MainActor
public final class InjectedLedger: SummaryAuthority {
    public typealias Resolve = @MainActor (String, ReadOperation) throws -> ReadLease
    public typealias Load = @MainActor (LedgerCall) async throws -> LedgerResult
    public typealias Validate = @MainActor (KnowledgeSummary, SummaryRequest) -> Bool

    private struct Projection: Decodable {
        enum Outcome: String, Decodable { case complete, omitted, abstained }
        let outcome: Outcome
        let cards: [KnowledgeSummary]
    }

    private let lease: Resolve
    private let load: Load
    private let validate: Validate

    public init(resolve: @escaping Resolve, load: @escaping Load, validate: @escaping Validate) {
        self.lease = resolve
        self.load = load
        self.validate = validate
    }

    public func resolve(_ reference: String, operation: ReadOperation) throws -> ReadLease {
        try lease(reference, operation)
    }

    public func summaries(_ request: SummaryRequest) async throws -> SummaryPage {
        let result = try await load(request.call)
        try Task.checkCancellation()
        guard result.snapshot == request.snapshot, result.payload.count <= 1 << 20,
              let page = try? JSONDecoder().decode(Projection.self, from: result.payload),
              page.outcome != .abstained || page.cards.isEmpty else { throw ReadFailure.denied }
        return SummaryPage(scope: request.scope, snapshot: result.snapshot, cards: page.cards,
                           omitted: page.outcome == .omitted)
    }

    public func permits(_ card: KnowledgeSummary, for request: SummaryRequest) -> Bool {
        validate(card, request)
    }
}
