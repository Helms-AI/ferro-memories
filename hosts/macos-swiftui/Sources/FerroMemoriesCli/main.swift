import FerroMemoriesKit
import Foundation

func parseFlags(_ argv: [String]) -> (positional: [String], flags: [String: String]) {
    var pos: [String] = []
    var flags: [String: String] = [:]
    var i = 0
    while i < argv.count {
        let tok = argv[i]
        if tok.hasPrefix("--") {
            let key = String(tok.dropFirst(2)).replacingOccurrences(of: "-", with: "_")
            if i + 1 < argv.count && !argv[i + 1].hasPrefix("--") {
                flags[key] = argv[i + 1]
                i += 2
            } else {
                flags[key] = "true"
                i += 1
            }
        } else {
            pos.append(tok)
            i += 1
        }
    }
    return (pos, flags)
}

let rawArgs = Array(CommandLine.arguments.dropFirst())
if rawArgs.isEmpty || rawArgs.contains("--version") || rawArgs.first == "version" {
    if rawArgs.contains("--version") || rawArgs.first == "version" {
        print("ferro-memories \(FerroMemoriesConstants.version)")
        exit(0)
    }
    print(AiNativeHelp.helpLlmsString())
    exit(0)
}

let cmd = rawArgs[0]
let rest = Array(rawArgs.dropFirst())
let parsed = parseFlags(rest)

if cmd == "help" || cmd == "--help" || cmd == "-h" {
    if parsed.flags["json"] == "true" {
        print(AiNativeHelp.helpJsonString())
    } else {
        print(AiNativeHelp.helpLlmsString())
    }
    exit(0)
}

let storeURL = parsed.flags["store"].map { URL(fileURLWithPath: $0) } ?? BrainStore.defaultPersistenceURL()
let auditURL = storeURL.deletingLastPathComponent().appendingPathComponent("audit.jsonl")
let store = BrainStore(persistenceURL: storeURL, seedDemoData: true)
let dispatcher = CommandDispatcher(store: store, auditURL: auditURL)

if cmd == "mcp" {
    let server = McpServer(dispatcher: dispatcher)
    server.runLoop()
    exit(0)
}

var mappedFlags = parsed.flags
if cmd == "route-explain", mappedFlags["path"] == nil, let firstPos = parsed.positional.first {
    mappedFlags["path"] = firstPos
}
if (cmd == "search" || cmd == "why" || cmd == "fix"), mappedFlags["query"] == nil, !parsed.positional.isEmpty {
    mappedFlags["query"] = parsed.positional.joined(separator: " ")
}
if (cmd == "get" || cmd == "pin" || cmd == "forget" || cmd == "graduate"), mappedFlags["id"] == nil, let firstPos = parsed.positional.first {
    mappedFlags["id"] = firstPos
}
if cmd == "synapse", mappedFlags["action"] == nil, let firstPos = parsed.positional.first {
    mappedFlags["action"] = firstPos
    if parsed.positional.count >= 2 && mappedFlags["id"] == nil {
        mappedFlags["id"] = parsed.positional[1]
    }
}

let env = dispatcher.dispatch(command: cmd, args: mappedFlags, harness: "CLI")
print(env.json)
exit(env.ok ? 0 : 1)
