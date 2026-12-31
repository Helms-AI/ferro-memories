import Foundation
import Testing
@testable import FerroScopedKnowledge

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
            let id, owner, health: String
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
    try invoke(bytes: JSONEncoder().encode(frame))
}

private func invoke(bytes inputBytes: Data) throws -> ProcessReply {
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
    try input.fileHandleForWriting.write(contentsOf: inputBytes)
    try input.fileHandleForWriting.close()
    let bytes = try output.fileHandleForReading.readToEnd() ?? Data()
    task.waitUntilExit()
    return ProcessReply(status: task.terminationStatus, output: bytes)
}

@Test func workerRequiresOneBoundedAndCorrelatedFrame() throws {
    let original = try JSONEncoder().encode(Frame("describe"))
    let text = String(decoding: original, as: UTF8.self)
    for (before, after) in [
        ("workshop-worker@1", "workshop-worker@2"), ("9aef3541", "invalid"),
        ("0.1.0", "0.2.0"), ("project-knowledge@0.1", "other@0.1"),
        ("spi-7", ""), ("0.2", "0.3")
    ] {
        let bytes = Data(text.replacingOccurrences(of: before, with: after).utf8)
        let response = try invoke(bytes: bytes)
        #expect(response.status != 0 && response.output.isEmpty)
    }
    let exact = original + Data(repeating: 32, count: 65_536 - original.count)
    #expect(try invoke(bytes: exact).status == 0)
    for bytes in [original + original, exact + Data([32]), Data([255])] {
        let response = try invoke(bytes: bytes)
        #expect(response.status != 0 && response.output.isEmpty)
    }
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
    #expect(discovery.provider == "ferro-memories")
    try #require(discovery.result.contributions.count == 1)
    let entry = discovery.result.contributions[0]
    #expect(entry.id == "ferro-memories/retrieval")
    #expect(entry.owner == "ferro.memories" && entry.health == "healthy")
    #expect(entry.operations == ScopedReader.operations)
    #expect(!entry.dimensions.isEmpty && !entry.kinds.isEmpty)
}

@Test func workerRejectsUnscopedOrConfusedFrames() throws {
    for frame in [
        Frame("lookup", params: #"{"query":"private"}"#),
        Frame("expand", params: #"{"ref":"private"}"#),
        Frame("describe", params: #"{"grant":"private"}"#),
        Frame("describe", params: "[]"),
        Frame("describe", params: #""private""#),
        Frame("lookup", innerName: "describe"),
        Frame("ingest")
    ] {
        let response = try invoke(frame)
        #expect(response.status != 0)
        #expect(response.output.isEmpty)
    }
}

private let fixtureScope = """
{"scopeRef":"scope-a","bindingId":"binding-a","providerId":"ferro.memories","contractVersion":"0.1.0",\
"purpose":"host/investigate","permittedSources":["manual"],"revision":"r1","expiresAt":"2099-01-01T00:00:00Z",\
"revocationGeneration":3,"dimensions":[{"id":"host/project","valueRef":"alpha","mandatory":true},\
{"id":"host/account","valueRef":"first","mandatory":true},\
{"id":"host/installation","valueRef":"installation-a","mandatory":true},\
{"id":"host/target","valueRef":"target-a","mandatory":true},\
{"id":"host/revision","valueRef":"r1","mandatory":true}]}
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
        ("ferro.memories", "other"), ("0.1.0", "0.1.1"), ("binding-a", ""),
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

private let handoff = Data(#"{"schema":"workshop-knowledge-handoff@1","id":"spi-7"}"#.utf8)

@MainActor private final class FixtureAuthority {
    var authorized = false
    var permitted: ReadOperation = .lookup
    var snapshot: UInt64 = 5
    var revokeDuringLoad = false
    var allowCard = true
    var calls: [LedgerCall] = []
    let scope: ReadScope

    init(scopeJSON: String = fixtureScope) throws {
        scope = try JSONDecoder().decode(ReadScope.self, from: Data(scopeJSON.utf8))
    }

    func session() throws -> WorkshopKnowledgeSession {
        let ledger = InjectedLedger(resolve: { reference, operation in
            guard self.authorized, reference == self.scope.scopeRef, operation == self.permitted else {
                throw ReadFailure.denied
            }
            return ReadLease(scope: self.scope, generation: 1, snapshot: self.snapshot, now: "2026-01-01T00:00:00Z")
        }, load: { call in
            self.calls.append(call)
            if self.revokeDuringLoad { self.snapshot += 1 }
            let projection = """
            {"outcome":"complete","cards":[{"ref":"private-reference","kind":"ferro-memories/decision",\
            "sourceId":"manual","owner":"author","revision":"r1","observedAt":"2025-01-01T00:00:00Z",\
            "summary":"Authorized summary","freshness":"current","evidenceState":"observed"}]}
            """
            return LedgerResult(snapshot: call.snapshot, payload: Data(projection.utf8))
        }, validate: { card, request in
            self.allowCard && request.scope == self.scope && card.summary == "Authorized summary"
        })
        return try WorkshopKnowledgeSession(binding: "binding-a", generation: 1, ledger: ledger)
    }
}

@Test @MainActor func completionRequiresIndependentAuthorityAndOriginalRequest() async throws {
    let authority = try FixtureAuthority()
    let session = try authority.session()
    let original = Data(Frame("lookup", params: parameters("lookup")).text.utf8)
    let denied = try session.prepare(protectedScope: authority.scope, original: original)
    await #expect(throws: ReadFailure.denied) { try await denied.complete(control: handoff) }
    authority.authorized = true
    for forged in [
        #"{"schema":"workshop-knowledge-handoff@1","id":"different"}"#,
        #"{"schema":"workshop-knowledge-handoff@2","id":"spi-7"}"#,
        #"{"schema":"workshop-knowledge-handoff@1","id":"spi-7","query":"changed"}"#,
        #"{"schema":"workshop-knowledge-handoff@1","id":"spi-7","endpoint":"other"}"#,
        #"{"schema":"workshop-knowledge-handoff@1","id":"spi-7","grant":true}"#,
        #"{"schema":"workshop-knowledge-handoff@1","id":"spi-7","id":"spi-7"}"#
    ] {
        let pending = try session.prepare(protectedScope: authority.scope, original: original)
        await #expect(throws: ReadFailure.denied) { try await pending.complete(control: Data(forged.utf8)) }
    }
    let expansion = Frame("expand", params: parameters("expand"))
    let expand = try session.prepare(protectedScope: authority.scope, original: Data(expansion.text.utf8))
    await #expect(throws: ReadFailure.denied) { try await expand.complete(control: handoff) }
    for (before, after) in [("first", "second"), ("alpha", "beta"), ("binding-a", "binding-b")] {
        let changed = fixtureScope.replacingOccurrences(of: before, with: after)
        let frame = Frame("lookup", params: parameters("lookup", scope: changed))
        await #expect(throws: ReadFailure.denied) {
            try await session.prepare(protectedScope: authority.scope, original: Data(frame.text.utf8)).complete(control: handoff)
        }
    }
    #expect(authority.calls.isEmpty)
    let pending = try session.prepare(protectedScope: authority.scope, original: original)
    let result = try await pending.complete(control: handoff)
    #expect(String(decoding: result, as: UTF8.self).contains("Authorized summary"))
    await #expect(throws: ReadFailure.denied) { try await pending.complete(control: handoff) }
    try #require(authority.calls.count == 1)
    #expect(authority.calls[0].operation == .lookup)
    #expect(String(decoding: authority.calls[0].payload, as: UTF8.self).contains("private question"))
    authority.allowCard = false
    await #expect(throws: ReadFailure.denied) {
        try await session.prepare(protectedScope: authority.scope, original: original).complete(control: handoff)
    }
    authority.allowCard = true
    authority.revokeDuringLoad = true
    await #expect(throws: ReadFailure.denied) {
        try await session.prepare(protectedScope: authority.scope, original: original).complete(control: handoff)
    }
    let retired = try session.prepare(protectedScope: authority.scope, original: original)
    session.disconnect()
    await #expect(throws: ReadFailure.unavailable) { try await retired.complete(control: handoff) }
    #expect(authority.calls.count == 3)
}

@Test @MainActor func expansionUsesTheOriginalReferenceAndItsOwnGrant() async throws {
    let authority = try FixtureAuthority()
    authority.authorized = true
    authority.permitted = .expand
    let session = try authority.session()
    let frame = Frame("expand", params: parameters("expand"))
    let worker = try invoke(frame)
    try #require(worker.status == 0)
    let response = try JSONDecoder().decode(Frame.self, from: worker.output)
    let pending = try session.prepare(protectedScope: authority.scope, original: Data(frame.text.utf8))
    let result = try await pending.complete(control: Data(response.text.utf8))
    #expect(String(decoding: result, as: UTF8.self).contains("Authorized summary"))
    try #require(authority.calls.count == 1)
    #expect(authority.calls[0].operation == .expand)
    #expect(String(decoding: authority.calls[0].payload, as: UTF8.self).contains("private-reference"))
    let other = parameters("expand").replacingOccurrences(of: "private-reference", with: "other")
    let changed = Data(Frame("expand", params: other).text.utf8)
    let rejected = try session.prepare(protectedScope: authority.scope, original: changed)
    await #expect(throws: ReadFailure.denied) { try await rejected.complete() }
}

@Test @MainActor func protectedCompletionCorrelatesAndPreservesTheBudget() async throws {
    struct Receipt: Decodable {
        struct Result: Decodable {
            let cards: [KnowledgeSummary]
            let outcome: String
        }
        let ok: Bool
        let id, spi, provider, contractVersion: String
        let result: Result
    }
    let authority = try FixtureAuthority()
    authority.authorized = true
    let session = try authority.session()
    let original = Data(Frame("lookup", params: parameters("lookup", budget: 150)).text.utf8)
    let other = fixtureScope.replacingOccurrences(of: "alpha", with: "beta")
    let wrongScope = try JSONDecoder().decode(ReadScope.self, from: Data(other.utf8))
    #expect(throws: ReadFailure.denied) {
        try session.prepare(protectedScope: wrongScope, original: original)
    }
    #expect(authority.calls.isEmpty)
    let pending = try session.prepare(protectedScope: authority.scope, original: original)
    let reply = try await pending.complete()
    let receipt = try JSONDecoder().decode(Receipt.self, from: reply)
    #expect(receipt.ok && receipt.id == "spi-7")
    #expect(receipt.spi == "0.2" && receipt.provider == "ferro-memories")
    #expect(receipt.contractVersion == "0.1.0")
    #expect(receipt.result.cards.isEmpty && receipt.result.outcome == "omitted")
    #expect(!String(decoding: reply, as: UTF8.self).contains("private"))
    await #expect(throws: ReadFailure.denied) { try await pending.complete() }
    #expect(authority.calls.count == 1)
}

@Test func workerDeclarationMatchesDiscovery() throws {
    let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let sidecar = package.appendingPathComponent("Workshop/Resources/knowledge-handoff.json")
    let metadata = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: sidecar))
    let response = try invoke(Frame("describe"))
    let reply = try JSONDecoder().decode(Frame.self, from: response.output)
    let discovery = try JSONDecoder().decode(Discovery.self, from: Data(reply.text.utf8))
    #expect(metadata == ["schema": "workshop-knowledge-handoff@1", "offerID": discovery.provider])
}

private struct ProbeResponse: Decodable {
    struct Offer: Decodable {
        let id, contract, contractVersion, schemaDigest, transport, entrypoint: String
        let operations, features: [String]
    }
    struct Operation: Decodable {
        let contractID, version, operation: String
    }
    let schema, nonce, phase, artifactDigest, pluginID, version: String
    let offers: [Offer]
    let operations: [Operation]
    let healthy: Bool
}

private let nonce = "9AEF3541-8888-4111-9111-001122334455"
private let digest = String(repeating: "a7", count: 32)

private func challenge(_ phase: String) -> String {
    #"{"schema":"workshop-lifecycle-probe@1","nonce":"\#(nonce)","phase":"\#(phase)","artifactDigest":"\#(digest)"}"#
}

private func discover() throws -> Discovery {
    let response = try invoke(Frame("describe"))
    let frame = try JSONDecoder().decode(Frame.self, from: response.output)
    return try JSONDecoder().decode(Discovery.self, from: Data(frame.text.utf8))
}

@Test func handshakeAndHealthReportTheWorkerDeclaration() throws {
    let catalog = try discover()
    let declared = try #require(catalog.result.contributions.first)
    for phase in ["handshake", "health"] {
        let response = try invoke(bytes: Data(challenge(phase).utf8))
        try #require(response.status == 0)
        let reply = try JSONDecoder().decode(ProbeResponse.self, from: response.output)
        #expect(reply.schema == "workshop-lifecycle-probe@1" && reply.phase == phase)
        #expect(reply.nonce == nonce && reply.artifactDigest == digest)
        #expect(reply.pluginID == declared.owner && reply.version == ScopedReader.version)
        try #require(reply.offers.count == 1)
        let offer = reply.offers[0]
        #expect(offer.id == catalog.provider && offer.id == "ferro-memories")
        #expect(offer.contract == ScopedReader.contract && offer.contractVersion == ScopedReader.revision)
        #expect(offer.schemaDigest == ScopedReader.schemaDigest && offer.operations == ScopedReader.operations)
        #expect(offer.transport == "exec" && offer.entrypoint == "bin/ferro-memories-knowledge")
        #expect(offer.features == ScopedReader.operations)
        #expect(reply.operations.map(\.operation) == ScopedReader.operations)
        #expect(reply.operations.allSatisfy { $0.contractID == offer.contract && $0.version == offer.contractVersion })
        #expect(reply.healthy)
    }
}

@Test func lifecycleRejectsMalformedOrReflectedClaims() throws {
    for (before, after) in [
        ("probe@1", "probe@2"), (nonce, "not-a-uuid"), (digest, digest.uppercased()),
        (digest, String(digest.dropLast())), (digest, String(repeating: "g", count: 64)),
        ("health", "unknown"), (#""phase""#, #""phase":"handshake","phase""#),
        (#""phase""#, #""pluginID":"substituted.owner","phase""#),
        (#""phase""#, #""healthy":true,"phase""#), (#""phase""#, #""offers":[],"phase""#),
        (#""phase""#, #""token":"private","phase""#)
    ] {
        let input = challenge("health").replacingOccurrences(of: before, with: after)
        let response = try invoke(bytes: Data(input.utf8))
        #expect(response.status != 0 && response.output.isEmpty)
    }
}

@Test func workshopRequiresTheCompleteHistoricalScope() throws {
    let catalog = try discover()
    let item = try #require(catalog.result.contributions.first)
    let required = ["host/installation", "host/project", "host/account", "host/target", "host/revision"]
    for id in required {
        #expect(item.dimensions.contains(id))
        let absent = fixtureScope.replacingOccurrences(of: id, with: "host/worktree")
        let field = try #require(fixtureScope.range(of: id))
        let offset = try #require(fixtureScope.range(of: #""mandatory":true"#, range: field.upperBound..<fixtureScope.endIndex))
        let optional = fixtureScope.replacingCharacters(in: offset, with: #""mandatory":false"#)
        for scope in [absent, optional] {
            let reply = try invoke(Frame("lookup", params: parameters("lookup", scope: scope)))
            #expect(reply.status != 0 && reply.output.isEmpty)
        }
    }
    let inconsistent = fixtureScope.replacingOccurrences(of: #""revision":"r1""#, with: #""revision":"r2""#)
    let invalid = try invoke(Frame("expand", params: parameters("expand", scope: inconsistent)))
    #expect(invalid.status != 0 && invalid.output.isEmpty)
}

@Test @MainActor func scopeUsesThePluginOwnerAndNeverAnOfferOrAnotherPrincipal() async throws {
    let catalog = try discover()
    let entry = try #require(catalog.result.contributions.first)
    #expect(entry.owner != catalog.provider)
    #expect(entry.owner.contains("."))
    func replacingOwner(_ owner: String) -> String {
        fixtureScope.replacingOccurrences(of: #""providerId":"ferro.memories""#, with: #""providerId":"\#(owner)""#)
    }
    for owner in [catalog.provider, entry.id, "other.provider"] {
        let scope = replacingOwner(owner)
        let frame = Frame("lookup", params: parameters("lookup", scope: scope))
        let reply = try invoke(frame)
        #expect(reply.status != 0 && reply.output.isEmpty)
        // Even mutually consistent caller fields and a substituted lease cannot select the provider.
        let authority = try FixtureAuthority(scopeJSON: scope)
        authority.authorized = true
        let session = try authority.session()
        await #expect(throws: ReadFailure.denied) {
            try await session.prepare(protectedScope: authority.scope, original: Data(frame.text.utf8)).complete()
        }
        #expect(authority.calls.isEmpty)
    }
    let scope = replacingOwner(entry.owner)
    let frame = Frame("lookup", params: parameters("lookup", scope: scope))
    let authority = try FixtureAuthority(scopeJSON: scope)
    authority.authorized = true
    let session = try authority.session()
    let pending = try session.prepare(protectedScope: authority.scope, original: Data(frame.text.utf8))
    let output = try await pending.complete()
    #expect(String(decoding: output, as: UTF8.self).contains(#""provider":"ferro-memories""#))
    #expect(authority.calls.count == 1)
}

@Test @MainActor func changedTargetOrRevisionGrantCannotLoadTheLedger() async throws {
    let original = Data(Frame("lookup", params: parameters("lookup")).text.utf8)
    let protected = try FixtureAuthority()
    for (before, after) in [("target-a", "target-b"), ("r1", "r2"), ("host/revision", "host/worktree")] {
        let grant = fixtureScope.replacingOccurrences(of: before, with: after)
        let authority = try FixtureAuthority(scopeJSON: grant)
        authority.authorized = true
        let session = try authority.session()
        let pending = try session.prepare(protectedScope: protected.scope, original: original)
        await #expect(throws: ReadFailure.denied) { try await pending.complete() }
        #expect(authority.calls.isEmpty)
    }
}

@Test func packagedProbesPinOwnerAndPreserveRouting() throws {
    let response = try invoke(Frame("describe"))
    let frame = try JSONDecoder().decode(Frame.self, from: response.output)
    let catalog = try JSONDecoder().decode(Discovery.self, from: Data(frame.text.utf8))
    let owner = try #require(catalog.result.contributions.first?.owner)
    #expect(owner == "ferro.memories")
    #expect(catalog.provider == "ferro-memories")
    for phase in ["handshake", "health"] {
        let worker = try invoke(bytes: Data(challenge(phase).utf8))
        try #require(worker.status == 0)
        let probe = try JSONDecoder().decode(ProbeResponse.self, from: worker.output)
        #expect(probe.pluginID == owner && probe.version == ScopedReader.version)
        #expect(probe.offers.map(\.id) == [catalog.provider])
        #expect(probe.phase == phase && probe.artifactDigest == digest && probe.nonce == nonce)
        #expect(probe.healthy)
    }
    for id in [catalog.provider, "fixture.knowledge", "other.owner", "Ferro.memories"] {
        let scope = fixtureScope.replacingOccurrences(of: "ferro.memories", with: id)
        for op in ["lookup", "expand"] {
            let reply = try invoke(Frame(op, params: parameters(op, scope: scope)))
            #expect(reply.status == 64 && reply.output.isEmpty)
        }
    }
}

@Test @MainActor func unqualifiedPackageCannotOpenCompletionEvenWithAnInjectedLedger() throws {
    let ledger = InjectedLedger(resolve: { _, _ in
        Issue.record("An unqualified build must never consult the ledger.")
        throw ReadFailure.denied
    }, load: { _ in throw ReadFailure.denied }, validate: { _, _ in false })
    for id in [nil, "ferro-memories", "", ".invalid"] {
        let worker = KnowledgeWorker(pluginID: id)
        for phase in ["handshake", "health"] {
            let response = worker.run(Data(challenge(phase).utf8))
            try #require(response.status == 0)
            let probe = try JSONDecoder().decode(ProbeResponse.self, from: response.output)
            #expect(!probe.healthy)
        }
        #expect(throws: ReadFailure.unavailable) {
            try WorkshopKnowledgeSession(worker: worker, binding: "binding-a", generation: 1, ledger: ledger)
        }
    }
}

@Test @MainActor func installedIdentityCannotSubstituteForCurrentAuthority() async throws {
    let principal = try FixtureAuthority()
    let frame = Frame("lookup", params: parameters("lookup"))
    let original = Data(frame.text.utf8)
    let response = try invoke(frame)
    try #require(response.status == 0)
    let control = try JSONDecoder().decode(Frame.self, from: response.output)
    let session = try principal.session()
    let pending = try session.prepare(protectedScope: principal.scope, original: original)
    await #expect(throws: ReadFailure.denied) {
        try await pending.complete(control: Data(control.text.utf8))
    }
    #expect(principal.calls.isEmpty)

    for substitute in ["ferro-memories", "other.owner"] {
        let foreign = try FixtureAuthority(scopeJSON: fixtureScope.replacingOccurrences(of: "ferro.memories", with: substitute))
        foreign.authorized = true
        let other = try foreign.session()
        let valid = try other.prepare(protectedScope: principal.scope, original: original)
        await #expect(throws: ReadFailure.denied) { try await valid.complete() }
        #expect(foreign.calls.isEmpty)
    }

    principal.authorized = true
    let revoked = try session.prepare(protectedScope: principal.scope, original: original)
    principal.authorized = false
    await #expect(throws: ReadFailure.denied) { try await revoked.complete() }
    #expect(principal.calls.isEmpty)
    principal.authorized = true
    await #expect(throws: ReadFailure.denied) { try await revoked.complete() }
    #expect(principal.calls.isEmpty)
}
