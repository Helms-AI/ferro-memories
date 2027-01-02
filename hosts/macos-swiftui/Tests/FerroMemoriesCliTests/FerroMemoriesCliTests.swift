@testable import FerroMemoriesCli
import FerroMemoriesKit
import Foundation
import XCTest

final class FerroMemoriesCliTests: XCTestCase {

    func testHelpJsonAndHelpLlmsBudgets() throws {
        let jsonStr = AiNativeHelp.helpJsonString()
        let data = try XCTUnwrap(jsonStr.data(using: .utf8))
        let obj = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(obj["schema_version"] as? Int, 1)
        XCTAssertEqual(obj["version"] as? String, FerroMemoriesConstants.version)
        XCTAssertEqual(obj["command_count"] as? Int, 23)

        let llms = AiNativeHelp.helpLlmsString()
        XCTAssertLessThan(llms.utf8.count, 2048)
        XCTAssertTrue(llms.contains("E_RING_VIOLATION"))
        XCTAssertTrue(llms.contains("--budget-tokens"))
        XCTAssertTrue(llms.contains("synapse"))
        XCTAssertTrue(llms.contains("tune"))
        XCTAssertTrue(llms.contains("hygiene"))
        XCTAssertTrue(llms.contains("feedback"))
    }

    /// Without this, `sleep --help` runs a sleep.
    func testAskingAnyCommandForHelpNeverRunsIt() {
        for arguments in [["sleep", "--help"], ["forget", "--id", "a", "--help"], ["remember", "-h"], ["help"], ["--help"], ["-h"]] {
            XCTAssertTrue(AiNativeHelp.isAskedFor(by: arguments), arguments.joined(separator: " "))
        }
        for arguments in [["sleep"], ["search", "--query", "help"], ["remember", "--title", "-h"], []] {
            XCTAssertFalse(AiNativeHelp.isAskedFor(by: arguments), arguments.joined(separator: " "))
        }
    }

    func testTuneHygieneAndFeedbackCliAndMcpParity() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("fm-cli-adapt-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = BrainStore(persistenceURL: tmpDir.appendingPathComponent("brain.db"), seedDemoData: false)
        let dispatcher = CommandDispatcher(store: store, auditURL: tmpDir.appendingPathComponent("audit.jsonl"))
        let mcp = McpServer(dispatcher: dispatcher)

        // Seed 2 atoms + 1 noise atom
        XCTAssertTrue(dispatcher.dispatch(command: "remember", args: [
            "id": "a_good",
            "title": "Use POSIX realpath for macOS FSEvents roots",
            "summary": "Prevents /var vs /private/var mismatch on macOS watcher streams.",
            "kind": "Gotcha",
            "path": "HarnessWatcherService.swift",
            "error_sig": "G004",
        ]).ok)
        XCTAssertTrue(dispatcher.dispatch(command: "remember", args: [
            "id": "a_noise",
            "title": "Showing lines 1-300 of 700",
            "summary": "Showing lines 1-300 of 700 raw stdout dump",
            "kind": "FixPlaybook",
        ]).ok)

        // Search -> get -> helpful/noise feedback
        XCTAssertTrue(dispatcher.dispatch(command: "search", args: ["query": "FSEvents realpath"]).ok)
        XCTAssertTrue(dispatcher.dispatch(command: "get", args: ["id": "a_good"]).ok)
        XCTAssertTrue(dispatcher.dispatch(command: "feedback", args: ["id": "a_good", "rating": "helpful"]).ok)
        XCTAssertTrue(dispatcher.dispatch(command: "feedback", args: ["id": "a_noise", "rating": "noise", "quarantine": "true"]).ok)

        // Hygiene list -> restore -> audit -> quarantine -> prune
        let qList = dispatcher.dispatch(command: "hygiene", args: ["action": "list"])
        XCTAssertTrue(qList.ok)
        XCTAssertTrue(qList.json.contains("a_noise"))
        XCTAssertTrue(dispatcher.dispatch(command: "hygiene", args: ["action": "restore", "id": "a_noise"]).ok)
        let audit = dispatcher.dispatch(command: "hygiene", args: ["action": "audit"])
        XCTAssertTrue(audit.ok)
        XCTAssertTrue(audit.json.contains("noise_candidates"))
        XCTAssertTrue(dispatcher.dispatch(command: "hygiene", args: ["action": "quarantine"]).ok)
        XCTAssertTrue(dispatcher.dispatch(command: "hygiene", args: ["action": "prune"]).ok)

        // Tune status -> benchmark -> evaluate -> apply -> freeze -> unfreeze -> history -> maintenance
        XCTAssertTrue(dispatcher.dispatch(command: "tune", args: ["action": "status"]).ok)
        XCTAssertTrue(dispatcher.dispatch(command: "tune", args: ["action": "benchmark"]).ok)
        XCTAssertTrue(dispatcher.dispatch(command: "tune", args: ["action": "evaluate"]).ok)
        XCTAssertTrue(dispatcher.dispatch(command: "tune", args: ["action": "apply"]).ok)
        XCTAssertTrue(dispatcher.dispatch(command: "tune", args: ["action": "freeze"]).ok)
        let frozenEval = dispatcher.dispatch(command: "tune", args: ["action": "apply"])
        XCTAssertTrue(frozenEval.json.contains("\"frozen\":true"))
        XCTAssertTrue(dispatcher.dispatch(command: "tune", args: ["action": "unfreeze"]).ok)
        XCTAssertTrue(dispatcher.dispatch(command: "tune", args: ["action": "history"]).ok)
        XCTAssertTrue(dispatcher.dispatch(command: "tune", args: ["action": "maintenance"]).ok)

        // MCP JSON-RPC parity for tools/list (23 tools) + memories_tune + memories_hygiene + memories_feedback
        let listResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}"#))
        let listObj = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(listResp.utf8)) as? [String: Any])
        let tools = try XCTUnwrap((listObj["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        XCTAssertEqual(tools.count, 23)

        let tuneResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"memories_tune","arguments":{"action":"status"}}}"#))
        XCTAssertTrue(tuneResp.contains("\"isError\":false"))
        let hygResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"memories_hygiene","arguments":{"action":"audit"}}}"#))
        XCTAssertTrue(hygResp.contains("\"isError\":false"))
        let fbResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"memories_feedback","arguments":{"id":"a_good","rating":"helpful"}}}"#))
        XCTAssertTrue(fbResp.contains("\"isError\":false"))
    }

    func testZeroSeededEmptyStoreStatusAndSync() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("fm-cli-empty-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let dbURL = tmpDir.appendingPathComponent("brain.db")
        let auditURL = tmpDir.appendingPathComponent("audit.jsonl")
        let store = BrainStore(persistenceURL: dbURL, seedDemoData: false)
        let dispatcher = CommandDispatcher(store: store, auditURL: auditURL)

        let statusEnv = dispatcher.dispatch(command: "status", args: [:])
        XCTAssertTrue(statusEnv.ok)
        let statusObj = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(statusEnv.json.utf8)) as? [String: Any])
        XCTAssertEqual(statusObj["atoms_count"] as? Int, 0)
        XCTAssertEqual(statusObj["episodes_count"] as? Int, 0)
        XCTAssertEqual(statusObj["airlock_pending_count"] as? Int, 0)

        // Sync against empty custom root reports 0 sessions discovered cleanly
        let emptyRoot = tmpDir.appendingPathComponent("sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: emptyRoot, withIntermediateDirectories: true)
        let syncEnv = dispatcher.dispatch(command: "sync", args: ["root": emptyRoot.path, "harness": "claude"])
        XCTAssertTrue(syncEnv.ok)
        let syncObj = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(syncEnv.json.utf8)) as? [String: Any])
        XCTAssertEqual(syncObj["mode"] as? String, "multi_harness")
        XCTAssertEqual(syncObj["sessions_discovered"] as? Int, 0)
        XCTAssertEqual(syncObj["lines_ingested"] as? Int, 0)

        // AuditLogStore recorded both commands
        let auditEvents = AuditLogStore(fileURL: auditURL).allEvents()
        XCTAssertEqual(auditEvents.count, 2)
    }

    func testTuiNonTtyFallbackAndSynapseRoundtrip() throws {
        let store = BrainStore(seedDemoData: false)
        let dispatcher = CommandDispatcher(store: store)

        // TUI non-TTY fallback envelope
        let tuiEnv = dispatcher.dispatch(command: "tui", args: [:])
        XCTAssertTrue(tuiEnv.ok)
        XCTAssertTrue(tuiEnv.json.contains("Atoms: 0"))
        XCTAssertTrue(tuiEnv.json.contains("\"interactive\":false"))

        // Synapse status & transports
        let transEnv = dispatcher.dispatch(command: "synapse", args: ["action": "transports"])
        XCTAssertTrue(transEnv.ok)
        XCTAssertTrue(transEnv.json.contains("git-ref"))
        XCTAssertTrue(transEnv.json.contains("nats-agent-bus"))
        XCTAssertTrue(transEnv.json.contains("direct-p2p"))
        XCTAssertTrue(transEnv.json.contains("byo-e2ee-cloud"))
        XCTAssertTrue(transEnv.json.contains("federated-ask"))

        // Pairing token roundtrip using ephemeral identity via SynapsePairing
        let peerId = NodeIdentity.ephemeral()
        let token = try SynapsePairing.createPairingToken(identity: peerId, displayName: "test-peer", channel: "test/repo")
        let pairEnv = dispatcher.dispatch(command: "synapse", args: ["action": "pair", "token": token])
        XCTAssertTrue(pairEnv.ok)
        XCTAssertTrue(pairEnv.json.contains("test-peer"))

        let peersEnv = dispatcher.dispatch(command: "synapse", args: ["action": "peers"])
        XCTAssertTrue(peersEnv.ok)
        XCTAssertTrue(peersEnv.json.contains("test-peer"))

        // Real GitRefSynapseTransport push + pull against temp repo
        let repoDir = FileManager.default.temporaryDirectory.appendingPathComponent("fm-cli-git-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: repoDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: repoDir) }
        _ = GitFreshnessEngine.runGit(["init"], in: repoDir)

        let rem = dispatcher.dispatch(command: "remember", args: [
            "id": "atom_syn_1",
            "title": "Use BLAKE3 for envelopes",
            "summary": "Deterministic cross-platform Merkle hash",
            "kind": "Decision",
            "ring": "2",
            "vault": "helms-ai",
        ])
        XCTAssertTrue(rem.ok)
        let stage = dispatcher.dispatch(command: "synapse", args: ["action": "stage", "id": "atom_syn_1"])
        XCTAssertTrue(stage.ok)
        let stageObj = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(stage.json.utf8)) as? [String: Any])
        let hash = try XCTUnwrap(stageObj["atom_hash"] as? String)
        let approve = dispatcher.dispatch(command: "synapse", args: ["action": "approve", "id": hash])
        XCTAssertTrue(approve.ok)

        let push = dispatcher.dispatch(command: "synapse", args: ["action": "push", "transport": "git-ref", "repo": repoDir.path])
        XCTAssertTrue(push.ok, "Push failed: \(push.json)")
        XCTAssertTrue(push.json.contains("\"published\":1"))

        let pull = dispatcher.dispatch(command: "synapse", args: ["action": "pull", "transport": "git-ref", "repo": repoDir.path])
        XCTAssertTrue(pull.ok, "Pull failed: \(pull.json)")
        XCTAssertTrue(pull.json.contains("Use BLAKE3 for envelopes"))
    }

    func testGraduateWriteToDiskAndRouteExplain() throws {
        let tmpRepo = FileManager.default.temporaryDirectory.appendingPathComponent("fm-cli-grad-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpRepo, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpRepo) }

        let store = BrainStore(seedDemoData: false)
        let dispatcher = CommandDispatcher(store: store)

        let rem = dispatcher.dispatch(command: "remember", args: [
            "id": "atom_grad_1",
            "title": "Prefer pure Ferro constants",
            "summary": "Export cross-namespace strings as pub fn",
            "kind": "Gotcha",
            "ring": "2",
            "vault": "helms-ai",
            "path": "src/core/version.ferro",
        ])
        XCTAssertTrue(rem.ok)

        let grad = dispatcher.dispatch(command: "graduate", args: [
            "id": "atom_grad_1",
            "write": "true",
            "repo": tmpRepo.path,
            "slug": "prefer-pure-ferro",
            "no_sync": "true",
        ])
        XCTAssertTrue(grad.ok, "Graduate failed: \(grad.json)")
        let expectedPath = tmpRepo.appendingPathComponent(".rules/graduated-prefer-pure-ferro.md")
        XCTAssertTrue(FileManager.default.fileExists(atPath: expectedPath.path))

        let routeEnv = dispatcher.dispatch(command: "route-explain", args: ["path": "/repo/.env.production"])
        XCTAssertTrue(routeEnv.ok)
        XCTAssertTrue(routeEnv.json.contains("E_SECRET_PATH_EXCLUDED"))

        // Auto-infer git_org from remote URL when omitted
        _ = GitFreshnessEngine.runGit(["init"], in: tmpRepo)
        _ = GitFreshnessEngine.runGit(["remote", "add", "origin", "https://github.com/Helms-AI/ferro-memories.git"], in: tmpRepo)
        let repoRoute = dispatcher.dispatch(command: "route-explain", args: ["path": "src/core/router.ferro", "repo": tmpRepo.path])
        XCTAssertTrue(repoRoute.ok)
        XCTAssertTrue(repoRoute.json.contains("\"vault_id\":\"helms-ai\""), "Unexpected route: \(repoRoute.json)")
        XCTAssertTrue(repoRoute.json.contains("\"ring\":2"), "Unexpected route: \(repoRoute.json)")
    }

    func testMcpJsonRpcInitializeToolsListAnd1To1Calls() throws {
        let store = BrainStore(seedDemoData: false)
        let dispatcher = CommandDispatcher(store: store)
        let mcp = McpServer(dispatcher: dispatcher)

        // 1. initialize
        let initResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}"#))
        XCTAssertTrue(initResp.contains("\"name\":\"ferro-memories\""))
        XCTAssertTrue(initResp.contains("\"version\":\"\(FerroMemoriesConstants.version)\""))

        // 2. tools/list == 23 verbs
        let listResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}"#))
        let listObj = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(listResp.utf8)) as? [String: Any])
        let result = try XCTUnwrap(listObj["result"] as? [String: Any])
        let tools = try XCTUnwrap(result["tools"] as? [[String: Any]])
        XCTAssertEqual(tools.count, 23)

        // 3. tools/call memories_status on clean empty store
        let statusResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"memories_status","arguments":{}}}"#))
        XCTAssertTrue(statusResp.contains("\\\"atoms_count\\\":0"))

        // 4. tools/call memories_route_explain blocks .env
        let envResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"memories_route_explain","arguments":{"path":"/repo/.env.local"}}}"#))
        XCTAssertTrue(envResp.contains("E_SECRET_PATH_EXCLUDED"))

        // 5. tools/call memories_remember + memories_search respects budget_tokens
        _ = mcp.handleLine(#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"memories_remember","arguments":{"id":"atom_g004_live","title":"Recompute G004 SHA-256","summary":"Recompute plugger.lock digest on provider edit","kind":"FixPlaybook","ring":"2","vault":"helms-ai"}}}"#)
        let searchResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"memories_search","arguments":{"query":"G004","budget_tokens":"500"}}}"#))
        XCTAssertTrue(searchResp.contains("atom_g004_live"))
        XCTAssertTrue(searchResp.contains("\\\"truncated_cards\\\":0"))

        // 6. tools/call memories_synapse rejects Ring 0 with E_RING_VIOLATION
        _ = dispatcher.dispatch(command: "remember", args: ["id": "r0_mcp", "title": "raw turn", "summary": "local", "ring": "0", "vault": "personal"])
        let synResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"memories_synapse","arguments":{"action":"stage","id":"r0_mcp"}}}"#))
        XCTAssertTrue(synResp.contains("\"isError\":true"))
        XCTAssertTrue(synResp.contains("E_RING_VIOLATION"))

        // 7. tools/call memories_graduate renders Rulebook frontmatter
        let gradResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"memories_graduate","arguments":{"id":"atom_g004_live"}}}"#))
        XCTAssertTrue(gradResp.contains("rulebook_markdown"))
        XCTAssertTrue(gradResp.contains("graduated-atom_g004_live.md"))
    }

    func testMcpProtocolNegotiationTypedSchemasClientAttributionAndLists() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("fm-mcp-proto-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let auditURL = tmpDir.appendingPathComponent("audit.jsonl")
        let store = BrainStore(persistenceURL: tmpDir.appendingPathComponent("brain.db"), seedDemoData: false)
        let dispatcher = CommandDispatcher(store: store, auditURL: auditURL)
        let mcp = McpServer(dispatcher: dispatcher)

        // Echo supported newer protocolVersion and capture clientInfo.name
        let initResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","clientInfo":{"name":"claude-code","version":"2.1.358"}}}"#))
        let initObj = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(initResp.utf8)) as? [String: Any])
        let initRes = try XCTUnwrap(initObj["result"] as? [String: Any])
        XCTAssertEqual(initRes["protocolVersion"] as? String, "2025-06-18")

        // Support resources/list and prompts/list cleanly
        let resResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":2,"method":"resources/list","params":{}}"#))
        XCTAssertTrue(resResp.contains("\"resources\":[]"))
        let promptResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":3,"method":"prompts/list","params":{}}"#))
        XCTAssertTrue(promptResp.contains("\"prompts\":[]"))

        // Typed JSON Schema properties + required arrays in tools/list
        let listResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":4,"method":"tools/list","params":{}}"#))
        let listObj = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(listResp.utf8)) as? [String: Any])
        let tools = try XCTUnwrap((listObj["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        let searchTool = try XCTUnwrap(tools.first(where: { ($0["name"] as? String) == "memories_search" }))
        let searchSchema = try XCTUnwrap(searchTool["inputSchema"] as? [String: Any])
        let searchProps = try XCTUnwrap(searchSchema["properties"] as? [String: [String: Any]])
        XCTAssertEqual(searchProps["budget_tokens"]?["type"] as? String, "integer")
        XCTAssertEqual(searchSchema["required"] as? [String], ["query"])
        let remTool = try XCTUnwrap(tools.first(where: { ($0["name"] as? String) == "memories_remember" }))
        let remSchema = try XCTUnwrap(remTool["inputSchema"] as? [String: Any])
        let remProps = try XCTUnwrap(remSchema["properties"] as? [String: [String: Any]])
        XCTAssertEqual(remProps["ring"]?["type"] as? String, "integer")
        XCTAssertEqual(remSchema["required"] as? [String], ["title"])
        let pinTool = try XCTUnwrap(tools.first(where: { ($0["name"] as? String) == "memories_pin" }))
        let pinProps = try XCTUnwrap((pinTool["inputSchema"] as? [String: Any])?["properties"] as? [String: [String: Any]])
        XCTAssertEqual(pinProps["pinned"]?["type"] as? String, "boolean")

        // Audit attribution records clientInfo.name instead of generic "MCP"
        _ = mcp.handleLine(#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"memories_status","arguments":{}}}"#)
        let events = AuditLogStore(fileURL: auditURL).allEvents()
        XCTAssertEqual(events.last?.harness, "claude-code")
    }

    private struct FirstNote: MemoryPicking {
        func pick(for question: String, from notes: [String]) async throws -> [Int] { [0] }
    }

    private struct SameVector: WordVectorizing {
        func vector(for word: String) -> [Float]? { [1, 0] }
    }

    func testSearchWhyAndFixFindMemoriesByMeaningUnlessAskedForWordsOnly() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("fm_cli_meaning_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = BrainStore(persistenceURL: folder.appendingPathComponent("brain.db"), seedDemoData: false)
        try store.remember(MemoryAtom(id: "price", kind: .decision, title: "Prices are whole cents", summary: "Integers only.", repoSlug: "acme/shop"))
        try store.remember(MemoryAtom(id: "bank", kind: .gotcha, title: "The bank is slow", summary: "Raise the timeout.", repoSlug: "acme/shop"))
        let dispatcher = CommandDispatcher(store: store, meaning: MeaningSearch(vectors: SameVector(), picker: FirstNote()))
        for (command, id) in [("why", "price"), ("fix", "bank"), ("search", "")] {
            let question = ["query": "how do we represent money"]
            XCTAssertTrue(dispatcher.dispatch(command: command, args: question).json.contains(id.isEmpty ? "\"id\"" : id), command)
            let words = dispatcher.dispatch(command: command, args: question.merging(["words_only": "true"]) { $1 }).json
            XCTAssertFalse(words.contains("whole cents") || words.contains("The bank is slow"), command)
        }
    }
}
