import Foundation

@MainActor
public final class ScopedReader {
    nonisolated public static let contract = "project-knowledge@0.1"
    nonisolated public static let revision = "0.1.0"
    nonisolated public static let schemaDigest = "6aca2f35f26df2c6a005332266a88d27a58d7585a81c6e977ac52ef211caba0a"
    nonisolated public static let operations = ["describe", "lookup", "expand"]
    nonisolated public static let transport = "injected"
    nonisolated public static let version = "0.2.0"

    private struct Descriptor: Encodable {
        let id = "ferro-memories/retrieval"
        let owner = "ferro-memories"
        let versionRange = ScopedReader.revision
        let dependencies: [String] = []
        let dimensions, kinds: [String]
        let operations = ScopedReader.operations
        let permissions = ["ferro-memories/read"]
        let settingsSchemaRef = "ferro-memories/knowledge-v1"
        let health = "healthy"
        let failure = "deny-required"
    }

    private struct Catalog: Encodable { let contributions: [Descriptor] }
    private struct Input: Codable {
        let scope: ReadScope
        let mode: ReadMode
        let maxTokens: Int
        let tokenizer: String
        let query, ref: String?
    }
    private struct Response: Encodable {
        enum Outcome: String, Encodable { case complete, omitted, abstained }
        let outcome: Outcome
        let cards: [KnowledgeSummary]
    }

    private let provider, binding: String
    private let generation: UInt64
    private let descriptor: Descriptor
    private let authority: any SummaryAuthority
    private var retired = false
    private let encoder = JSONEncoder()

    public init(provider: String, binding: String, generation: UInt64, dimensions: [String],
                kinds: [String], authority: any SummaryAuthority) throws {
        guard validRef(provider), validRef(binding), generation != 0,
              (1...64).contains(dimensions.count), (1...128).contains(kinds.count),
              dimensions.allSatisfy(validName), kinds.allSatisfy(validName),
              Set(dimensions).count == dimensions.count, Set(kinds).count == kinds.count
        else { throw ReadFailure.unavailable }
        self.provider = provider
        self.binding = binding
        self.generation = generation
        self.authority = authority
        descriptor = Descriptor(dimensions: dimensions, kinds: kinds)
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    }

    public func disconnect() { retired = true }

    public func read(_ operation: String, payload: Data) async throws -> Data {
        do {
            try Task.checkCancellation()
            guard !retired else { throw ReadFailure.unavailable }
            if operation == "describe" {
                guard payload == Data("{}".utf8) else { throw ReadFailure.invalid }
                return try encoder.encode(Catalog(contributions: [descriptor]))
            }
            guard let op = ReadOperation(rawValue: operation) else { throw ReadFailure.unsupported }
            guard payload.count <= 1 << 20, let input = try? JSONDecoder().decode(Input.self, from: payload),
                  try encoder.encode(input) == payload else { throw ReadFailure.denied }
            return try await respond(op, input, payload)
        } catch is CancellationError {
            throw CancellationError()
        } catch let failure as ReadFailure {
            throw failure
        } catch {
            throw ReadFailure.unavailable
        }
    }

    private func authorize(_ scope: ReadScope, operation: ReadOperation) throws -> UInt64 {
        guard !retired, scope.providerId == provider, scope.bindingId == binding,
              scope.contractVersion == Self.revision, validRef(scope.scopeRef), validRef(scope.revision),
              validName(scope.purpose), validDate(scope.expiresAt) else { throw ReadFailure.denied }
        let lease = try authority.resolve(scope.scopeRef, operation: operation)
        guard lease.generation == generation else {
            retired = true
            throw ReadFailure.unavailable
        }
        guard lease.snapshot > 0, validDate(lease.now), lease.now < scope.expiresAt,
              scope.matches(lease.scope, dimensions: descriptor.dimensions) else { throw ReadFailure.denied }
        return lease.snapshot
    }

    private func respond(_ op: ReadOperation, _ input: Input, _ payload: Data) async throws -> Data {
        guard input.tokenizer == "utf8-byte", (1...32768).contains(input.maxTokens) else { throw ReadFailure.invalid }
        let selection: Selection
        switch (op, input.query, input.ref) {
        case (.lookup, let query?, nil) where (1...2048).contains(query.unicodeScalars.count):
            selection = .query(query)
        case (.expand, nil, let ref?) where validRef(ref):
            selection = .reference(ref)
        default: throw ReadFailure.invalid
        }
        let snapshot = try authorize(input.scope, operation: op)
        let call = LedgerCall(operation: op, payload: payload, snapshot: snapshot)
        let request = SummaryRequest(call: call, scope: input.scope, selection: selection, mode: input.mode,
                                     maxTokens: input.maxTokens, snapshot: snapshot)
        try Task.checkCancellation()
        let page = try await authority.summaries(request)
        try Task.checkCancellation()
        guard page.scope == input.scope, page.snapshot == snapshot,
              try authorize(input.scope, operation: op) == snapshot else { throw ReadFailure.denied }
        let bytes = try pack(page, request: request)
        try Task.checkCancellation()
        guard try authorize(input.scope, operation: op) == snapshot else { throw ReadFailure.denied }
        return bytes
    }

    private func pack(_ page: SummaryPage, request: SummaryRequest) throws -> Data {
        let records = page.cards
        guard records.count <= 16, Set(records.map(\.ref)).count == records.count else { throw ReadFailure.conflict }
        var accepted: [KnowledgeSummary] = []
        var omitted = page.omitted
        for card in records {
            if case .reference(let ref) = request.selection, card.ref != ref { throw ReadFailure.denied }
            guard [card.ref, card.owner].allSatisfy(validRef), descriptor.kinds.contains(card.kind),
                  request.scope.permittedSources.contains(card.sourceId), request.scope.revision == card.revision,
                  validDate(card.observedAt), (1...2048).contains(card.summary.unicodeScalars.count),
                  card.evidenceRef.map(validRef) ?? [.observed, .proposed, .reproduced].contains(card.evidenceState),
                  authority.permits(card, for: request) else { throw ReadFailure.denied }
            let next = Response(outcome: omitted ? .omitted : .complete, cards: accepted + [card])
            if try encoder.encode(next).count <= request.maxTokens { accepted.append(card) }
            else { omitted = true }
        }
        let result = Response(outcome: omitted ? .omitted : accepted.isEmpty ? .abstained : .complete, cards: accepted)
        let bytes = try encoder.encode(result)
        guard bytes.count <= request.maxTokens else { throw ReadFailure.invalid }
        return bytes
    }
}
