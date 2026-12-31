import Foundation
import Testing
import FerroScopedKnowledge

private struct Frame: Codable {
    struct Operation: Codable, Equatable {
        let contract, version, name: String
    }

    let schema, id: String
    let operation: Operation
    let text: String

    init(_ name: String, params: String = "{}", innerName: String? = nil) {
        schema = "workshop-worker@1"
        id = "9aef3541-8888-4111-9111-001122334455"
        operation = Operation(contract: "project-knowledge@0.1", version: "0.1.0", name: name)
        text = #"{"spi":"0.2","id":"spi-7","contract":"project-knowledge@0.1","op":"\#(innerName ?? name)","params":\#(params)}"#
    }
}

private struct Discovery: Decodable {
    struct Result: Decodable {
        struct Contribution: Decodable {
            let id: String
            let operations, dimensions, kinds: [String]
        }
        let contributions: [Contribution]
    }
    let spi, id, provider, contractVersion: String
    let ok: Bool
    let result: Result
}

private struct ProcessReply {
    let status: Int32
    let output: Data
}

private func invoke(_ frame: Frame) throws -> ProcessReply {
    let products = Bundle.module.bundleURL.deletingLastPathComponent()
    let executable = products.appendingPathComponent("ferro-memories-knowledge")
    try #require(FileManager.default.isExecutableFile(atPath: executable.path),
                 "The separate knowledge worker must ship as a SwiftPM executable")
    let task = Process()
    task.executableURL = executable
    task.environment = [:]
    let input = Pipe()
    let output = Pipe()
    task.standardInput = input
    task.standardOutput = output
    try task.run()
    try input.fileHandleForWriting.write(contentsOf: JSONEncoder().encode(frame))
    try input.fileHandleForWriting.close()
    let bytes = try output.fileHandleForReading.readToEnd() ?? Data()
    task.waitUntilExit()
    return ProcessReply(status: task.terminationStatus, output: bytes)
}

@Test func workerDescribesWithoutPrivateState() throws {
    let frame = Frame("describe")
    let response = try invoke(frame)
    try #require(response.status == 0)
    let reply = try JSONDecoder().decode(Frame.self, from: response.output)
    #expect(reply.schema == frame.schema)
    #expect(reply.id == frame.id)
    #expect(reply.operation == frame.operation)
    let discovery = try JSONDecoder().decode(Discovery.self, from: Data(reply.text.utf8))
    #expect(discovery.ok)
    #expect(discovery.spi == "0.2")
    #expect(discovery.id == "spi-7")
    #expect(discovery.contractVersion == ScopedReader.revision)
    #expect(!discovery.provider.isEmpty)
    try #require(discovery.result.contributions.count == 1)
    let entry = discovery.result.contributions[0]
    #expect(entry.id == "ferro-memories/retrieval")
    #expect(entry.operations == ScopedReader.operations)
    #expect(!entry.dimensions.isEmpty && !entry.kinds.isEmpty)
}

@Test func workerRejectsUnscopedOrConfusedFrames() throws {
    for frame in [
        Frame("lookup", params: #"{"query":"private"}"#),
        Frame("expand", params: #"{"ref":"private"}"#),
        Frame("describe", params: #"{"grant":"private"}"#),
        Frame("lookup", innerName: "describe"),
        Frame("ingest")
    ] {
        let response = try invoke(frame)
        #expect(response.status != 0)
        #expect(response.output.isEmpty)
    }
}
