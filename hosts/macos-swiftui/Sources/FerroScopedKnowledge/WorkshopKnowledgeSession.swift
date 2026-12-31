import Foundation

/// Construct only in the independently authenticated provider component.
/// The protected session supplies installation identity and live ledger callbacks.
@MainActor
public final class WorkshopKnowledgeSession {
    private let worker: KnowledgeWorker
    private let binding: String
    private let reader: ScopedReader

    public convenience init(binding: String, generation: UInt64, ledger: InjectedLedger) throws {
        try self.init(worker: .installed, binding: binding, generation: generation, ledger: ledger)
    }

    init(worker: KnowledgeWorker, binding: String, generation: UInt64, ledger: InjectedLedger) throws {
        guard worker.hasPluginIdentity else { throw ReadFailure.unavailable }
        let descriptor = worker.descriptor
        self.worker = worker
        self.binding = binding
        reader = try ScopedReader(provider: descriptor.owner, binding: binding, generation: generation,
                                  dimensions: descriptor.dimensions, kinds: descriptor.kinds, authority: ledger)
    }

    public func disconnect() {
        reader.disconnect()
    }

    /// The original SPI request and scope come from the protected invocation.
    /// Neither is accepted from worker output.
    public func prepare(protectedScope: ReadScope, original: Data) throws -> PendingKnowledgeRead {
        let request = try OriginalRead(original, worker: worker)
        guard protectedScope.bindingId == binding, request.scope == protectedScope else { throw ReadFailure.denied }
        return PendingKnowledgeRead(request: request, reader: reader)
    }
}

/// One use per invocation. Consume the request before crossing an async boundary.
@MainActor
public final class PendingKnowledgeRead {
    private var request: OriginalRead?
    private let reader: ScopedReader

    fileprivate init(request: OriginalRead, reader: ScopedReader) {
        self.request = request
        self.reader = reader
    }

    /// Workshop already matched the worker reply and checked its successful exit.
    public func complete() async throws -> Data {
        try await respond(to: take())
    }

    /// For an integration that also supplies the original two-field control.
    public func complete(control: Data) async throws -> Data {
        let read = try take()
        let handoff = try WorkerWire.decode(ReadHandoff.self, from: control)
        guard handoff.schema == ReadHandoff.schemaID, handoff.id == read.id else { throw ReadFailure.denied }
        return try await respond(to: read)
    }

    private func take() throws -> OriginalRead {
        guard let request else { throw ReadFailure.denied }
        self.request = nil
        return request
    }

    private func respond(to read: OriginalRead) async throws -> Data {
        let bytes = try await reader.read(read.operation.rawValue, payload: read.payload)
        try Task.checkCancellation()
        let result = try JSONDecoder().decode(ScopedReader.Response.self, from: bytes)
        return try WorkerWire.encode(SPISuccess(id: read.id, result: result))
    }
}
