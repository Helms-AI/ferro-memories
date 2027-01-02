import Foundation

struct LifecycleChallenge: Codable {
    enum Phase: String, Codable { case handshake, health }
    let schema, nonce, artifactDigest: String
    let phase: Phase

    private struct Offer: Encodable {
        let id = KnowledgeWorker.offerID
        let contract = ScopedReader.contract
        let contractVersion = ScopedReader.revision
        let schemaDigest = ScopedReader.schemaDigest
        let operations = ScopedReader.operations
        let features = ScopedReader.operations
        let transport = "exec"
        let entrypoint = "bin/ferro-memories-knowledge"
    }

    private struct AuthorityOperation: Encodable {
        let contractID = ScopedReader.contract
        let version = ScopedReader.revision
        let operation: String
    }

    private struct Reply: Encodable {
        let schema, nonce, artifactDigest: String
        let phase: Phase
        let pluginID: String
        let version = ScopedReader.version
        let offers = [Offer()]
        let operations = ScopedReader.operations.map { AuthorityOperation(operation: $0) }
        let healthy: Bool
    }

    func reply(from worker: KnowledgeWorker) throws -> Data {
        guard schema == "workshop-lifecycle-probe@1", UUID(uuidString: nonce) != nil,
              artifactDigest.wholeMatch(of: /[0-9a-f]{64}/) != nil else { throw ReadFailure.invalid }
        // The host verifies the archive. The digest here only correlates its challenge.
        let healthy = worker.hasPluginIdentity && (try? exerciseDiscovery(worker)) == true
        return try WorkerWire.encode(Reply(schema: schema, nonce: nonce, artifactDigest: artifactDigest,
                                           phase: phase, pluginID: worker.descriptor.owner, healthy: healthy))
    }

    /// Check local executable readiness without contacting an authority or claiming a live grant.
    private func exerciseDiscovery(_ worker: KnowledgeWorker) throws -> Bool {
        let request = SPIRequest(spi: "0.2", id: nonce, op: "describe", contract: ScopedReader.contract,
                                 params: [String: String]())
        let frame = WorkerFrame(schema: "workshop-worker@1", id: nonce,
                                operation: .init(contract: request.contract, version: ScopedReader.revision,
                                                 name: request.op),
                                text: String(decoding: try WorkerWire.encode(request), as: UTF8.self))
        let bytes = try worker.reply(to: WorkerWire.encode(frame))
        let response = try WorkerWire.decode(WorkerFrame.self, from: bytes)
        let catalog = ScopedReader.Catalog(contributions: [worker.descriptor])
        let expected = try WorkerWire.encode(SPISuccess(id: nonce, result: catalog))
        return response.id == nonce && Data(response.text.utf8) == expected &&
            Set(worker.descriptor.dimensions).isSuperset(of: KnowledgeWorker.required) &&
            worker.descriptor.operations == ["describe", ReadOperation.lookup.rawValue, ReadOperation.expand.rawValue]
    }
}
