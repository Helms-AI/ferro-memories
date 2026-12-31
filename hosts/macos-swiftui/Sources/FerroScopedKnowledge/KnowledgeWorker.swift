import Foundation

/// One Workshop invocation. This process has no ledger or credential source.
package struct KnowledgeWorker: Sendable {
    package static let limit = 65_536
    static let offerID = "ferro-memories"
    static let required = ["host/installation", "host/project", "host/account", "host/target", "host/revision"]

    // No Workshop plugin identity has been assigned to this source distribution.
    // Until it is pinned, expose only unavailable metadata and negative health.
    package static let installed = KnowledgeWorker(pluginID: nil)
    let descriptor: ScopedReader.Descriptor
    let hasPluginIdentity: Bool

    init(pluginID: String?) {
        let owner = pluginID ?? ScopedReader.Descriptor.injectedOwner
        let qualified = pluginID != nil && owner != Self.offerID && owner.utf8.count <= 255 &&
            owner.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9_-]*(?:\.[A-Za-z0-9][A-Za-z0-9_-]*)+/) != nil
        hasPluginIdentity = qualified
        descriptor = ScopedReader.Descriptor(
            owner: owner,
            dimensions: Self.required + ["host/organization", "host/repository", "host/worktree",
                                         "host/mission", "host/assignment", "bus/room"],
            kinds: ["ferro-memories/decision", "ferro-memories/fix", "ferro-memories/finding"],
            health: qualified ? "healthy" : "unavailable"
        )
    }

    func accepts(_ scope: ReadScope) -> Bool {
        guard hasPluginIdentity, scope.isValid(for: descriptor.owner, dimensions: descriptor.dimensions),
              scope.dimensions.first(where: { $0.id == "host/revision" })?.valueRef == scope.revision
        else { return false }
        let mandatory = Set(scope.dimensions.filter(\.mandatory).map(\.id))
        return mandatory.isSuperset(of: Self.required)
    }

    package struct Response {
        package let status: Int32
        package let output: Data
    }

    package func run(_ data: Data) -> Response {
        do {
            let bytes: Data
            if let challenge = try? WorkerWire.decode(LifecycleChallenge.self, from: data) {
                bytes = try challenge.reply(from: self)
            } else {
                bytes = try reply(to: data)
            }
            guard bytes.count <= Self.limit else { throw ReadFailure.invalid }
            return Response(status: 0, output: bytes)
        } catch {
            return Response(status: 64, output: Data())
        }
    }

    func reply(to data: Data) throws -> Data {
        var frame = try WorkerWire.decode(WorkerFrame.self, from: data)
        guard frame.schema == "workshop-worker@1", UUID(uuidString: frame.id) != nil,
              frame.operation.contract == ScopedReader.contract,
              frame.operation.version == ScopedReader.revision else { throw ReadFailure.denied }
        let original = Data(frame.text.utf8)
        let response: Data
        switch frame.operation.name {
        case "describe":
            let request = try WorkerWire.decode(SPIRequest<[String: String]>.self, from: original)
            try request.validate()
            guard request.op == frame.operation.name, request.params.isEmpty else { throw ReadFailure.denied }
            let catalog = ScopedReader.Catalog(contributions: [descriptor])
            response = try WorkerWire.encode(SPISuccess(id: request.id, result: catalog))
        case "lookup", "expand":
            let read = try OriginalRead(original, worker: self)
            guard read.operation.rawValue == frame.operation.name else { throw ReadFailure.denied }
            response = try WorkerWire.encode(ReadHandoff(schema: ReadHandoff.schemaID, id: read.id))
        default:
            throw ReadFailure.unsupported
        }
        frame.text = String(decoding: response, as: UTF8.self)
        return try WorkerWire.encode(frame)
    }
}
