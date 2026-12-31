import Foundation

/// One Workshop worker frame. This process has no ledger or credential source.
package enum KnowledgeWorker {
    package static let limit = 65_536
    static let offerID = "ferro-memories"
    static let descriptor = ScopedReader.Descriptor(
        dimensions: ["host/installation", "host/organization", "host/account", "host/project",
                     "host/repository", "host/worktree", "host/mission", "host/assignment", "bus/room"],
        kinds: ["ferro-memories/decision", "ferro-memories/fix", "ferro-memories/finding"]
    )

    package static func reply(to data: Data) throws -> Data {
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
            let read = try OriginalRead(original)
            guard read.operation.rawValue == frame.operation.name else { throw ReadFailure.denied }
            response = try WorkerWire.encode(ReadHandoff(schema: ReadHandoff.schemaID, id: read.id))
        default:
            throw ReadFailure.unsupported
        }
        frame.text = String(decoding: response, as: UTF8.self)
        return try WorkerWire.encode(frame)
    }
}
