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
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.sortedKeys]
        if let data = try? enc.encode(value),
           let parsed = try? JSONSerialization.jsonObject(with: data) {
            if var dict = parsed as? [String: Any] {
                dict["ok"] = true
                if dict["schema_version"] == nil { dict["schema_version"] = 1 }
                let out = (try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys])) ?? data
                return CliEnvelope(ok: true, json: String(data: out, encoding: .utf8) ?? "{}")
            } else if let arr = parsed as? [Any] {
                return CliEnvelope.success(["items": arr, "count": arr.count])
            }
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

private final class SyncResultBox<T>: @unchecked Sendable {
    var value: Result<T, Error>?
}

private func awaitSync<T: Sendable>(timeoutSeconds: TimeInterval = 15, _ operation: @escaping @Sendable () async throws -> T) throws -> T {
    let sem = DispatchSemaphore(value: 0)
    let box = SyncResultBox<T>()
    Task.detached {
        do {
            box.value = .success(try await operation())
        } catch {
            box.value = .failure(error)
        }
        sem.signal()
    }
    let waitRes = sem.wait(timeout: .now() + timeoutSeconds)
    if waitRes == .timedOut {
        throw TransportError.networkFailure("Timed out after \(Int(timeoutSeconds))s")
    }
    guard let res = box.value else {
        throw TransportError.networkFailure("Operation completed without result")
    }
    return try res.get()
}

public final class CommandDispatcher: @unchecked Sendable {
    public let store: BrainStore
    private let auditStore: AuditLogStore?
    private let meaning: MeaningSearch?

    /// Without `meaning`, every search goes by words.
    public init(store: BrainStore, auditURL: URL? = nil, meaning: MeaningSearch? = nil) {
        self.store = store
        self.meaning = meaning
        self.auditStore = auditURL.map { AuditLogStore(fileURL: $0) }
    }

    /// Asks the models for a few seconds at most. After that, the word search answers.
    private func search(
        _ query: String, context: WorkingContext = WorkingContext(), lens: ContextLens? = nil,
        vault: String = "helms-ai", budget: Int, kinds: Set<AtomKind>? = nil, wordsOnly: Bool
    ) -> SearchResponse {
        if let meaning, !wordsOnly, MeaningSearch.isQuestion(query) {
            let store = store
            let found = try? awaitSync(timeoutSeconds: 5) {
                await meaning.search(store, query: query, context: context, lens: lens, activeVault: vault, budgetTokens: budget, kindFilter: kinds)
            }
            if let found { return found }
        }
        return store.search(query: query, context: context, lens: lens, activeVault: vault, budgetTokens: budget, kindFilter: kinds)
    }

    public func dispatch(command rawCommand: String, args: [String: String], harness: String = "CLI") -> CliEnvelope {
        let start = CFAbsoluteTimeGetCurrent()
        let cmd = normalizeCommand(rawCommand)
        let repoURL = resolveRepoURL(from: args)
        let result: CliEnvelope

        switch cmd {
        case "status":
            result = .encoded(store.statusSnapshot())

        case "sync":
            if let path = args["jsonl_path"], !path.isEmpty {
                let ingested = store.syncJsonlFile(
                    at: URL(fileURLWithPath: path),
                    harnessId: args["harness"] ?? harness.lowercased(),
                    repoSlug: args["repo"] ?? repoURL.lastPathComponent
                )
                result = .success([
                    "command": "sync",
                    "mode": "single_file",
                    "jsonl_path": path,
                    "lines_ingested": ingested,
                    "status": "ok",
                ])
            } else {
                let roots = args["root"].map { [HarnessWatchRoot(harnessId: args["harness"] ?? "custom", rootURL: URL(fileURLWithPath: $0))] }
                    ?? HarnessWatcherService.defaultWatchRoots()
                let discovered = HarnessWatcherService.discoverSessions(roots: roots)
                let watcher = HarnessDirectoryWatcher(store: store, roots: roots)
                let ingested = watcher.syncNow()
                result = .success([
                    "command": "sync",
                    "mode": "multi_harness",
                    "sessions_discovered": discovered.count,
                    "harnesses_scanned": Array(Set(discovered.map(\.harnessId))).sorted(),
                    "lines_ingested": ingested,
                    "ingest_events_total": store.ingestEvents(limit: 500).count,
                    "status": ingested > 0 ? "synced" : "up_to_date",
                ])
            }

        case "watch":
            if args["install_launch_agent"] == "true" {
                guard let bin = args["binary_path"] ?? ProcessInfo.processInfo.arguments.first else {
                    result = .error(code: "E_MISSING_BINARY", message: "Could not locate ferro-memories executable path.")
                    break
                }
                do {
                    let plistURL = try LaunchAgentHelper.install(binaryPath: bin)
                    result = .success([
                        "command": "watch",
                        "action": "install_launch_agent",
                        "plist_path": plistURL.path,
                        "status": "installed",
                    ])
                } catch {
                    result = .error(code: "E_LAUNCH_AGENT_FAILED", message: error.localizedDescription)
                }
            } else if args["uninstall_launch_agent"] == "true" {
                do {
                    try LaunchAgentHelper.uninstall()
                    result = .success([
                        "command": "watch",
                        "action": "uninstall_launch_agent",
                        "status": "uninstalled",
                    ])
                } catch {
                    result = .error(code: "E_LAUNCH_AGENT_FAILED", message: error.localizedDescription)
                }
            } else {
                let sessions = HarnessWatcherService.discoverSessions()
                result = .success([
                    "command": "watch",
                    "mode": "byte_offset_jsonl",
                    "ring": 0,
                    "target_latency_ms": 50,
                    "sessions_discovered": sessions.count,
                    "harnesses": SmartAutoDetect.detectHarnesses().map(\.id),
                    "launch_agent_installed": FileManager.default.fileExists(atPath: LaunchAgentHelper.defaultPlistURL.path),
                ])
            }

        case "briefing":
            let liveCtx = GitFreshnessEngine.detectLiveWorkingContext(repoRoot: repoURL, activeErrorSig: args["error_sig"] ?? "")
            let ctx = WorkingContext(
                repoSlug: args["repo"] ?? liveCtx.repoSlug,
                branch: args["branch"] ?? liveCtx.branch,
                activeFile: args["file"] ?? liveCtx.activeFile,
                activeErrorSig: args["error_sig"] ?? liveCtx.activeErrorSig
            )
            let cap = min(150, max(32, Int(args["budget_tokens"] ?? "150") ?? 150))
            let cue = store.buildPrimingCue(context: ctx, budgetTokens: cap)
            store.recordUsageSignal(UsageSignalRecord(
                surface: harness.lowercased(),
                eventType: "briefing",
                query: ctx.repoSlug,
                queryClass: QueryIntent.repoBriefing.rawValue,
                usedTokens: cue.usedTokens,
                budgetTokens: cue.budgetTokens
            ))
            result = .encoded(cue)

        case "search":
            let q = args["query"] ?? args["q"] ?? ""
            let lens = ContextLens(rawValue: args["lens"] ?? "") ?? store.activeLens
            let vault = args["vault"] ?? (lens == .isolated ? "isolated-client" : "helms-ai")
            let budget = Int(args["budget_tokens"] ?? "600") ?? 600
            let liveCtx = GitFreshnessEngine.detectLiveWorkingContext(repoRoot: repoURL)
            let ctx = WorkingContext(
                repoSlug: args["repo"] ?? liveCtx.repoSlug,
                branch: args["branch"] ?? liveCtx.branch,
                activeFile: args["file"] ?? "",
                activeErrorSig: args["error_sig"] ?? ""
            )
            let sr = search(q, context: ctx, lens: lens, vault: vault, budget: budget, wordsOnly: args["words_only"] == "true")
            store.recordUsageSignal(UsageSignalRecord(
                surface: harness.lowercased(),
                eventType: "search",
                query: q,
                queryClass: QueryIntentClassifier.classify(q).rawValue,
                hitIds: sr.hits.map(\.id),
                latencyMs: sr.latencyMs,
                usedTokens: sr.usedTokens,
                budgetTokens: sr.budgetTokens
            ))
            result = .encoded(sr)

        case "why":
            let q = args["query"] ?? args["q"] ?? ""
            let budget = Int(args["budget_tokens"] ?? "600") ?? 600
            let sr = search(q, budget: budget, kinds: [.decision, .architecture], wordsOnly: args["words_only"] == "true")
            store.recordUsageSignal(UsageSignalRecord(
                surface: harness.lowercased(),
                eventType: "search",
                query: q,
                queryClass: QueryIntentClassifier.classify(q).rawValue,
                hitIds: sr.hits.map(\.id),
                latencyMs: sr.latencyMs,
                usedTokens: sr.usedTokens,
                budgetTokens: sr.budgetTokens
            ))
            result = .encoded(sr)

        case "fix":
            let q = args["query"] ?? args["q"] ?? ""
            let budget = Int(args["budget_tokens"] ?? "600") ?? 600
            let sr = search(q, budget: budget, kinds: [.fixPlaybook, .gotcha], wordsOnly: args["words_only"] == "true")
            store.recordUsageSignal(UsageSignalRecord(
                surface: harness.lowercased(),
                eventType: "search",
                query: q,
                queryClass: QueryIntent.errorDebug.rawValue,
                hitIds: sr.hits.map(\.id),
                latencyMs: sr.latencyMs,
                usedTokens: sr.usedTokens,
                budgetTokens: sr.budgetTokens
            ))
            result = .encoded(sr)

        case "get":
            guard let id = args["id"], !id.isEmpty else {
                result = .error(code: "E_MISSING_ID", message: "Missing required --id argument.")
                break
            }
            if let atom = store.getAtom(id: id) {
                store.recordUsageSignal(UsageSignalRecord(surface: harness.lowercased(), eventType: "get", atomId: id))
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
            let liveHead = args["commit"] ?? GitFreshnessEngine.currentHeadCommit(repoRoot: repoURL) ?? ""
            let liveCtx = GitFreshnessEngine.detectLiveWorkingContext(repoRoot: repoURL)
            let atom = MemoryAtom(
                id: args["id"] ?? "atom_\(UUID().uuidString.prefix(8).lowercased())",
                kind: kind,
                title: title,
                summary: summary,
                body: args["body"] ?? summary,
                vaultId: vault,
                ring: ring,
                harnessId: harness.lowercased(),
                repoSlug: args["repo"] ?? liveCtx.repoSlug,
                validAsOfCommit: liveHead,
                citedPaths: path.isEmpty ? [] : [path],
                errorSig: args["error_sig"] ?? ""
            )
            do {
                let unchosen = Set([args["vault"] == nil ? PlacementField.vault : nil, args["ring"] == nil ? .ring : nil].compactMap(\.self))
                let stored = try store.remember(atom, repoRoot: repoURL, unchosen: unchosen)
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
            let liveHead = args["commit"] ?? GitFreshnessEngine.currentHeadCommit(repoRoot: repoURL) ?? ""
            let newAtom = MemoryAtom(
                kind: AtomKind(rawValue: args["kind"] ?? "Architecture") ?? .architecture,
                title: title,
                summary: args["summary"] ?? title,
                vaultId: args["vault"] ?? "helms-ai",
                ring: .ring2Team,
                harnessId: harness.lowercased(),
                validAsOfCommit: liveHead
            )
            do {
                let stored = try store.supersede(oldId: oldId, with: newAtom)
                try? store.upsertGraphEdge(GraphEdge(fromId: stored.id, toId: oldId, relation: "supersedes"))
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
                store.recordUsageSignal(UsageSignalRecord(surface: harness.lowercased(), eventType: flag ? "pin" : "unpin", atomId: id))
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
            if removed {
                store.recordUsageSignal(UsageSignalRecord(surface: harness.lowercased(), eventType: "forget", atomId: id))
            }
            result = removed
                ? .success(["id": id, "deleted": true])
                : .error(code: "E_NOT_FOUND", message: "Atom not found: \(id)")

        case "graduate":
            guard let id = args["id"], !id.isEmpty else {
                result = .error(code: "E_MISSING_ID", message: "graduate requires --id.")
                break
            }
            guard let atom = store.getAtom(id: id), let md = store.graduateToRulebookMarkdown(atomId: id) else {
                result = .error(code: "E_NOT_FOUND", message: "Atom not found: \(id)")
                break
            }
            let slug = args["slug"].map { RulebookGraduator.slugify($0) } ?? RulebookGraduator.slugify(atom.id)
            if args["write"] == "true" {
                let targetRepo = args["repo"].map { URL(fileURLWithPath: $0) } ?? repoURL
                let req = RulebookGraduationRequest(
                    repoRoot: targetRepo,
                    slug: slug,
                    description: atom.summary,
                    title: atom.title,
                    body: atom.body,
                    globs: atom.citedPaths,
                    runSync: args["no_sync"] != "true"
                )
                do {
                    let grad = try RulebookGraduator.graduate(req)
                    result = .success([
                        "atom_id": id,
                        "written": true,
                        "rule_file": grad.ruleFileURL,
                        "slug": grad.slug,
                        "sync_ran": grad.syncRan,
                        "sync_command": grad.syncCommand,
                        "sync_exit_code": Int(grad.syncExitCode),
                        "suggested_path": ".rules/graduated-\(grad.slug).md",
                        "rulebook_markdown": md,
                    ])
                } catch {
                    result = .error(code: "E_GRADUATE_FAILED", message: error.localizedDescription)
                }
            } else {
                result = .success([
                    "atom_id": id,
                    "written": false,
                    "suggested_path": ".rules/graduated-\(id).md",
                    "rulebook_markdown": md,
                ])
            }

        case "route-explain":
            let path = args["path"] ?? ""
            let routerWithRepo = MemoryRouter.loadWithRepoPolicy(repoRoot: repoURL, base: store.router)
            let liveCtx = GitFreshnessEngine.detectLiveWorkingContext(repoRoot: repoURL)
            let inferredOrg = liveCtx.repoSlug.split(separator: "/").first.map(String.init) ?? ""
            let trace = routerWithRepo.routeExplain(
                path: path,
                gitOrg: args["git_org"] ?? inferredOrg,
                branch: args["branch"] ?? liveCtx.branch,
                harness: args["harness"] ?? harness.lowercased(),
                kind: AtomKind(rawValue: args["kind"] ?? "FixPlaybook") ?? .fixPlaybook
            )
            result = .encoded(trace)

        case "sleep":
            let settings = PreferencesStore().current
            result = .encoded(store.runRemSleep(options: SleepOptions(removesUnused: settings.autoPruneEnabled, offersToShare: settings.stageAirlockEnabled)))

        case "tune":
            result = handleTune(args: args)

        case "hygiene":
            result = handleHygiene(args: args)

        case "feedback":
            guard let id = args["id"], !id.isEmpty,
                  let rating = args["rating"], !rating.isEmpty else {
                result = .error(code: "E_MISSING_ARGS", message: "feedback requires --id and --rating (helpful|noise).")
                break
            }
            let quarantine = (args["quarantine"] ?? "false").lowercased() == "true"
            let applied = AdaptiveEngineController.applyFeedback(
                store: store,
                atomId: id,
                rating: rating,
                surface: harness.lowercased(),
                reason: args["reason"] ?? "",
                quarantineIfNoise: quarantine
            )
            result = applied
                ? .success(["id": id, "rating": rating.lowercased(), "quarantined": quarantine && rating.lowercased() == "noise"])
                : .error(code: "E_FEEDBACK_FAILED", message: "Invalid rating '\(rating)' or atom not found: \(id)")

        case "synapse":
            result = handleSynapse(args: args, repoURL: repoURL)

        case "tui":
            let st = store.statusSnapshot()
            let tuiText = "FerroMemories v\(st.version) | Atoms: \(st.atomsCount) (\(st.freshCount) fresh) | Lens: \(st.activeLens) | Embedder: \(st.activeEmbedder) | Airlock: \(st.airlockPendingCount) pending"
            result = .success([
                "tui_summary": tuiText,
                "atoms_count": st.atomsCount,
                "airlock_pending": st.airlockPendingCount,
                "interactive": false,
            ])

        case "help_json":
            result = CliEnvelope(ok: true, json: AiNativeHelp.helpJsonString())

        case "help_llms":
            result = .success(["llms_text": AiNativeHelp.helpLlmsString()])

        default:
            result = .error(code: "E_UNKNOWN_COMMAND", message: "Unknown command: \(rawCommand)")
        }

        let latencyMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        appendAudit(harness: harness, command: cmd, atomId: args["id"] ?? args["old_id"] ?? "", ok: result.ok, latencyMs: latencyMs)
        return result
    }

    private func handleTune(args: [String: String]) -> CliEnvelope {
        let action = (args["action"] ?? "status").lowercased()
        switch action {
        case "evaluate":
            return .encoded(AdaptiveEngineController.evaluateAndApply(store: store, trigger: "cli_evaluate", dryRun: true))
        case "apply":
            let dryRun = (args["dry_run"] ?? "false").lowercased() == "true"
            return .encoded(AdaptiveEngineController.evaluateAndApply(store: store, trigger: "cli_apply", dryRun: dryRun))
        case "rollback":
            let targetRev = args["revision"].flatMap { Int($0) }
            if let restored = AdaptiveEngineController.rollback(store: store, toRevision: targetRev) {
                return .encoded(restored)
            }
            return .error(code: "E_NO_REVISION", message: "No previous policy revision available to roll back to.")
        case "freeze":
            if store.activePolicyRevision() == nil {
                _ = try? store.savePolicyRevision(PolicyRevisionRecord(policy: store.activeTuningPolicy(), rationale: "baseline snapshot before freeze", trigger: "freeze"))
            }
            try? store.setPolicyFrozen(true)
            return .success(["action": "freeze", "frozen": true])
        case "unfreeze":
            try? store.setPolicyFrozen(false)
            return .success(["action": "unfreeze", "frozen": false])
        case "history":
            return .encoded(store.policyRevisionHistory(limit: 30))
        case "benchmark":
            return .encoded(IntelligenceBenchmarkSuite.run(policy: store.activeTuningPolicy()))
        case "maintenance":
            return .encoded(store.runMaintenance(optimizeFts: true, checkpointWal: true))
        default:
            let policy = store.activeTuningPolicy()
            let telemetry = AdaptiveEngineController.analyzeTelemetry(store: store)
            let rev = store.activePolicyRevision()?.revision ?? 0
            return .success([
                "action": "status",
                "active_revision": rev,
                "policy_version": policy.version,
                "frozen": policy.frozen,
                "learned_patterns": store.listLearnedNoisePatterns(activeOnly: true).count,
                "signals_analyzed": telemetry.signalsAnalyzed,
                "overall_ctr": telemetry.overallCtr,
                "reformulation_misses": telemetry.reformulationMissCount,
                "helpful_count": telemetry.helpfulCount,
                "noise_count": telemetry.noiseCount,
                "wal_bytes": telemetry.walBytes,
                "atoms_count": telemetry.atomsCount,
                "quarantined_count": telemetry.quarantinedCount,
            ])
        }
    }

    private func handleHygiene(args: [String: String]) -> CliEnvelope {
        let action = (args["action"] ?? "audit").lowercased()
        switch action {
        case "quarantine":
            if let id = args["id"], !id.isEmpty {
                let ok = store.quarantineAtom(id: id, reason: args["reason"] ?? "Manual quarantine", noiseScore: 0.85, patternSignature: "manual")
                return ok
                    ? .success(["action": "quarantine", "id": id, "quarantined": true])
                    : .error(code: "E_NOT_FOUND", message: "Atom not found: \(id)")
            }
            let dryRun = (args["dry_run"] ?? "false").lowercased() == "true"
            return .encoded(MemoryHygieneEngine.quarantineNoise(store: store, dryRun: dryRun))
        case "list":
            return .encoded(store.listQuarantinedAtoms(limit: 200))
        case "restore":
            guard let id = args["id"], !id.isEmpty else {
                return .error(code: "E_MISSING_ID", message: "hygiene restore requires --id.")
            }
            if let restored = store.restoreQuarantinedAtom(atomId: id) {
                return .encoded(restored)
            }
            return .error(code: "E_NOT_FOUND", message: "Quarantined atom not found: \(id)")
        case "prune":
            if let id = args["id"], !id.isEmpty {
                let ok = store.pruneQuarantinedAtom(atomId: id)
                return ok
                    ? .success(["action": "prune", "id": id, "pruned": true])
                    : .error(code: "E_NOT_FOUND", message: "Quarantined atom not found: \(id)")
            }
            let count = store.pruneAllQuarantined()
            return .success(["action": "prune", "pruned_count": count])
        case "merge":
            let merged = MemoryHygieneEngine.mergeNearDuplicates(store: store)
            return .success(["action": "merge", "merged_count": merged])
        default:
            return .encoded(store.auditHygiene())
        }
    }

    private func handleSynapse(args: [String: String], repoURL: URL) -> CliEnvelope {
        let action = (args["action"] ?? "status").lowercased()
        let channel = args["channel"] ?? GitFreshnessEngine.detectLiveWorkingContext(repoRoot: repoURL).repoSlug

        switch action {
        case "transports":
            let list = SynapseTransportKind.allCases.map {
                ["id": $0.rawValue, "name": $0.displayName, "status": $0.defaultStatus, "detail": $0.detail]
            }
            return .success([
                "contract_id": FerroMemoriesConstants.synapseContractId,
                "vector_bytes_omitted": true,
                "transports": list,
            ])

        case "peers":
            let stored = store.peers()
            return .encoded(stored)

        case "airlock":
            return .encoded(store.airlockQueue)

        case "stage":
            guard let id = args["id"], !id.isEmpty else {
                return .error(code: "E_MISSING_ID", message: "synapse stage requires --id.")
            }
            do {
                let env = try store.stageSynapseEnvelope(atomId: id, channel: channel)
                return .encoded(env)
            } catch let err as GuardedPipelineError {
                return .error(code: err.code, message: err.localizedDescription)
            } catch {
                return .error(code: "E_SYNAPSE_FAILED", message: error.localizedDescription)
            }

        case "approve":
            let hash = args["id"] ?? args["hash"] ?? ""
            return store.approveAirlock(atomHash: hash)
                ? .success(["atom_hash": hash, "approved": true])
                : .error(code: "E_NOT_FOUND", message: "Airlock entry not found: \(hash)")

        case "reject":
            let hash = args["id"] ?? args["hash"] ?? ""
            store.rejectAirlock(atomHash: hash)
            return .success(["atom_hash": hash, "rejected": true])

        case "pair":
            if let token = args["token"], !token.isEmpty {
                do {
                    let peer = try SynapsePairing.completeHandshake(tokenURL: token)
                    let rec = StoredPeerRecord(
                        id: peer.id,
                        displayName: peer.displayName,
                        publicKeyHex: peer.signingPublicKeyHex,
                        fingerprint: peer.fingerprintSha256,
                        transport: args["transport"] ?? "git-ref",
                        endpoint: peer.endpoint ?? "",
                        trustedRings: peer.allowedRings,
                        verified: true,
                        addedAt: peer.addedAt,
                        lastSeenAt: peer.verifiedAt
                    )
                    try store.upsertPeer(rec)
                    return .success([
                        "paired": true,
                        "peer_id": rec.id,
                        "display_name": rec.displayName,
                        "fingerprint": rec.fingerprint,
                    ])
                } catch {
                    return .error(code: "E_PAIRING_FAILED", message: error.localizedDescription)
                }
            } else {
                do {
                    let identity = try NodeIdentity.loadOrCreate()
                    let name = args["name"] ?? Host.current().localizedName ?? "ferro-node"
                    let token = try SynapsePairing.createPairingToken(
                        identity: identity,
                        displayName: name,
                        channel: channel,
                        endpoint: args["endpoint"]
                    )
                    return .success([
                        "action": "pair",
                        "node_id": identity.shortFingerprint,
                        "fingerprint": identity.fingerprintSha256,
                        "channel": channel,
                        "pairing_token": token,
                    ])
                } catch {
                    return .error(code: "E_IDENTITY_FAILED", message: error.localizedDescription)
                }
            }

        case "push":
            let approved = store.approvedToShare
            guard !approved.isEmpty else {
                return .success([
                    "action": "push",
                    "published": 0,
                    "detail": "No approved envelopes in Outbound Airlock.",
                ])
            }
            let transportKind = SynapseTransportKind(rawValue: args["transport"] ?? "git-ref") ?? .gitRef
            do {
                let published: [String]
                switch transportKind {
                case .gitRef:
                    let transport = GitRefSynapseTransport(repoURL: repoURL, remoteName: args["remote"] ?? "origin")
                    published = try awaitSync {
                        var ids: [String] = []
                        for env in approved {
                            let res = try await transport.publish(env)
                            ids.append(res.envelopeHash)
                        }
                        return ids
                    }
                case .natsAgentBus:
                    return .error(code: "E_REFERENCE_REQUIRED", message: "Agent Bus requires an authenticated reference session.")
                case .byoCloud:
                    let folder = args["cloud_dir"].map { URL(fileURLWithPath: $0) }
                        ?? AppFolders.cloudSync
                    let identity = try NodeIdentity.loadOrCreate()
                    let key = SynapseAEAD.deriveChannelKey(masterSecret: identity.signingKey.rawRepresentation, channel: channel)
                    let transport = ByoCloudSyncTransport(backend: .localFolder(folder), channel: channel, channelKey: key)
                    published = try awaitSync {
                        var ids: [String] = []
                        for env in approved {
                            let res = try await transport.publish(env)
                            ids.append(res.envelopeHash)
                        }
                        return ids
                    }
                case .directP2P, .federatedAsk:
                    return .error(code: "E_TRANSPORT_UNSUPPORTED", message: "Use git-ref, nats-agent-bus, or byo-e2ee-cloud for CLI push.")
                }
                return .success([
                    "action": "push",
                    "transport": transportKind.rawValue,
                    "published": published.count,
                    "envelope_hashes": published,
                ])
            } catch {
                return .error(code: "E_SYNAPSE_PUSH_FAILED", message: error.localizedDescription)
            }

        case "pull":
            let transportKind = SynapseTransportKind(rawValue: args["transport"] ?? "git-ref") ?? .gitRef
            do {
                let pullResult: TransportPullResult
                switch transportKind {
                case .gitRef:
                    let transport = GitRefSynapseTransport(repoURL: repoURL, remoteName: args["remote"] ?? "origin")
                    pullResult = try awaitSync { try await transport.pull(since: args["since"]) }
                case .natsAgentBus:
                    return .error(code: "E_REFERENCE_REQUIRED", message: "Agent Bus requires an authenticated reference session.")
                case .byoCloud:
                    let folder = args["cloud_dir"].map { URL(fileURLWithPath: $0) }
                        ?? AppFolders.cloudSync
                    let identity = try NodeIdentity.loadOrCreate()
                    let key = SynapseAEAD.deriveChannelKey(masterSecret: identity.signingKey.rawRepresentation, channel: channel)
                    let transport = ByoCloudSyncTransport(backend: .localFolder(folder), channel: channel, channelKey: key)
                    pullResult = try awaitSync { try await transport.pull(since: args["since"]) }
                case .directP2P, .federatedAsk:
                    return .error(code: "E_TRANSPORT_UNSUPPORTED", message: "Use git-ref, nats-agent-bus, or byo-e2ee-cloud for CLI pull.")
                }
                return .success([
                    "action": "pull",
                    "transport": transportKind.rawValue,
                    "pulled_count": pullResult.envelopes.count,
                    "next_cursor": pullResult.nextCursor ?? "",
                    "envelopes": pullResult.envelopes.map { ["atom_hash": $0.atomHash, "title": $0.title, "ring": $0.ring] },
                ])
            } catch {
                return .error(code: "E_SYNAPSE_PULL_FAILED", message: error.localizedDescription)
            }

        case "ask":
            let q = args["query"] ?? args["q"] ?? ""
            guard !q.isEmpty else {
                return .error(code: "E_MISSING_QUERY", message: "synapse ask requires --query.")
            }
            do {
                let identity = try NodeIdentity.loadOrCreate()
                let req = try FederatedQueryRequest(query: q, channel: channel).signed(with: identity)
                let gitTransport = GitRefSynapseTransport(repoURL: repoURL, remoteName: args["remote"] ?? "origin")
                let hits = try awaitSync { try await gitTransport.askMesh(query: req) }
                return .success([
                    "action": "ask",
                    "query": q,
                    "matches": hits.count,
                    "results": hits.map { ["atom_hash": $0.atomHash, "title": $0.title, "generalized_path": $0.generalizedPath] },
                ])
            } catch {
                return .error(code: "E_SYNAPSE_ASK_FAILED", message: error.localizedDescription)
            }

        default:
            let fingerprint = (try? NodeIdentity.loadOrCreate().shortFingerprint) ?? "unavailable"
            return .success([
                "contract_id": FerroMemoriesConstants.synapseContractId,
                "node_id": fingerprint,
                "ring0_protected": true,
                "vector_bytes_omitted": true,
                "airlock_pending": store.airlockQueue.filter { !$0.approved }.count,
                "peers_count": store.peers().count,
                "transports_count": SynapseTransportKind.allCases.count,
            ])
        }
    }

    private func resolveRepoURL(from args: [String: String]) -> URL {
        if let repo = args["repo"], !repo.isEmpty, repo.hasPrefix("/") {
            return URL(fileURLWithPath: repo)
        }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    }

    private func normalizeCommand(_ raw: String) -> String {
        var s = raw.lowercased()
        if s.hasPrefix("memories_") {
            s = String(s.dropFirst("memories_".count))
        }
        if s == "route_explain" { return "route-explain" }
        return s
    }

    private func appendAudit(harness: String, command: String, atomId: String, ok: Bool, latencyMs: Double) {
        guard let auditStore else { return }
        auditStore.append(AuditEvent(
            command: "memories_\(command.replacingOccurrences(of: "-", with: "_"))",
            harness: harness,
            atomId: atomId,
            detail: ok ? "Completed" : "Rejected",
            ok: ok,
            errorCode: ok ? "" : "E_COMMAND_ERROR",
            latencyMs: latencyMs
        ))
    }
}
