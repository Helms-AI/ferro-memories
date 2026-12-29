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
        XCTAssertEqual(obj["version"] as? String, "0.1.0")
        XCTAssertEqual(obj["command_count"] as? Int, 20)

        let llms = AiNativeHelp.helpLlmsString()
        XCTAssertLessThan(llms.utf8.count, 2048)
        XCTAssertTrue(llms.contains("E_RING_VIOLATION"))
        XCTAssertTrue(llms.contains("--budget-tokens"))
    }

    func testMcpJsonRpcInitializeToolsListAnd1To1Calls() throws {
        let store = BrainStore(seedDemoData: true)
        let dispatcher = CommandDispatcher(store: store)
        let mcp = McpServer(dispatcher: dispatcher)

        // 1. initialize
        let initResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}"#))
        XCTAssertTrue(initResp.contains("\"name\":\"ferro-memories\""))
        XCTAssertTrue(initResp.contains("\"version\":\"0.1.0\""))

        // 2. tools/list == 20 verbs
        let listResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}"#))
        let listObj = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(listResp.utf8)) as? [String: Any])
        let result = try XCTUnwrap(listObj["result"] as? [String: Any])
        let tools = try XCTUnwrap(result["tools"] as? [[String: Any]])
        XCTAssertEqual(tools.count, 20)

        // 3. tools/call memories_route_explain blocks .env
        let envResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"memories_route_explain","arguments":{"path":"/repo/.env.local"}}}"#))
        XCTAssertTrue(envResp.contains("E_SECRET_PATH_EXCLUDED"))

        // 4. tools/call memories_search respects budget_tokens
        let searchResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"memories_search","arguments":{"query":"G004","budget_tokens":"500"}}}"#))
        XCTAssertTrue(searchResp.contains("atom_g004_sha256"))
        XCTAssertTrue(searchResp.contains("\\\"truncated_cards\\\":0"))

        // 5. tools/call memories_synapse rejects Ring 0 with E_RING_VIOLATION
        _ = dispatcher.dispatch(command: "remember", args: ["id": "r0_mcp", "title": "raw turn", "summary": "local", "ring": "0", "vault": "personal"])
        let synResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"memories_synapse","arguments":{"action":"stage","id":"r0_mcp"}}}"#))
        XCTAssertTrue(synResp.contains("\"isError\":true"))
        XCTAssertTrue(synResp.contains("E_RING_VIOLATION"))

        // 6. tools/call memories_graduate renders Rulebook frontmatter
        let gradResp = try XCTUnwrap(mcp.handleLine(#"{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"memories_graduate","arguments":{"id":"atom_ferro_pubfn"}}}"#))
        XCTAssertTrue(gradResp.contains("rulebook_markdown"))
        XCTAssertTrue(gradResp.contains("graduated-atom_ferro_pubfn.md"))
    }
}
