import FerroMemoriesKit
import Foundation

/// Thin stdio JSON-RPC 2.0 MCP server strictly delegating `tools/call` -> `CommandDispatcher`.
public final class McpServer: @unchecked Sendable {
    private static let supportedProtocolVersions = [
        "2024-11-05",
        "2025-03-26",
        "2025-06-18",
        "2025-11-25",
    ]
    private static let integerArgs: Set<String> = ["budget_tokens", "ring", "elapsed_days", "revision"]
    private static let booleanArgs: Set<String> = ["pinned", "write", "install_launch_agent", "uninstall_launch_agent", "status", "dry_run", "quarantine"]
    private static let requiredArgsByTool: [String: [String]] = [
        "memories_search": ["query"],
        "memories_get": ["id"],
        "memories_why": ["query"],
        "memories_fix": ["query"],
        "memories_remember": ["title"],
        "memories_supersede": ["old_id", "title"],
        "memories_pin": ["id"],
        "memories_forget": ["id"],
        "memories_graduate": ["id"],
        "memories_route_explain": ["path"],
        "memories_feedback": ["id", "rating"],
    ]

    private let dispatcher: CommandDispatcher
    private var clientHarnessName: String = "MCP"

    public init(dispatcher: CommandDispatcher) {
        self.dispatcher = dispatcher
    }

    public func runLoop() {
        setvbuf(stdout, nil, _IOLBF, 0)
        while let line = readLine(strippingNewline: true) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if let response = handleLine(trimmed) {
                print(response)
                fflush(stdout)
            }
        }
    }

    public func handleLine(_ line: String) -> String? {
        guard let data = line.data(using: .utf8),
              let req = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let method = req["method"] as? String else {
            return makeError(id: NSNull(), code: -32700, message: "Parse error")
        }
        guard let reqId = req["id"] else {
            return nil
        }

        switch method {
        case "initialize":
            let params = (req["params"] as? [String: Any]) ?? [:]
            let requested = params["protocolVersion"] as? String ?? "2024-11-05"
            let negotiated = Self.supportedProtocolVersions.contains(requested) ? requested : "2024-11-05"
            if let clientInfo = params["clientInfo"] as? [String: Any],
               let name = clientInfo["name"] as? String,
               !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                clientHarnessName = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48))
            }
            let result: [String: Any] = [
                "protocolVersion": negotiated,
                "serverInfo": [
                    "name": "ferro-memories",
                    "version": FerroMemoriesConstants.version,
                ],
                "capabilities": [
                    "tools": [String: Any](),
                    "resources": [String: Any](),
                    "prompts": [String: Any](),
                ],
            ]
            return makeResult(id: reqId, result: result)

        case "ping":
            return makeResult(id: reqId, result: [String: Any]())

        case "resources/list":
            return makeResult(id: reqId, result: ["resources": [[String: Any]]()])

        case "prompts/list":
            return makeResult(id: reqId, result: ["prompts": [[String: Any]]()])

        case "tools/list":
            let tools: [[String: Any]] = AiNativeHelp.commandSpecs.map { spec in
                var props: [String: Any] = [:]
                for (k, v) in spec.argsSchema {
                    let typeName: String
                    if Self.integerArgs.contains(k) {
                        typeName = "integer"
                    } else if Self.booleanArgs.contains(k) {
                        typeName = "boolean"
                    } else {
                        typeName = "string"
                    }
                    props[k] = ["type": typeName, "description": v]
                }
                var inputSchema: [String: Any] = [
                    "type": "object",
                    "properties": props,
                ]
                if let reqKeys = Self.requiredArgsByTool[spec.mcpTool] {
                    inputSchema["required"] = reqKeys
                }
                return [
                    "name": spec.mcpTool,
                    "description": "\(spec.summary) [side_effects=\(spec.sideEffects)]",
                    "inputSchema": inputSchema,
                ]
            }
            return makeResult(id: reqId, result: ["tools": tools])

        case "tools/call":
            guard let params = req["params"] as? [String: Any],
                  let toolName = params["name"] as? String else {
                return makeError(id: reqId, code: -32602, message: "Invalid params: missing tool name")
            }
            let rawArgs = (params["arguments"] as? [String: Any]) ?? [:]
            var strArgs: [String: String] = [:]
            for (k, v) in rawArgs {
                if let num = v as? NSNumber, CFGetTypeID(num) == CFBooleanGetTypeID() {
                    strArgs[k] = num.boolValue ? "true" : "false"
                } else {
                    strArgs[k] = String(describing: v)
                }
            }
            let envelope = dispatcher.dispatch(command: toolName, args: strArgs, harness: clientHarnessName)
            let result: [String: Any] = [
                "isError": !envelope.ok,
                "content": [
                    ["type": "text", "text": envelope.json],
                ],
            ]
            return makeResult(id: reqId, result: result)

        default:
            return makeError(id: reqId, code: -32601, message: "Method not found: \(method)")
        }
    }

    private func makeResult(id: Any, result: [String: Any]) -> String {
        let obj: [String: Any] = ["jsonrpc": "2.0", "id": id, "result": result]
        let data = (try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])) ?? Data("{}".utf8)
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    private func makeError(id: Any, code: Int, message: String) -> String {
        let obj: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "error": ["code": code, "message": message],
        ]
        let data = (try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])) ?? Data("{}".utf8)
        return String(data: data, encoding: .utf8) ?? "{}"
    }
}
