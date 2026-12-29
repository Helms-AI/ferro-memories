import FerroMemoriesKit
import Foundation

public struct CliEnvelope: Sendable {
    public let ok: Bool
    public let json: String

    public init(ok: Bool, json: String) {
        self.ok = ok
        self.json = json
    }

    public static func success(_ payload: [String: Any]) -> CliEnvelope {
        var merged = payload
        merged["schema_version"] = 1
        merged["ok"] = true
        let data = (try? JSONSerialization.data(withJSONObject: merged, options: [.sortedKeys])) ?? Data("{\"ok\":true}".utf8)
        return CliEnvelope(ok: true, json: String(data: data, encoding: .utf8) ?? "{\"ok\":true}")
    }

    public static func encoded<T: Encodable>(_ value: T) -> CliEnvelope {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        if let data = try? enc.encode(value),
           var dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            dict["ok"] = true
            if dict["schema_version"] == nil { dict["schema_version"] = 1 }
            let out = (try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys])) ?? data
            return CliEnvelope(ok: true, json: String(data: out, encoding: .utf8) ?? "{}")
        }
        return CliEnvelope.success(["encoded": true])
    }

    public static func error(code: String, message: String, hint: String = "Run `ferro-memories help --llms`") -> CliEnvelope {
        let obj: [String: Any] = [
            "schema_version": 1,
            "ok": false,
            "error": [
                "code": code,
                "message": message,
                "hint": hint,
            ],
        ]
        let data = (try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])) ?? Data("{\"ok\":false}".utf8)
        return CliEnvelope(ok: false, json: String(data: data, encoding: .utf8) ?? "{\"ok\":false}")
    }
}

public final class CommandDispatcher: @unchecked Sendable {
    public let store: BrainStore
    private let auditURL: URL?

    public init(store: BrainStore, auditURL: URL? = nil) {
        self.store = store
        self.auditURL = auditURL
    }

    public func dispatch(command rawCommand: String, args: [String: String], harness: String = "CLI") -> CliEnvelope {
        let cmd = normalizeCommand(rawCommand)
        let result: CliEnvelope

        switch cmd {
        case "status":
            result = .encoded(store.statusSnapshot())

        case "sync":
            if let path = args["jsonl_path"], !path.isEmpty {
                let ingested = store.syncJsonlFile(
                    at: URL(fileURLWithPath: path),
                    harnessId: args["harness"] ?? harness.lowercased(),
                    repoSlug: args["repo"] ?? "helms-ai/ferro-memories"
                )
                result = .success(["command": "sync", "lines_ingested": ingested, "status": "ok"])
            } else {
                result = .success(["command": "sync", "harnesses_scanned": SmartAutoDetect.detectHarnesses().count, "lines_ingested": 0, "status": "up_to_date"])
            }

        case "watch":
            result = .success([
                "command": "watch",
                "mode": "byte_offset_jsonl",
                "ring": 0,
                "target_latency_ms": 50,
                "harnesses": SmartAutoDetect.detectHarnesses().map { $0.id },
            ])

        case "briefing":
            let ctx = WorkingContext(
                repoSlug: args["repo"] ?? "helms-ai/ferro-memories",
                branch: args["branch"] ?? "develop",
                activeFile: args["file"] ?? "src/core/router.ferro",
                activeErrorSig: args["error_sig"] ?? "G004"
            )
            let cap = Int(args["budget_tokens"] ?? "150") ?? 150
            result = .encoded(store.buildPrimingCue(context: ctx, budgetTokens: cap))

        case "search":
            let q = args["query"] ?? args["q"] ?? ""
            let lens = ContextLens(rawValue: args["lens"] ?? "") ?? store.activeLens
            let vault = args["vault"] ?? "helms-ai"
            let budget = Int(args["budget_tokens"] ?? "600") ?? 600
            let ctx = WorkingContext(
                repoSlug: args["repo"] ?? "helms-ai/ferro-memories",
                branch: args["branch"] ?? "develop",
                activeFile: args["file"] ?? "",
                activeErrorSig: args["error_sig"] ?? ""
            )
            result = .encoded(store.search(query: q, context: ctx, lens: lens, activeVault: vault, budgetTokens: budget))

        case "why":
            let q = args["query"] ?? args["q"] ?? ""
            let budget = Int(args["budget_tokens"] ?? "600") ?? 600
            result = .encoded(store.search(query: q, budgetTokens: budget, kindFilter: [.decision, .architecture]))

        case "fix":
            let q = args["query"] ?? args["q"] ?? ""
            let budget = Int(args["budget_tokens"] ?? "600") ?? 600
            result = .encoded(store.search(query: q, budgetTokens: budget, kindFilter: [.fixPlaybook, .gotcha]))

        case "get":
            guard let id = args["id"], !id.isEmpty else {
                result = .error(code: "E_MISSING_ID", message: "Missing required --id argument.")
                break
            }
            if let atom = store.getAtom(id: id) {
                result = .encoded(atom)
            } else {
                result = .error(code: "E_NOT_FOUND", message: "Atom not found: \(id)")
            }

        case "remember":
            guard let title = args["title"], !title.isEmpty else {
                result = .error(code: "E_MISSING_TITLE", message: "Missing required --title argument.")
                break
            }
            let summary = args["summary"] ?? title
            let kind = AtomKind(rawValue: args["kind"] ?? "FixPlaybook") ?? .fixPlaybook
            let ringVal = Int(args["ring"] ?? "2") ?? 2
            let ring = TrustRing(rawValue: ringVal) ?? .ring2Team
            let vault = args["vault"] ?? "helms-ai"
            let path = args["path"] ?? ""
            let atom = MemoryAtom(
                id: args["id"] ?? "atom_\(UUID().uuidString.prefix(8).lowercased())",
                kind: kind,
                title: title,
                summary: summary,
                body: args["body"] ?? summary,
                vaultId: vault,
                ring: ring,
                harnessId: harness.lowercased(),
                repoSlug: args["repo"] ?? "helms-ai/ferro-memories",
                validAsOfCommit: args["commit"] ?? "8233b1b",
                citedPaths: path.isEmpty ? [] : [path],
                errorSig: args["error_sig"] ?? ""
            )
            do {
                let stored = try store.remember(atom)
                result = .encoded(stored)
            } catch let err as GuardedPipelineError {
                result = .error(code: err.code, message: err.localizedDescription)
            } catch {
                result = .error(code: "E_REMEMBER_FAILED", message: error.localizedDescription)
            }

        case "supersede":
            guard let oldId = args["old_id"], !oldId.isEmpty,
                  let title = args["title"], !title.isEmpty else {
                result = .error(code: "E_MISSING_ARGS", message: "supersede requires --old-id and --title.")
                break
            }
            let newAtom = MemoryAtom(
                kind: AtomKind(rawValue: args["kind"] ?? "Architecture") ?? .architecture,
                title: title,
                summary: args["summary"] ?? title,
                vaultId: args["vault"] ?? "helms-ai",
                ring: .ring2Team,
                harnessId: harness.lowercased()
            )
            do {
                let stored = try store.supersede(oldId: oldId, with: newAtom)
                result = .success(["superseded_id": oldId, "new_atom_id": stored.id, "new_hash": stored.contentHash])
            } catch let err as GuardedPipelineError {
                result = .error(code: err.code, message: err.localizedDescription)
            } catch {
                result = .error(code: "E_SUPERSEDE_FAILED", message: error.localizedDescription)
            }

        case "pin":
            guard let id = args["id"], !id.isEmpty else {
                result = .error(code: "E_MISSING_ID", message: "pin requires --id.")
                break
            }
            let flag = (args["pinned"] ?? "true").lowercased() != "false"
            if let atom = store.pin(id: id, pinned: flag) {
                result = .success(["id": atom.id, "pinned": atom.pinned])
            } else {
                result = .error(code: "E_NOT_FOUND", message: "Atom not found: \(id)")
            }

        case "forget":
            guard let id = args["id"], !id.isEmpty else {
                result = .error(code: "E_MISSING_ID", message: "forget requires --id.")
                break
            }
            let removed = store.forget(id: id)
            result = removed
                ? .success(["id": id, "deleted": true])
                : .error(code: "E_NOT_FOUND", message: "Atom not found: \(id)")

        case "graduate":
            guard let id = args["id"], !id.isEmpty else {
                result = .error(code: "E_MISSING_ID", message: "graduate requires --id.")
                break
            }
            if let md = store.graduateToRulebookMarkdown(atomId: id) {
                result = .success([
                    "atom_id": id,
                    "suggested_path": ".rules/graduated-\(id).md",
                    "rulebook_markdown": md,
                ])
            } else {
                result = .error(code: "E_NOT_FOUND", message: "Atom not found: \(id)")
            }

        case "route-explain":
            let path = args["path"] ?? "src/core/router.ferro"
            let trace = store.router.routeExplain(
                path: path,
                gitOrg: args["git_org"] ?? "Helms-AI",
                branch: args["branch"] ?? "develop",
                harness: args["harness"] ?? harness.lowercased(),
                kind: AtomKind(rawValue: args["kind"] ?? "FixPlaybook") ?? .fixPlaybook
            )
            result = .encoded(trace)

        case "sleep":
            let days = Int(args["elapsed_days"] ?? "30") ?? 30
            result = .encoded(store.runRemSleep(elapsedDays: days))

        case "synapse":
            let action = args["action"] ?? "status"
            switch action {
            case "transports":
                let list = SynapseTransportKind.allCases.map { ["id": $0.rawValue, "name": $0.displayName, "status": $0.defaultStatus, "detail": $0.detail] }
                result = .success(["contract_id": FerroMemoriesConstants.synapseContractId, "vector_bytes_omitted": true, "transports": list])
            case "airlock":
                result = .encoded(store.airlockQueue)
            case "stage":
                guard let id = args["id"], !id.isEmpty else {
                    result = .error(code: "E_MISSING_ID", message: "synapse stage requires --id.")
                    break
                }
                do {
                    let env = try store.stageSynapseEnvelope(atomId: id, channel: args["channel"] ?? "helms-ai/ferro-memories")
                    result = .encoded(env)
                } catch let err as GuardedPipelineError {
                    result = .error(code: err.code, message: err.localizedDescription)
                } catch {
                    result = .error(code: "E_SYNAPSE_FAILED", message: error.localizedDescription)
                }
            case "approve":
                let hash = args["id"] ?? args["hash"] ?? ""
                result = store.approveAirlock(atomHash: hash)
                    ? .success(["atom_hash": hash, "approved": true])
                    : .error(code: "E_NOT_FOUND", message: "Airlock entry not found: \(hash)")
            case "reject":
                let hash = args["id"] ?? args["hash"] ?? ""
                store.rejectAirlock(atomHash: hash)
                result = .success(["atom_hash": hash, "rejected": true])
            default:
                result = .success([
                    "contract_id": FerroMemoriesConstants.synapseContractId,
                    "ring0_protected": true,
                    "vector_bytes_omitted": true,
                    "airlock_pending": store.airlockQueue.filter { !$0.approved }.count,
                    "transports_count": SynapseTransportKind.allCases.count,
                ])
            }

        case "tui":
            let st = store.statusSnapshot()
            let tuiText = "FerroMemories v\(st.version) | Atoms: \(st.atomsCount) (\(st.freshCount) fresh) | Lens: \(st.activeLens) | Embedder: \(st.activeEmbedder) | Airlock: \(st.airlockPendingCount) pending"
            result = .success(["tui_summary": tuiText, "atoms_count": st.atomsCount])

        case "help_json":
            result = CliEnvelope(ok: true, json: AiNativeHelp.helpJsonString())

        case "help_llms":
            result = .success(["llms_text": AiNativeHelp.helpLlmsString()])

        default:
            result = .error(code: "E_UNKNOWN_COMMAND", message: "Unknown command: \(rawCommand)")
        }

        appendAudit(harness: harness, command: cmd, ok: result.ok)
        return result
    }

    private func normalizeCommand(_ raw: String) -> String {
        var s = raw.lowercased()
        if s.hasPrefix("memories_") {
            s = String(s.dropFirst("memories_".count))
        }
        if s == "route_explain" { return "route-explain" }
        return s
    }

    private func appendAudit(harness: String, command: String, ok: Bool) {
        guard let url = auditURL else { return }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let entry: [String: Any] = [
            "ts": ISO8601DateFormatter().string(from: Date()),
            "harness": harness,
            "tool": "memories_\(command.replacingOccurrences(of: "-", with: "_"))",
            "status": ok ? "Allowed" : "Blocked",
        ]
        if let data = try? JSONSerialization.data(withJSONObject: entry),
           var line = String(data: data, encoding: .utf8) {
            line.append("\n")
            if let fd = FileHandle(forWritingAtPath: url.path) {
                defer { try? fd.close() }
                _ = try? fd.seekToEnd()
                try? fd.write(contentsOf: Data(line.utf8))
            } else {
                try? Data(line.utf8).write(to: url)
            }
        }
    }
}
