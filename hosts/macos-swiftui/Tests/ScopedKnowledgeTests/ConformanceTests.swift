import CryptoKit
import Foundation
import Testing
import FerroScopedKnowledge

@Test func scopedReleaseIdentity() {
    #expect(ScopedReader.contract == "project-knowledge@0.1")
    #expect(ScopedReader.revision == "0.1.0")
}

private func vector<T: Decodable>(_ name: String, _ digest: String) throws -> T {
    let file = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Vectors"))
    let data = try Data(contentsOf: file)
    try #require(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == digest)
    return try JSONDecoder().decode(T.self, from: data)
}

private struct Input: Codable {
    let scope: ReadScope?
    let mode: String?
    let maxTokens: Int?
    let tokenizer: String?
    let query: String?
    let ref: String?

    func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

private struct Reply: Decodable, Equatable {
    let outcome: String
    let cards: [KnowledgeSummary]
}

private struct Record: Decodable {
    let card: KnowledgeSummary
    let queries: [String]
}

private struct BehaviorKit: Decodable {
    struct Fixture: Decodable {
        struct Body: Decodable { let text: String; let `repeat`: Int }
        let grant: ReadScope
        let now, selectedProvider, installedVersion, requiredStage: String
        let installedStages: [String]
        let records: [Record]
        let privateBody: Body
    }
    struct Trial: Decodable {
        struct Setup: Decodable {
            let grant: ReadScope?
            let now, installedVersion: String?
            let installedStages: [String]?
            let selectedProvider: String?
            enum CodingKeys: CodingKey { case grant, now, installedVersion, installedStages, selectedProvider }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                grant = try c.decodeIfPresent(ReadScope.self, forKey: .grant)
                now = try c.decodeIfPresent(String.self, forKey: .now)
                installedVersion = try c.decodeIfPresent(String.self, forKey: .installedVersion)
                installedStages = try c.decodeIfPresent([String].self, forKey: .installedStages)
                selectedProvider = c.contains(.selectedProvider)
                    ? try c.decodeIfPresent(String.self, forKey: .selectedProvider) ?? "" : nil
            }
        }
        struct Request: Decodable { let op: String; let params: Input }
        struct Expectation: Decodable { let result: Reply?; let code: String?; let kind: String }
        let setup: Setup
        let request: Request
        let expected: Expectation
        let id, interruption: String
        let dispatches: [String]
        let `repeat`: Int
    }
    let fixture: Fixture
    let cases: [Trial]
}

@MainActor
private final class LocalLedger: SummaryAuthority {
    let grant: ReadScope
    var selection: String?
    var version = "0.1.0"
    var stagesReady = true
    var now = "2026-02-01T00:00:00Z"
    var generation: UInt64 = 1
    var snapshot: UInt64 = 1
    var dispatches: [String] = []
    var change: (() throws -> Void)?
    let records: [Record]
    let privateBodies: [String]

    init(_ scope: ReadScope, records: [Record], privateBody: String = "") {
        grant = scope
        selection = scope.providerId
        self.records = records
        privateBodies = records.map { _ in privateBody }
    }

    func reader() throws -> ScopedReader {
        try ScopedReader(provider: grant.providerId, binding: grant.bindingId, generation: 1,
                         dimensions: grant.dimensions.map(\.id), kinds: Array(Set(records.map(\.card.kind))).sorted(),
                         authority: self)
    }

    func resolve(_ reference: String, operation: ReadOperation) throws -> ReadLease {
        guard let selection, !selection.isEmpty else { throw ReadFailure.unavailable }
        guard version == "0.1.0" else { throw ReadFailure.mismatch }
        guard reference == grant.scopeRef, selection == grant.providerId, stagesReady else { throw ReadFailure.denied }
        return ReadLease(scope: grant, generation: generation, snapshot: snapshot, now: now)
    }

    func summaries(_ request: SummaryRequest) async throws -> SummaryPage {
        dispatches.append(request.scope.providerId)
        let page = SummaryPage(scope: request.scope, snapshot: snapshot,
            cards: records.filter { row in
                switch request.selection {
                case .query(let text): row.queries.contains(text)
                case .reference(let id): row.card.ref == id
                }
            }.map(\.card))
        try change?()
        return page
    }

    func permits(_ card: KnowledgeSummary, for request: SummaryRequest) -> Bool {
        records.contains(where: { $0.card == card }) && !privateBodies.contains(card.summary)
    }
}

private func behavior() throws -> BehaviorKit {
    try vector("behavior", "5c8f9ed2d5d4bcacc32aabd6f442576639b7b2c33b47dcf15d2fafb673026eca")
}

@Test @MainActor func publishedBehavior() async throws {
    let suite = try behavior()
    let fixture = suite.fixture
    let hidden = String(repeating: fixture.privateBody.text, count: fixture.privateBody.repeat)
    try #require(suite.cases.count == 37)
    for trial in suite.cases {
        let setup = trial.setup
        let host = LocalLedger(setup.grant ?? fixture.grant, records: fixture.records, privateBody: hidden)
        host.selection = setup.selectedProvider ?? fixture.selectedProvider
        host.version = setup.installedVersion ?? fixture.installedVersion
        host.stagesReady = (setup.installedStages ?? fixture.installedStages).contains(fixture.requiredStage)
        host.now = setup.now ?? fixture.now
        if trial.interruption == "deadline-at-dispatch" { host.change = { throw ReadFailure.timeout } }
        let reader = try host.reader()
        let payload = try trial.request.params.data()
        for _ in 0..<trial.repeat {
            let task = Task { @MainActor in try await reader.read(trial.request.op, payload: payload) }
            if trial.interruption == "before-dispatch" { task.cancel() }
            do {
                let output = try await task.value
                let actual = try JSONDecoder().decode(Reply.self, from: output)
                #expect(actual == trial.expected.result, "\(trial.id)")
                #expect(!String(decoding: output, as: UTF8.self).contains(fixture.privateBody.text))
            } catch is CancellationError {
                #expect(trial.interruption == "before-dispatch")
            } catch let failure as ReadFailure {
                #expect(failure.rawValue == trial.expected.code, "\(trial.id)")
            }
            #expect(host.dispatches == trial.dispatches, "\(trial.id)")
            host.dispatches.removeAll()
            #expect(host.privateBodies.allSatisfy { $0 == hidden })
            #expect(host.snapshot == 1)
        }
    }
}

private struct WireKit: Decodable {
    struct Check: Decodable {
        struct Assertion: Decodable {
            let path: String
            let equals: String?
            let minItems, maxItems: Int?
        }
        let id, op: String
        let whenFeature, expectErrorCode: String?
        let expectOk: Bool
        let params: Input
        let assertions: [Assertion]?
        let `repeat`: Int?
    }
    struct Fixture: Decodable {
        struct Result: Decodable { let cards: [KnowledgeSummary]? }
        let id: String
        let params: Input
        let result: Result
    }
    let checks: [Check]
    let fixtures: [Fixture]
}

private struct WireReply: Decodable {
    struct Contribution: Decodable {
        let operations: [String]
        let permissions: [String]
        let failure: String
        let versionRange: String
    }
    let outcome: String?
    let contributions: [Contribution]?
    let cards: [KnowledgeSummary]?

    func verify(_ check: WireKit.Check.Assertion) throws {
        switch check.path {
        case "outcome": #expect(outcome == check.equals)
        case "cards.0.ref": #expect(cards?.first?.ref == check.equals)
        case "cards.0.revision": #expect(cards?.first?.revision == check.equals)
        case "cards.0.sourceId": #expect(cards?.first?.sourceId == check.equals)
        case "cards.0.evidenceRef": #expect(cards?.first?.evidenceRef == check.equals)
        case "cards": #expect(try #require(cards).count <= #require(check.maxItems))
        case "contributions":
            let offers = try #require(contributions)
            let first = try #require(offers.first)
            #expect(offers.count >= (check.minItems ?? 1))
            #expect(first.operations == ["describe", "lookup", "expand"])
            #expect(first.permissions == ["ferro-memories/read"])
            #expect(first.failure == "deny-required")
            #expect(first.versionRange == "0.1.0")
        default: Issue.record("Unrecognized assertion \(check.path)")
        }
    }
}

@Test @MainActor func publishedWire() async throws {
    let kit: WireKit = try vector("wire", "e4a22a7d5e52b5b0f5196da249d9ba31dd8b42d854d8c3da7ef46a164ff3156e")
    let query = try #require(kit.fixtures.first { $0.id == "query" })
    let scope = try #require(query.params.scope)
    let card = try #require(query.result.cards?.first)
    try #require(kit.checks.filter { $0.whenFeature == nil }.count == 22)
    for check in kit.checks {
        let host = LocalLedger(scope, records: [Record(card: card, queries: ["retry"])])
        let reader = try host.reader()
        let data = try check.params.data()
        for _ in 0..<(check.repeat ?? 1) {
            do {
                let output = try await reader.read(check.op, payload: data)
                #expect(check.whenFeature == nil && check.expectOk, "\(check.id)")
                let reply = try JSONDecoder().decode(WireReply.self, from: output)
                for assertion in check.assertions ?? [] { try reply.verify(assertion) }
            } catch let failure as ReadFailure {
                if check.whenFeature != nil {
                    #expect(failure == .unsupported && host.dispatches.isEmpty)
                } else {
                    #expect(!check.expectOk && failure.rawValue == check.expectErrorCode, "\(check.id)")
                }
            }
        }
    }
}

@Test @MainActor func inFlightRevocationAndReplacement() async throws {
    let suite = try behavior()
    let trial = try #require(suite.cases.first { $0.id == "lookup-exact" })
    let payload = try trial.request.params.data()
    for event in ["withdraw", "replace", "disconnect", "expire"] {
        let host = LocalLedger(suite.fixture.grant, records: suite.fixture.records)
        let reader = try host.reader()
        host.change = { [weak host, weak reader] in
            switch event {
            case "withdraw": host?.snapshot = 2
            case "replace": host?.generation = 2
            case "disconnect": reader?.disconnect()
            default: host?.now = "2100-01-01T00:00:00Z"
            }
        }
        await #expect(throws: ReadFailure.self) { try await reader.read("lookup", payload: payload) }
        #expect(host.dispatches.count == 1)
        if event == "replace" || event == "disconnect" {
            host.generation = 1
            host.change = nil
            await #expect(throws: ReadFailure.self) { try await reader.read("lookup", payload: payload) }
            #expect(host.dispatches.count == 1)
        }
    }
}

@Test @MainActor func injectedFerroProjection() async throws {
    let suite = try behavior()
    let scope = suite.fixture.grant
    let trial = try #require(suite.cases.first { $0.id == "expand-exact" })
    let data = try trial.request.params.data()
    let summary = suite.fixture.records[0].card
    let raw = try JSONEncoder().encode([summary])
    let projected = Data(("{\"outcome\":\"complete\",\"cards\":" + String(decoding: raw, as: UTF8.self) + "}").utf8)
    @MainActor final class State {
        var current: UInt64 = 5
        var verified = true
        var calls = 0
        var outcome = Data()
    }
    let state = State()
    state.outcome = projected
    let source = InjectedLedger(resolve: { ref, operation in
        guard ref == scope.scopeRef && operation == .expand else { throw ReadFailure.denied }
        return ReadLease(scope: scope, generation: 1, snapshot: state.current, now: suite.fixture.now)
    }, load: { call in
        state.calls += 1
        #expect(call.operation == .expand)
        #expect(call.payload == data)
        return LedgerResult(snapshot: 5, payload: state.outcome)
    }, validate: { card, request in
        state.verified && card == summary && request.scope == scope
    })
    let reader = try ScopedReader(provider: scope.providerId, binding: scope.bindingId, generation: 1,
                                  dimensions: scope.dimensions.map(\.id), kinds: [summary.kind], authority: source)
    let reply = try await reader.read("expand", payload: data)
    #expect(reply.count == 325)
    #expect(try JSONDecoder().decode(Reply.self, from: reply) == trial.expected.result)
    state.verified = false
    await #expect(throws: ReadFailure.denied) { try await reader.read("expand", payload: data) }
    state.verified = true
    state.outcome = Data(#"{"outcome":"omitted","cards":[]}"#.utf8)
    #expect(try await reader.read("expand", payload: data) == Data(#"{"cards":[],"outcome":"omitted"}"#.utf8))
    state.current += 1
    await #expect(throws: ReadFailure.denied) { try await reader.read("expand", payload: data) }
    #expect(state.calls == 4)
}

@Test @MainActor func canonicalEncodingAndIsolatedRecords() async throws {
    let kit = try behavior()
    let trial = try #require(kit.cases.first { $0.id == "lookup-exact" })
    let payload = try trial.request.params.data()
    let host = LocalLedger(kit.fixture.grant, records: kit.fixture.records)
    let reader = try host.reader()
    let extra = Data((#"{"extra":1,"# + String(decoding: payload.dropFirst(), as: UTF8.self)).utf8)
    await #expect(throws: ReadFailure.denied) { try await reader.read("lookup", payload: extra) }
    #expect(host.dispatches.isEmpty)
    let denied = LocalLedger(kit.fixture.grant, records: kit.fixture.records,
                             privateBody: kit.fixture.records[0].card.summary)
    let isolatedReader = try denied.reader()
    await #expect(throws: ReadFailure.denied) { try await isolatedReader.read("lookup", payload: payload) }
}

@Test @MainActor func escapedCardBudgetsAndQueryLength() async throws {
    let suite = try behavior()
    let scope = suite.fixture.grant
    let sample = suite.fixture.records[0].card
    let patched = String(decoding: try JSONEncoder().encode(sample), as: UTF8.self)
        .replacingOccurrences(of: "Vérifier", with: #"Vérifier\n\"quoted\""#)
    let card = try JSONDecoder().decode(KnowledgeSummary.self, from: Data(patched.utf8))
    let query = String(repeating: "é", count: 2048)
    let host = LocalLedger(scope, records: [Record(card: card, queries: [query])])
    let reader = try host.reader()
    func lookup(_ budget: Int, _ text: String) async throws -> Data {
        let request = Input(scope: scope, mode: "read", maxTokens: budget, tokenizer: "utf8-byte", query: text, ref: nil)
        return try await reader.read("lookup", payload: request.data())
    }
    let search = try await lookup(600, query)
    let actual = try JSONDecoder().decode(Reply.self, from: search)
    #expect(actual.cards == [card])
    #expect(try await lookup(search.count, query) == search)
    for limit in [150, search.count - 1] {
        let reply = try await lookup(limit, query)
        #expect(reply.count <= limit)
        #expect(try JSONDecoder().decode(Reply.self, from: reply) == Reply(outcome: "omitted", cards: []))
    }
    await #expect(throws: ReadFailure.invalid) { try await lookup(600, query + "é") }
}
