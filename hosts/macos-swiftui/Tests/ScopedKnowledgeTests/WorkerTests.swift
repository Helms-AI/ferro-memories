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

private let fixtureScope = """
{"scopeRef":"scope-a","bindingId":"binding-a","providerId":"ferro-memories","contractVersion":"0.1.0",\
"purpose":"host/investigate","permittedSources":["manual"],"revision":"r1","expiresAt":"2099-01-01T00:00:00Z",\
"revocationGeneration":3,"dimensions":[{"id":"host/project","valueRef":"alpha","mandatory":true},\
{"id":"host/account","valueRef":"first","mandatory":true}]}
"""

private func parameters(_ operation: String, scope: String = fixtureScope, budget: Int = 600) -> String {
    let selection = operation == "lookup" ? #""query":"private question""# : #""ref":"private-reference""#
    return #"{"scope":\#(scope),"mode":"read","tokenizer":"utf8-byte","maxTokens":\#(budget),\#(selection)}"#
}

@Test func workerReturnsOnlyTheOriginalCorrelation() throws {
    for name in ["lookup", "expand"] {
        let frame = Frame(name, params: parameters(name))
        let response = try invoke(frame)
        try #require(response.status == 0)
        let reply = try JSONDecoder().decode(Frame.self, from: response.output)
        #expect(reply.schema == frame.schema)
        #expect(reply.operation == frame.operation)
        #expect(reply.id == frame.id)
        let control = try JSONDecoder().decode([String: String].self, from: Data(reply.text.utf8))
        #expect(control == ["schema": "workshop-knowledge-handoff@1", "id": "spi-7"])
        #expect(!String(decoding: response.output, as: UTF8.self).contains("private"))
    }
}

@Test func workerChecksIdentityAndAllScopeFieldsBeforeHandoff() throws {
    for (before, after) in [
        ("ferro-memories", "other"), ("0.1.0", "0.1.1"), ("binding-a", ""),
        ("scope-a", ""), ("2099-", "2000-"), ("host/project", "unknown/project"),
        ("host/account", "host/project"), ("first", ""), ("[\"manual\"]", "[]"),
        ("\"revision\"", "\"grant\":true,\"revision\"")
    ] {
        let scope = fixtureScope.replacingOccurrences(of: before, with: after)
        let response = try invoke(Frame("lookup", params: parameters("lookup", scope: scope)))
        #expect(response.status != 0 && response.output.isEmpty)
    }
    for invalid in [
        parameters("expand"), parameters("lookup", budget: 0), parameters("lookup", budget: 32769),
        parameters("lookup").replacingOccurrences(of: "utf8-byte", with: "unknown"),
        parameters("lookup").replacingOccurrences(of: "private question", with: ""),
        parameters("lookup").replacingOccurrences(of: #""query""#, with: #""query":"override","query""#),
        parameters("lookup").replacingOccurrences(of: #""query""#, with: #""endpoint":"untrusted","query""#)
    ] {
        let response = try invoke(Frame("lookup", params: invalid))
        #expect(response.status != 0 && response.output.isEmpty)
    }
}
