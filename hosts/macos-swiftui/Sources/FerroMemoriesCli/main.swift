import Darwin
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
let store = BrainStore(persistenceURL: storeURL, seedDemoData: false)
let dispatcher = CommandDispatcher(
    store: store, auditURL: auditURL, meaning: ["search", "why", "fix", "mcp"].contains(cmd) ? MeaningSearch.onThisMac() : nil
)

if cmd == "mcp" {
    let server = McpServer(dispatcher: dispatcher)
    server.runLoop()
    exit(0)
}

if cmd == "tui" && TuiRunner.isInteractiveTTY && parsed.flags["json"] != "true" {
    let runner = TuiRunner(store: store, dispatcher: dispatcher)
    runner.run()
    exit(0)
}

if cmd == "install-harness" || cmd == "uninstall-harness" {
    guard let targetId = parsed.positional.first ?? parsed.flags["target"], !targetId.isEmpty else {
        print("{\"ok\":false,\"schema_version\":1,\"error\":{\"code\":\"E_MISSING_TARGET\",\"message\":\"Usage: ferro-memories \(cmd) <harness-id> [--command <path>] [--skill <path>]\"}}")
        exit(1)
    }
    do {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        if cmd == "install-harness" {
            let opts = HarnessInstallOptions(
                includeMcp: parsed.flags["no_mcp"] != "true",
                includeSkill: parsed.flags["no_skill"] != "true",
                includePrimingHook: parsed.flags["no_hook"] != "true",
                serverCommand: parsed.flags["command"] ?? "",
                skillSourceURL: parsed.flags["skill"].map { URL(fileURLWithPath: $0) }
            )
            let res = try HarnessInstaller.install(harnessId: targetId, options: opts)
            let data = try enc.encode(res)
            print(String(data: data, encoding: .utf8) ?? "{\"ok\":true}")
        } else {
            let res = try HarnessInstaller.uninstall(harnessId: targetId)
            let data = try enc.encode(res)
            print(String(data: data, encoding: .utf8) ?? "{\"ok\":true}")
        }
        exit(0)
    } catch {
        let msg = error.localizedDescription.replacingOccurrences(of: "\"", with: "\\\"")
        print("{\"ok\":false,\"schema_version\":1,\"error\":{\"code\":\"E_HARNESS_INSTALL\",\"message\":\"\(msg)\"}}")
        exit(1)
    }
}

if cmd == "watch"
    && parsed.flags["install_launch_agent"] != "true"
    && parsed.flags["uninstall_launch_agent"] != "true"
    && parsed.flags["once"] != "true"
    && parsed.flags["json"] != "true"
    && parsed.flags["status"] != "true" {
    let watcher = HarnessDirectoryWatcher(store: store)
    let scheduler = RemSleepScheduler()
    let initial = watcher.syncNow()
    watcher.startWatching()
    print("ferro-memories watch started (initial lines ingested: \(initial)). Press Ctrl-C to stop.")
    fflush(stdout)

    let prefs = PreferencesStore()
    let sleepTask = Task {
        await scheduler.start(
            store: store,
            modeProvider: { SleepScheduleMode(rawValue: prefs.latest.sleepSchedule) ?? .idleOnAC },
            llmIdProvider: { prefs.latest.selectedSleepLlmId },
            autoPruneProvider: { prefs.latest.autoPruneEnabled },
            stageAirlockProvider: { prefs.latest.stageAirlockEnabled }
        )
    }

    let stopSem = DispatchSemaphore(value: 0)
    signal(SIGINT, SIG_IGN)
    signal(SIGTERM, SIG_IGN)
    let sigInt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
    let sigTerm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
    sigInt.setEventHandler { stopSem.signal() }
    sigTerm.setEventHandler { stopSem.signal() }
    sigInt.resume()
    sigTerm.resume()

    stopSem.wait()
    sigInt.cancel()
    sigTerm.cancel()
    watcher.stopWatching()
    sleepTask.cancel()
    let stopDone = DispatchSemaphore(value: 0)
    Task.detached {
        await scheduler.stop()
        stopDone.signal()
    }
    _ = stopDone.wait(timeout: .now() + 2)
    print("\nferro-memories watch stopped.")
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
if cmd == "synapse" || cmd == "tune" || cmd == "hygiene", mappedFlags["action"] == nil, let firstPos = parsed.positional.first {
    mappedFlags["action"] = firstPos
    if parsed.positional.count >= 2 && mappedFlags["id"] == nil {
        mappedFlags["id"] = parsed.positional[1]
    }
}
if cmd == "feedback" {
    if mappedFlags["id"] == nil, let firstPos = parsed.positional.first {
        mappedFlags["id"] = firstPos
    }
    if mappedFlags["rating"] == nil, parsed.positional.count >= 2 {
        mappedFlags["rating"] = parsed.positional[1]
    }
}

let env = dispatcher.dispatch(command: cmd, args: mappedFlags, harness: "CLI")
if cmd == "briefing", parsed.flags["hook"] == "true" {
    // Silence is fine: an agent without memories starts as usual.
    if let cue = try? JSONDecoder().decode(PrimingCue.self, from: Data(env.json.utf8)), let line = SessionStartOutput(cue).json {
        print(line)
    }
    exit(0)
}
print(env.json)
exit(env.ok ? 0 : 1)
