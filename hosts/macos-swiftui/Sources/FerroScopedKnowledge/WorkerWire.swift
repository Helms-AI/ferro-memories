import Foundation

enum WorkerWire {
    static func encode<Value: Encodable>(_ value: Value) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    static func decode<Value: Codable>(_ type: Value.Type, from bytes: Data) throws -> Value {
        guard bytes.count <= KnowledgeWorker.limit, !bytes.contains(0),
              String(data: bytes, encoding: .utf8) != nil,
              let value = try? JSONDecoder().decode(type, from: bytes),
              try fieldCount(bytes) == fieldCount(encode(value)) else { throw ReadFailure.denied }
        return value
    }

    // All wire types use synthesized Codable with no defaults or custom keys.
    // Every ignored field, duplicate key or explicit null adds a member that
    // cannot survive typed re-encoding. Accept any key order and escaped strings.
    private static func fieldCount(_ json: Data) throws -> Int {
        var fields = 0
        var quoted = false
        var escaped = false
        var comma = false
        for byte in json {
            if quoted {
                if escaped { escaped = false }
                else if byte == 92 { escaped = true }
                else if byte == 34 { quoted = false }
                continue
            }
            switch byte {
            case 9, 10, 13, 32: continue
            case 34: quoted = true
            case 58: fields += 1
            case 93, 125: if comma { throw ReadFailure.denied }
            default: break
            }
            comma = byte == 44
        }
        return fields
    }
}

struct WorkerFrame: Codable {
    struct Operation: Codable {
        let contract, version, name: String
    }
    let schema, id: String
    let operation: Operation
    var text: String
}

struct SPIRequest<Parameters: Codable>: Codable {
    let spi, id, op: String
    let contract: String
    let params: Parameters

    func validate() throws {
        guard spi == "0.2", validRef(id), contract == ScopedReader.contract else { throw ReadFailure.denied }
    }
}

struct SPISuccess<Payload: Encodable>: Encodable {
    let spi = "0.2"
    let id: String
    let ok = true
    let provider = KnowledgeWorker.offerID
    let contractVersion = ScopedReader.revision
    let result: Payload
}

struct ReadHandoff: Codable {
    static let schemaID = "workshop-knowledge-handoff@1"
    let schema, id: String
}

struct OriginalRead {
    let operation: ReadOperation
    let id: String
    let scope: ReadScope
    let payload: Data

    init(_ data: Data) throws {
        let request = try WorkerWire.decode(SPIRequest<ScopedReader.Input>.self, from: data)
        try request.validate()
        let scope = request.params.scope
        guard let operation = ReadOperation(rawValue: request.op),
              scope.isValid(for: KnowledgeWorker.offerID, dimensions: KnowledgeWorker.descriptor.dimensions),
              scope.expiresAt > ISO8601DateFormatter().string(from: Date()) else { throw ReadFailure.denied }
        _ = try request.params.selection(for: operation)
        self.operation = operation
        self.scope = scope
        id = request.id
        payload = try WorkerWire.encode(request.params)
    }
}
