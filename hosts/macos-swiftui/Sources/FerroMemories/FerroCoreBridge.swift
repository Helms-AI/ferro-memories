import AppKit
import FerroMemoriesKit
import Foundation
import Observation

public enum AppPillar: String, CaseIterable, Identifiable, Sendable {
    case overview = "brain_overview"
    case graph = "knowledge_graph"
    case search = "search_debugger"
    case activitySleep = "brain_activity_sleep"
    case synapse = "synapse_mesh"
    case vaults = "vaults_routing"
    case harnesses = "harness_embedder"
    case settings = "settings_cli_mcp"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .overview: return "Overview"
        case .graph: return "Graph"
        case .search: return "Search"
        case .activitySleep: return "Activity & Sleep"
        case .synapse: return "Synapse"
        case .vaults: return "Vaults"
        case .harnesses: return "Harnesses"
        case .settings: return "Settings"
        }
    }

    public var isCoreWorkspacePillar: Bool { self != .settings }
}

struct JsonlIngestRow: Identifiable, Sendable {
    let id = UUID()
    let time: String
    let harness: String
    let title: String
    let cursorPath: String
    let outcome: String
    let latencyMs: Int
    let isWarning: Bool
}

struct AuditLogRow: Identifiable, Sendable {
    let id = UUID()
    let time: String
    let harness: String
    let tool: String
    let detail: String
    let status: String
    let blocked: Bool
}

enum GraphNodeCategory: String, Sendable, CaseIterable {
    case atom = "Atom"
    case file = "File"
    case errorSig = "ErrorSig"
    case commit = "Commit"
    case harness = "Harness"
    case peer = "Peer"
    case rule = "Rule"
}

enum GraphTopologyMode: String, CaseIterable, Identifiable, Sendable {
    case neuralSphere = "Neural Sphere"
    case fourStrata = "4-Strata Stack"
    case gitTimeline = "Git Timeline"
    case vaultIslands = "Vault Islands"

    var id: String { rawValue }
}

struct Vec3D: Sendable, Equatable {
    var x: Double
    var y: Double
    var z: Double
}

struct KnowledgeGraphNode: Identifiable, Sendable {
    let id: String
    let shortLabel: String
    let title: String
    let subtitle: String
    let body: String
    let category: GraphNodeCategory
    let atomKind: AtomKind?
    let atomId: String?
    let vaultId: String
    let ring: Int
    let stratumLayer: Int // 0 = Hippocampus/Entity, 1 = Code/Git, 2 = Neocortex, 3 = Working/Primed
    let commitOrder: Double // -1.0 (oldest) .. +1.0 (newest)
    let freshness: String
    let weight: Double
    let tokenCost: Int
    let spherePos: Vec3D
}

struct KnowledgeGraphEdge: Identifiable, Sendable {
    var id: String { "\(fromId)->\(toId):\(relation)" }
    let fromId: String
    let toId: String
    let relation: String
}

@Observable
@MainActor
final class FerroMemoriesAppModel {
    let store: BrainStore

    // Navigation, Theme & Workspace Customization
    var activePillar: AppPillar = .overview
    var defaultLanding: AppPillar = .overview
    var pinnedPillars: Set<AppPillar> = Set(AppPillar.allCases)
    var trayOnlyMode: Bool = false
    var theme: UiThemeStyle = UiThemeStyle(from: .resolve("ferro"))
    var coreAuditOk: Bool = true
    var statusBanner: String = ""

    // Overview + Remember Sheet
    var overviewKindFilter: String = "All"
    var selectedOverviewAtomId: String?
    var showRememberSheet: Bool = false
    var rememberTitle: String = ""
    var rememberSummary: String = ""
    var rememberKind: AtomKind = .fixPlaybook
    var rememberVault: String = "helms-ai"
    var rememberRing: TrustRing = .ring2Team
    var rememberPath: String = "src/core/router.ferro"
    var rememberErrorSig: String = ""

    // Interactive 3D Knowledge Graph Explorer
    var selectedGraphNodeId: String = "atom_g004_sha256"
    var graphSearchQuery: String = ""
    var graphTopology: GraphTopologyMode = .neuralSphere
    var graphHopDepth: Int = 1 // 0 = Focus, 1 = 1-Hop, 2 = 2-Hop
    var graphFilter: String = "All" // All, Atoms, Code & Git, Drifted
    var graphPathTargetId: String = ""
    var graphYaw: Double = -0.38
    var graphPitch: Double = 0.28
    var graphZoom: Double = 1.04
    var graphAutoOrbit: Bool = false
    var graphBlastRadiusMode: Bool = false
    var graphContextPackNotice: String = ""

    // Working Context & Search Debugger
    var workingContext: WorkingContext = WorkingContext()
    var activeLens: ContextLens = .auto
    var searchQuery: String = "G004 plugger.lock digest mismatch"
    var budgetTokensDouble: Double = 600
    var searchResponse: SearchResponse
    var selectedHitId: String?
    var searchInspectorTab: String = "Breakdown" // Breakdown, Step-2 JSON

    // Activity & REM Sleep
    var sleepSchedule: String = "Idle on AC (Recommended)"
    var selectedSleepLlmId: String = "apple-foundation-models"
    var idleLlmEnabled: Bool = true
    var autoPruneEnabled: Bool = true
    var stageAirlockEnabled: Bool = true
    var lastSleepReport: SleepReport?
    var noiseStrippedTotal: Int = 412
    var jsonlFeed: [JsonlIngestRow] = [
        JsonlIngestRow(time: "17:28:14", harness: "Claude Code", title: "Verified error -> fix pair extracted (G004)", cursorPath: "~/.claude/projects/ferro-memories/session.jsonl @ +4,812 B", outcome: "Promoted", latencyMs: 24, isWarning: false),
        JsonlIngestRow(time: "17:24:02", harness: "Codex CLI", title: "400-line compiler stdout dump stripped by Signal Extractor", cursorPath: "~/.codex/sessions/2026-12-29.jsonl @ +18,440 B", outcome: "Noise Folded", latencyMs: 31, isWarning: false),
        JsonlIngestRow(time: "17:19:41", harness: "Antigravity", title: "Architecture atom distilled from Phase 1 plan", cursorPath: "brain/bc5e689e/transcript.jsonl @ +2,190 B", outcome: "Queued REM", latencyMs: 19, isWarning: false),
        JsonlIngestRow(time: "17:12:09", harness: "OpenCode", title: "AWS key pattern redacted fail-closed in GuardedPipeline", cursorPath: "~/.opencode/logs/run_04.jsonl @ +912 B", outcome: "Redacted", latencyMs: 12, isWarning: true),
    ]

    // Synapse Mesh & Airlock
    var selectedAirlockHash: String?
    var pairingInviteToken: String = ""
    var ring0TestFeedback: String = ""
    var enabledTransports: Set<SynapseTransportKind> = [.gitRef, .natsAgentBus, .directP2P, .federatedAsk]

    // Vaults & Rule Simulator
    var simulatorPath: String = "/Users/ryan/GitHub/helms-ai/ferro-memories/src/core/router.ferro"
    var simulatorOrg: String = "Helms-AI"
    var simulatorTrace: RouteTrace
    var showNewRuleForm: Bool = false
    var newRulePath: String = "experiments/"
    var newRuleVault: String = "personal"
    var newRuleRing: TrustRing = .ring1Personal
    var newRuleIsolated: Bool = false

    // Harnesses & Smart Auto-Detect Embedders
    var detectedHarnesses: [DetectedHarnessItem] = SmartAutoDetect.detectHarnesses()
    var selectedHarnessId: String = "codex"
    var harnessInstallMcp: Bool = true
    var harnessInstallSkill: Bool = true
    var harnessInstallHook: Bool = true
    var embedders: [EmbedderOption] = SmartAutoDetect.detectEmbedders()
    var sleepLlms: [SleepLlmOption] = SmartAutoDetect.detectSleepLlms()
    var activeEmbedderId: String
    var selectedCoreMlModel: String = "bge-small-en-v1.5 (64 MB)"

    // Settings, Rulebook & CLI/MCP Audit Log
    var rulebookGraduateEnabled: Bool = true
    var graduatedPreview: String = ""
    var cliViewTab: String = "help --llms"
    var gateVerificationSummary: String = ""
    var auditRows: [AuditLogRow] = [
        AuditLogRow(time: "17:31:04", harness: "Antigravity", tool: "memories_briefing", detail: "128 / 150 tok · 1-hop cue", status: "Allowed", blocked: false),
        AuditLogRow(time: "17:29:18", harness: "Claude Code", tool: "memories_search", detail: "G004 · 3.1 ms · 0 truncated", status: "Allowed", blocked: false),
        AuditLogRow(time: "17:25:42", harness: "Codex CLI", tool: "memories_synapse", detail: "Ring 0 episode egress attempt", status: "E_RING_VIOLATION", blocked: true),
        AuditLogRow(time: "17:21:11", harness: "Antigravity", tool: "memories_route_explain", detail: ".env.production blocked L1", status: "E_SECRET_PATH_EXCLUDED", blocked: true),
        AuditLogRow(time: "17:16:03", harness: "Claude Code", tool: "memories_graduate", detail: "Drafted .rules/graduated-ferro-pubfn.md", status: "Allowed", blocked: false),
    ]

    // Pure-Ferro MVU core subprocess (`ferro-memories-core --stdio`)
    private var coreProcess: Process?
    private var coreStdin: FileHandle?
    var onTrayChanged: (() -> Void)?

    init() {
        let brainStore = BrainStore(persistenceURL: BrainStore.defaultPersistenceURL(), seedDemoData: true)
        self.store = brainStore
        self.activeLens = brainStore.activeLens
        self.activeEmbedderId = brainStore.activeEmbedderId
        let initialCtx = WorkingContext()
        let initialSearch = brainStore.search(query: "G004 plugger.lock digest mismatch", context: initialCtx, lens: brainStore.activeLens, budgetTokens: 600)
        self.searchResponse = initialSearch
        self.selectedHitId = initialSearch.hits.first?.id
        self.selectedOverviewAtomId = brainStore.atoms.first?.id
        self.selectedAirlockHash = brainStore.airlockQueue.first?.atomHash
        self.simulatorTrace = brainStore.router.routeExplain(path: "/Users/ryan/GitHub/helms-ai/ferro-memories/src/core/router.ferro")
        if let codex = detectedHarnesses.first(where: { $0.id == "codex" }) {
            self.selectedHarnessId = codex.id
        } else if let first = detectedHarnesses.first {
            self.selectedHarnessId = first.id
        }
        launchCoreBridge()
    }

    var atoms: [MemoryAtom] { store.atoms }
    var status: BrainStatusSnapshot { store.statusSnapshot() }
    var airlockQueue: [SynapseEnvelope] { store.airlockQueue }
    var primingCue: PrimingCue { store.buildPrimingCue(context: workingContext, budgetTokens: 150) }

    var visibleOverviewAtoms: [MemoryAtom] {
        let visible = atoms.filter {
            MemoryRouter.isAtomVisible($0, lens: activeLens, activeVault: activeLens == .isolated ? "isolated-client" : "helms-ai", activeRepo: workingContext.repoSlug)
        }
        if overviewKindFilter == "All" { return visible }
        if overviewKindFilter == "Drifted" { return visible.filter { $0.freshness == .drifted || $0.freshness == .orphaned } }
        return visible.filter { $0.kind.rawValue == overviewKindFilter }
    }

    func selectPillar(_ pillar: AppPillar) {
        activePillar = pillar
        sendCoreCommand(["op": "nav", "screen": pillar.rawValue])
    }

    func selectTheme(_ themeId: String) {
        theme = UiThemeStyle(from: .resolve(themeId))
        sendCoreCommand(["op": "theme", "theme_id": themeId])
    }

    func selectLens(_ lens: ContextLens) {
        activeLens = lens
        store.activeLens = lens
        runSearch()
        sendCoreCommand(["op": "lens", "lens": lens.rawValue])
        onTrayChanged?()
    }

    func runSearch() {
        let vault = activeLens == .isolated ? "isolated-client" : "helms-ai"
        searchResponse = store.search(
            query: searchQuery,
            context: workingContext,
            lens: activeLens,
            activeVault: vault,
            budgetTokens: Int(budgetTokensDouble)
        )
        selectedHitId = searchResponse.hits.first?.id
    }

    func applySearchPreset(query: String, lens: ContextLens? = nil) {
        if let lens { selectLens(lens) }
        searchQuery = query
        runSearch()
    }

    func submitRememberAtom() {
        guard !rememberTitle.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let atom = MemoryAtom(
            kind: rememberKind,
            title: rememberTitle.trimmingCharacters(in: .whitespaces),
            summary: rememberSummary.isEmpty ? rememberTitle : rememberSummary,
            body: rememberSummary.isEmpty ? rememberTitle : rememberSummary,
            vaultId: rememberVault,
            ring: rememberRing,
            harnessId: "desktop",
            repoSlug: workingContext.repoSlug,
            validAsOfCommit: "8233b1b",
            citedPaths: rememberPath.isEmpty ? [] : [rememberPath],
            errorSig: rememberErrorSig
        )
        do {
            let stored = try store.remember(atom)
            selectedOverviewAtomId = stored.id
            rememberTitle = ""
            rememberSummary = ""
            rememberErrorSig = ""
            showRememberSheet = false
            statusBanner = "Stored \(stored.kind.rawValue) (\(stored.id))"
            recordAudit(harness: "Desktop UI", tool: "memories_remember", detail: stored.title, status: "Allowed", blocked: false)
            runSearch()
            onTrayChanged?()
        } catch let err as GuardedPipelineError {
            statusBanner = err.code
            recordAudit(harness: "Desktop UI", tool: "memories_remember", detail: err.localizedDescription, status: err.code, blocked: true)
        } catch {
            statusBanner = error.localizedDescription
        }
    }

    func simulateFileDrift() {
        store.evaluateGitFreshness(headCommit: "ff90c21", modifiedPaths: ["src/core/version.ferro"], deletedPaths: [])
        statusBanner = "Git drift evaluated: src/core/version.ferro marked drifted(1)"
        runSearch()
    }

    func copyPrimingCueToClipboard() {
        let cue = primingCue
        let text = "[ferro-memories priming · repo=\(cue.repoSlug) · \(cue.usedTokens)/150 tok]\n" + cue.cards.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        statusBanner = "Copied \(cue.usedTokens)-token priming cue"
    }

    func simulateNoisySessionTrap1() {
        let noisy = (0..<400).map { "stdout[\($0)]: noisy compiler chunk padding" }.joined(separator: "\n")
        let turns = [
            EpisodicTurn(id: "sim_r1", harnessId: "codex", repoSlug: workingContext.repoSlug, title: "retry 1 G004", rawOutput: noisy, verifiedFix: false, errorSig: "G004", citedPath: "plugger.lock"),
            EpisodicTurn(id: "sim_r2", harnessId: "codex", repoSlug: workingContext.repoSlug, title: "retry 2 G004", rawOutput: noisy, verifiedFix: false, errorSig: "G004", citedPath: "plugger.lock"),
            EpisodicTurn(id: "sim_r3", harnessId: "codex", repoSlug: workingContext.repoSlug, title: "retry 3 G004", rawOutput: noisy, verifiedFix: false, errorSig: "G004", citedPath: "plugger.lock"),
            EpisodicTurn(id: "sim_r4", harnessId: "codex", repoSlug: workingContext.repoSlug, title: "retry 4 G004", rawOutput: noisy, verifiedFix: false, errorSig: "G004", citedPath: "plugger.lock"),
            EpisodicTurn(id: "sim_fix", harnessId: "codex", repoSlug: workingContext.repoSlug, title: "Verified fix: allowlist -framework linker flags in plugger.lock", rawOutput: "Verified fix passed G004 governance check cleanly.", verifiedFix: true, errorSig: "G004", citedPath: "plugger.lock"),
        ]
        let rep = store.ingestSession(turns)
        noiseStrippedTotal += rep.noiseLinesStripped
        jsonlFeed.insert(
            JsonlIngestRow(
                time: Self.clockLabel(),
                harness: "Codex CLI",
                title: "Stripped \(rep.noiseLinesStripped) lines & folded \(rep.duplicatesFolded) retries -> 1 FixPlaybook",
                cursorPath: "~/.codex/sessions/live-sim.jsonl @ +24,108 B",
                outcome: "Trap 1 Pass",
                latencyMs: max(1, Int(rep.durationMs)),
                isWarning: false
            ),
            at: 0
        )
        statusBanner = "Trap 1: \(rep.noiseLinesStripped) noise lines folded -> \(rep.atomsPromoted) FixPlaybook"
        runSearch()
    }

    func triggerRemSleep() {
        lastSleepReport = store.runRemSleep(elapsedDays: 30)
        if selectedAirlockHash == nil { selectedAirlockHash = airlockQueue.first?.atomHash }
        statusBanner = "REM Sleep finished in \(String(format: "%.1f", lastSleepReport?.durationMs ?? 0)) ms"
        recordAudit(harness: "Desktop UI", tool: "memories_sleep", detail: "Deduped & staged Ring 2 candidates", status: "Allowed", blocked: false)
        sendCoreCommand(["op": "action", "id": "run_sleep"])
        onTrayChanged?()
    }

    func testRing0EgressBlock() {
        let ep = MemoryAtom(id: "r0_live_test", kind: .openThread, title: "Raw Ring 0 local episode", summary: "Unreviewed terminal turn", vaultId: "personal", ring: .ring0Subconscious)
        do {
            _ = try SynapseAirlock.prepareEnvelope(atom: ep, channel: "helms-ai/ferro-memories")
            ring0TestFeedback = "Unexpected allow"
        } catch let err as GuardedPipelineError {
            ring0TestFeedback = "BLOCKED (\(err.code)): \(err.localizedDescription)"
            recordAudit(harness: "Airlock Test", tool: "memories_synapse", detail: "Ring 0 episode egress denied", status: err.code, blocked: true)
        } catch {
            ring0TestFeedback = error.localizedDescription
        }
    }

    func approveAirlockItem(_ hash: String) {
        _ = store.approveAirlock(atomHash: hash)
        statusBanner = "Approved Synapse atom \(hash)"
        recordAudit(harness: "Desktop UI", tool: "memories_synapse", detail: "Approved \(hash) for Ring 2", status: "Allowed", blocked: false)
        onTrayChanged?()
    }

    func approveAllAirlock() {
        for item in airlockQueue where !item.approved {
            _ = store.approveAirlock(atomHash: item.atomHash)
        }
        statusBanner = "Approved all staged Ring 2 Synapse atoms"
        sendCoreCommand(["op": "action", "id": "approve_airlock"])
        onTrayChanged?()
    }

    func rejectAirlockItem(_ hash: String) {
        store.rejectAirlock(atomHash: hash)
        if selectedAirlockHash == hash { selectedAirlockHash = airlockQueue.first?.atomHash }
        statusBanner = "Dropped atom from Outbound Airlock"
        onTrayChanged?()
    }

    func togglePin(_ atomId: String) {
        if let existing = atoms.first(where: { $0.id == atomId }) {
            _ = store.pin(id: atomId, pinned: !existing.pinned)
            runSearch()
        }
    }

    func graduateAtom(_ atomId: String) {
        if let md = store.graduateToRulebookMarkdown(atomId: atomId) {
            graduatedPreview = md
            statusBanner = "Drafted canonical .rules/ rule for \(atomId)"
            recordAudit(harness: "Desktop UI", tool: "memories_graduate", detail: "Drafted .rules/graduated-\(atomId).md", status: "Allowed", blocked: false)
        }
    }

    func runSimulator() {
        simulatorTrace = store.router.routeExplain(path: simulatorPath, gitOrg: simulatorOrg, branch: workingContext.branch, harness: "claude")
    }

    func addCustomRouteRule() {
        guard !newRulePath.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let rule = RouteRule(
            id: "rule_custom_\(Int.random(in: 100...999))",
            pathContains: newRulePath,
            vaultId: newRuleIsolated ? "isolated-\(newRuleVault)" : newRuleVault,
            ring: newRuleIsolated ? .ring0Subconscious : newRuleRing,
            retentionTtlDays: 60,
            airlockMode: newRuleIsolated ? .localOnly : .dailyReview,
            isolated: newRuleIsolated
        )
        store.addRouteRule(rule)
        showNewRuleForm = false
        runSimulator()
        statusBanner = "Added routing rule \(rule.id)"
    }

    func selectEmbedder(_ id: String) {
        activeEmbedderId = id
        store.activeEmbedderId = id
        sendCoreCommand(["op": "select", "id": "embedder", "value": id])
    }

    func rescanHarnesses() {
        detectedHarnesses = SmartAutoDetect.detectHarnesses()
        embedders = SmartAutoDetect.detectEmbedders()
        statusBanner = "Scanned \(detectedHarnesses.count) harnesses & \(embedders.count) embedder tiers"
    }

    func installSelectedHarness() {
        if let idx = detectedHarnesses.firstIndex(where: { $0.id == selectedHarnessId }) {
            detectedHarnesses[idx].installed = true
            statusBanner = "Wired \(detectedHarnesses[idx].displayName) (MCP/Skill/Hook)"
        }
    }

    func generatePairingInvite() {
        let token = UUID().uuidString.prefix(12).lowercased()
        pairingInviteToken = "ferro-synapse://pair?ring=2&ttl=15m&token=\(token)"
        statusBanner = "Generated 15-minute signed Ring 2 peer invite"
    }

    func togglePillarPinned(_ pillar: AppPillar) {
        guard pillar != .overview && pillar != .settings else { return }
        if pinnedPillars.contains(pillar) {
            pinnedPillars.remove(pillar)
            if activePillar == pillar { activePillar = .overview }
        } else {
            pinnedPillars.insert(pillar)
        }
    }

    func runAll5TrapSelfCheck() {
        let envBlocked = store.router.routeExplain(path: "/repo/.env.production").blocked
        let isoHidden = store.search(query: "XENON_ISOLATED_9942", lens: .auto).hits.isEmpty
        let primeOk = primingCue.usedTokens <= 150
        let budgetOk = searchResponse.usedTokens <= searchResponse.budgetTokens && searchResponse.truncatedCards == 0
        let r0Blocked: Bool
        do {
            _ = try SynapseAirlock.prepareEnvelope(
                atom: MemoryAtom(id: "chk", kind: .openThread, title: "r0", summary: "r0", ring: .ring0Subconscious),
                channel: "chk"
            )
            r0Blocked = false
        } catch {
            r0Blocked = true
        }
        let allPass = envBlocked && isoHidden && primeOk && budgetOk && r0Blocked
        gateVerificationSummary = allPass
            ? "5/5 Traps Verified: SecurityFloor ✓ · IsolatedVault ✓ · Priming \(primingCue.usedTokens)/150 ✓ · WholeCards ✓ · E_RING_VIOLATION ✓"
            : "Gate verification detected a warning"
        recordAudit(harness: "Self-Check", tool: "verify_5_traps", detail: gateVerificationSummary, status: allPass ? "PASS" : "WARN", blocked: !allPass)
    }

    func copyHelpLlms() {
        let text = """
        ferro-memories v\(FerroMemoriesConstants.version) (1:1 CLI == stdio MCP · 20 verbs)
        Core: status | sync | watch | briefing (<=150 tok)
        Recall: search (--budget-tokens 600) | get | why | fix
        Write: remember | supersede | pin | forget | graduate
        Mesh: route-explain | sleep | synapse | tui | mcp
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        statusBanner = "Copied help --llms cheat sheet"
    }

    // MARK: - Rich 24-Node 3D Developer Knowledge Graph Projection & Search

    func resetCameraForTopology(_ topology: GraphTopologyMode) {
        graphAutoOrbit = false
        switch topology {
        case .neuralSphere:
            graphYaw = -0.38; graphPitch = 0.28; graphZoom = 1.04
        case .fourStrata:
            graphYaw = -0.46; graphPitch = 0.34; graphZoom = 1.02
        case .gitTimeline:
            graphYaw = -0.22; graphPitch = 0.20; graphZoom = 1.04
        case .vaultIslands:
            graphYaw = -0.22; graphPitch = 0.22; graphZoom = 1.02
        }
    }

    func positionForNode(_ node: KnowledgeGraphNode, topology: GraphTopologyMode) -> Vec3D {
        switch topology {
        case .neuralSphere:
            return node.spherePos
        case .fourStrata:
            let yPlane: Double
            switch node.stratumLayer {
            case 3: yPlane = -0.58
            case 2: yPlane = -0.18
            case 1: yPlane = 0.22
            default: yPlane = 0.58
            }
            return Vec3D(x: node.spherePos.x * 1.05, y: yPlane, z: node.spherePos.z * 1.05)
        case .gitTimeline:
            // Stratified 3D Git-Blame Archaeology along X = commitOrder (-0.90 .. +0.90)
            let x = node.commitOrder * 0.90
            switch node.category {
            case .commit:
                return Vec3D(x: x, y: 0.0, z: 0.0)
            case .atom:
                return Vec3D(x: x, y: -0.38 + node.spherePos.y * 0.24, z: node.spherePos.z * 0.48)
            case .file:
                return Vec3D(x: x, y: 0.30 + node.spherePos.y * 0.16, z: 0.18 + node.spherePos.z * 0.34)
            case .errorSig:
                return Vec3D(x: x, y: 0.62 + node.spherePos.x * 0.10, z: -0.22 + node.spherePos.z * 0.32)
            case .harness, .peer, .rule:
                return Vec3D(x: x, y: -0.66 + node.spherePos.x * 0.08, z: node.spherePos.z * 0.42)
            }
        case .vaultIslands:
            // Separate 3D spatial security compartments: helms-ai (left), personal (upper center), isolated-client (right behind crimson wall)
            if MemoryRouter.isIsolatedVault(node.vaultId) {
                let yOffset = node.category == .atom ? -0.18 : 0.24
                return Vec3D(x: 0.80 + node.spherePos.x * 0.10, y: yOffset, z: node.spherePos.z * 0.28)
            }
            if node.vaultId == "personal" {
                return Vec3D(x: 0.06 + node.spherePos.x * 0.26, y: -0.48 + node.spherePos.y * 0.20, z: node.spherePos.z * 0.34)
            }
            return Vec3D(x: -0.52 + node.spherePos.x * 0.46, y: 0.14 + node.spherePos.y * 0.48, z: node.spherePos.z * 0.48)
        }
    }

    func buildKnowledgeGraph() -> (nodes: [KnowledgeGraphNode], edges: [KnowledgeGraphEdge]) {
        var nodes: [KnowledgeGraphNode] = [
            // Core Neocortex Atoms (9 rich developer memories)
            KnowledgeGraphNode(id: "atom_g004_sha256", shortLabel: "FixPlaybook: G004", title: "Recompute FIPS 180-4 SHA-256 digests in plugger.lock on provider edits", subtitle: "blake3:9d4f7a18 · Ring 2 · pinned · 19 recalls", body: "Resolves G004 lockfile governance verification failure across macOS, Linux, and Windows targets without loosening link_flags allowlists.", category: .atom, atomKind: .fixPlaybook, atomId: "atom_g004_sha256", vaultId: "helms-ai", ring: 2, stratumLayer: 3, commitOrder: 0.35, freshness: "fresh", weight: 0.94, tokenCost: 76, spherePos: Vec3D(x: 0.0, y: 0.0, z: 0.08)),
            KnowledgeGraphNode(id: "atom_ferro_pubfn", shortLabel: "Gotcha: pub fn -> str", title: "Export cross-namespace string constants as pub fn in Ferro v0.2.0", subtitle: "blake3:f665744b · Ring 2 · corroborated(3)", body: "Avoids self-host add %Buf 0, 0 codegen pitfall when sharing version or contract IDs across namespaces.", category: .atom, atomKind: .gotcha, atomId: "atom_ferro_pubfn", vaultId: "helms-ai", ring: 2, stratumLayer: 2, commitOrder: 0.20, freshness: "fresh", weight: 0.91, tokenCost: 65, spherePos: Vec3D(x: -0.46, y: 0.36, z: 0.28)),
            KnowledgeGraphNode(id: "atom_synapse_novec", shortLabel: "Arch: Merkle-DAG Sync", title: "Sync signed Merkle-DAG atoms across Synapse, never raw embedding vectors", subtitle: "blake3:22aa54bb · Ring 2 · codeowners", body: "Prevents embedding-inversion leaks and allows each node to embed locally using Apple NaturalLanguage, CoreML, or Ollama.", category: .atom, atomKind: .architecture, atomId: "atom_synapse_novec", vaultId: "helms-ai", ring: 2, stratumLayer: 2, commitOrder: 0.45, freshness: "fresh", weight: 0.89, tokenCost: 73, spherePos: Vec3D(x: 0.46, y: -0.28, z: 0.32)),
            KnowledgeGraphNode(id: "atom_legacy_v01", shortLabel: "Superseded: v0.1 Blobs", title: "Legacy vector blob replication replaced by signed Merkle-DAG", subtitle: "blake3:1100fa89 · drifted(2) · superseded", body: "Deprecated v0.1 approach; 2 cited files modified since commit 4a91c02 and superseded by atom_synapse_novec.", category: .atom, atomKind: .architecture, atomId: "atom_legacy_v01", vaultId: "helms-ai", ring: 2, stratumLayer: 2, commitOrder: -0.82, freshness: "drifted(2)", weight: 0.34, tokenCost: 62, spherePos: Vec3D(x: 0.64, y: 0.34, z: -0.34)),
            KnowledgeGraphNode(id: "atom_mcp_boundary", shortLabel: "Decision: 1:1 CLI/MCP", title: "Keep MCP server strictly on stdio JSON-RPC 2.0 -> CLI dispatcher boundary", subtitle: "blake3:32ffd26d · Ring 2 · self", body: "Guarantees 1:1 GUI == CLI == MCP parity and enforces GuardedPipeline fail-closed rules in one process.", category: .atom, atomKind: .decision, atomId: "atom_mcp_boundary", vaultId: "helms-ai", ring: 2, stratumLayer: 3, commitOrder: 0.55, freshness: "fresh", weight: 0.88, tokenCost: 74, spherePos: Vec3D(x: 0.04, y: -0.54, z: 0.24)),
            KnowledgeGraphNode(id: "atom_termset_index", shortLabel: "FixPlaybook: O(1) Index", title: "Pre-tokenize code terms into O(1) Set index for < 10 ms Swift retrieval", subtitle: "blake3:81e0c4d2 · Ring 2 · 7 recalls", body: "Replaces per-query ICU String.contains scans with precomputed camelCase/snake_case term sets and 128-bit n-gram signatures.", category: .atom, atomKind: .fixPlaybook, atomId: "atom_termset_index", vaultId: "helms-ai", ring: 2, stratumLayer: 2, commitOrder: 0.78, freshness: "fresh", weight: 0.86, tokenCost: 84, spherePos: Vec3D(x: -0.34, y: -0.24, z: -0.46)),
            KnowledgeGraphNode(id: "atom_pref_tokens", shortLabel: "Pref: <=150 tok Prime", title: "Cap priming hooks at <= 150 tokens and search cards at 600 whole tokens", subtitle: "blake3:7c19e02a · Ring 1 · pinned", body: "Eliminates context-window tax using 2-step progressive disclosure (search compact cards -> get full body).", category: .atom, atomKind: .preference, atomId: "atom_pref_tokens", vaultId: "personal", ring: 1, stratumLayer: 3, commitOrder: 0.50, freshness: "fresh", weight: 0.92, tokenCost: 76, spherePos: Vec3D(x: -0.52, y: -0.44, z: 0.16)),
            KnowledgeGraphNode(id: "atom_open_winui", shortLabel: "OpenThread: Win/Linux", title: "Run native WinUI 3 & Wayland integration tests on target OS runners", subtitle: "blake3:4a99d10e · Ring 2 · aged", body: "Cross-compiled core objects and typed hosts are complete; schedule native Windows 11 and Linux Wayland runtime smoke tests.", category: .atom, atomKind: .openThread, atomId: "atom_open_winui", vaultId: "helms-ai", ring: 2, stratumLayer: 2, commitOrder: 0.92, freshness: "aged", weight: 0.72, tokenCost: 68, spherePos: Vec3D(x: 0.28, y: 0.56, z: -0.32)),
            KnowledgeGraphNode(id: "atom_iso_canary", shortLabel: "Isolated: XENON_9942", title: "Client NDA billing architecture codename XENON_ISOLATED_9942", subtitle: "vault:isolated-client · Ring 0 · Isolated", body: "Strictly confined Ring-0 client workspace note; zero edges cross the isolation firewall into Auto or Personal vaults.", category: .atom, atomKind: .decision, atomId: "atom_iso_canary", vaultId: "isolated-client", ring: 0, stratumLayer: 0, commitOrder: 0.10, freshness: "fresh", weight: 0.84, tokenCost: 58, spherePos: Vec3D(x: 0.82, y: -0.14, z: -0.22)),
            KnowledgeGraphNode(id: "ent_file_client_billing", shortLabel: "File: client-a/billing.ts", title: "client-a/billing.ts", subtitle: "Entity · Isolated Ring 0 File", body: "Isolated client repository file; connected only inside vault:isolated-client with zero cross-vault edges.", category: .file, atomKind: nil, atomId: nil, vaultId: "isolated-client", ring: 0, stratumLayer: 0, commitOrder: 0.12, freshness: "fresh", weight: 0.80, tokenCost: 30, spherePos: Vec3D(x: 0.84, y: 0.24, z: 0.18)),

            // Code & File Entities (5)
            KnowledgeGraphNode(id: "ent_file_lock", shortLabel: "File: plugger.lock", title: "plugger.lock", subtitle: "Entity · Compile-Time DI Manifest", body: "Zero-vtable plugger lockfile binding @ferro/theme@1 and src/core/*.ferro across macOS, Linux, and Windows.", category: .file, atomKind: nil, atomId: nil, vaultId: "helms-ai", ring: 2, stratumLayer: 1, commitOrder: 0.30, freshness: "fresh", weight: 0.95, tokenCost: 34, spherePos: Vec3D(x: -0.50, y: 0.02, z: 0.38)),
            KnowledgeGraphNode(id: "ent_file_router", shortLabel: "File: router.ferro", title: "src/core/router.ferro", subtitle: "Entity · 4-Layer EIP MemoryRouter", body: "Implements Hard Security Floor, .ferro-memories.toml, ordered User Rules, and Context Lens isolation.", category: .file, atomKind: nil, atomId: nil, vaultId: "helms-ai", ring: 2, stratumLayer: 1, commitOrder: 0.38, freshness: "fresh", weight: 0.90, tokenCost: 36, spherePos: Vec3D(x: -0.22, y: 0.24, z: -0.52)),
            KnowledgeGraphNode(id: "ent_file_synapse", shortLabel: "File: synapse.ferro", title: "src/core/synapse.ferro", subtitle: "Entity · Ring 0-3 Merkle-DAG", body: "Enforces E_RING_VIOLATION on Ring 0 egress, path generalization, and vector_bytes_omitted: true.", category: .file, atomKind: nil, atomId: nil, vaultId: "helms-ai", ring: 2, stratumLayer: 1, commitOrder: 0.42, freshness: "fresh", weight: 0.92, tokenCost: 38, spherePos: Vec3D(x: 0.56, y: 0.04, z: 0.14)),
            KnowledgeGraphNode(id: "ent_file_version", shortLabel: "File: version.ferro", title: "src/core/version.ferro", subtitle: "Entity · SemVer Lockstep", body: "Exports pub fn ferro_memories_version() -> str { \"0.1.0\" } and contract IDs cleanly across namespaces.", category: .file, atomKind: nil, atomId: nil, vaultId: "helms-ai", ring: 2, stratumLayer: 1, commitOrder: 0.15, freshness: "fresh", weight: 0.85, tokenCost: 32, spherePos: Vec3D(x: -0.74, y: 0.28, z: -0.10)),
            KnowledgeGraphNode(id: "ent_file_engine", shortLabel: "File: CognitiveEngine.swift", title: "Sources/FerroMemoriesKit/CognitiveEngine.swift", subtitle: "Entity · Swift 6 Hybrid Index", body: "O(1) pre-tokenized BM25F term-set index + 128-bit char 3-gram bitmask scorer running < 3 ms.", category: .file, atomKind: nil, atomId: nil, vaultId: "helms-ai", ring: 2, stratumLayer: 1, commitOrder: 0.76, freshness: "fresh", weight: 0.87, tokenCost: 38, spherePos: Vec3D(x: -0.58, y: -0.18, z: -0.44)),

            // Error Signatures (3)
            KnowledgeGraphNode(id: "ent_err_g004", shortLabel: "ErrorSig: G004", title: "Governance Rule G004", subtitle: "Entity · Lockfile SHA-256 Gate", body: "Triggered when plugger.lock SHA-256 digest drifts or an unallowlisted linker flag appears.", category: .errorSig, atomKind: nil, atomId: nil, vaultId: "helms-ai", ring: 2, stratumLayer: 1, commitOrder: 0.32, freshness: "fresh", weight: 0.92, tokenCost: 28, spherePos: Vec3D(x: -0.04, y: 0.52, z: 0.36)),
            KnowledgeGraphNode(id: "ent_err_ring0", shortLabel: "ErrorSig: E_RING_VIOLATION", title: "Hard Guard E_RING_VIOLATION", subtitle: "Entity · Ring-0 Sovereignty Error", body: "Fail-closed error emitted whenever a Ring-0 episode or local scratchpad attempts Synapse egress.", category: .errorSig, atomKind: nil, atomId: nil, vaultId: "helms-ai", ring: 0, stratumLayer: 0, commitOrder: 0.44, freshness: "fresh", weight: 0.95, tokenCost: 32, spherePos: Vec3D(x: 0.34, y: -0.06, z: 0.64)),
            KnowledgeGraphNode(id: "ent_err_buf", shortLabel: "ErrorSig: add %Buf 0,0", title: "Ferro v0.2.0 Cross-NS Const Pitfall", subtitle: "Entity · Compiler Diagnostic", body: "Resolved permanently by exporting string constants as pub fn name() -> str.", category: .errorSig, atomKind: nil, atomId: nil, vaultId: "helms-ai", ring: 2, stratumLayer: 1, commitOrder: 0.18, freshness: "fresh", weight: 0.80, tokenCost: 26, spherePos: Vec3D(x: -0.34, y: 0.66, z: -0.04)),

            // Git Commits (3)
            KnowledgeGraphNode(id: "ent_commit_old", shortLabel: "Commit: 4a91c02", title: "Git Commit 4a91c02 (Pre-Merkle)", subtitle: "Entity · Historical Anchor", body: "Legacy commit where raw float vector replication was prototyped and subsequently superseded.", category: .commit, atomKind: nil, atomId: nil, vaultId: "helms-ai", ring: 2, stratumLayer: 1, commitOrder: -0.84, freshness: "aged", weight: 0.45, tokenCost: 22, spherePos: Vec3D(x: 0.78, y: 0.50, z: -0.08)),
            KnowledgeGraphNode(id: "ent_commit_8233", shortLabel: "Commit: 8233b1b", title: "Git Commit 8233b1b (Phase 0/1 Core)", subtitle: "Entity · Active Anchor", body: "Canonical Git anchor for verified pure-Ferro core modules and 5-Trap TDD suite.", category: .commit, atomKind: nil, atomId: nil, vaultId: "helms-ai", ring: 2, stratumLayer: 1, commitOrder: 0.36, freshness: "fresh", weight: 0.90, tokenCost: 24, spherePos: Vec3D(x: 0.18, y: 0.24, z: -0.58)),
            KnowledgeGraphNode(id: "ent_commit_8543", shortLabel: "Commit: 8543346", title: "Git Commit 8543346 (SwiftUI M2)", subtitle: "Entity · Active Anchor", body: "Native SwiftUI 6 app, FerroMemoriesKit O(1) index, and 20-verb 1:1 CLI/MCP release.", category: .commit, atomKind: nil, atomId: nil, vaultId: "helms-ai", ring: 2, stratumLayer: 1, commitOrder: 0.80, freshness: "fresh", weight: 0.88, tokenCost: 24, spherePos: Vec3D(x: -0.10, y: -0.56, z: -0.44)),

            // Harnesses, Peer & Graduated Rule (4)
            KnowledgeGraphNode(id: "ent_harness_claude", shortLabel: "Harness: Claude Code", title: "Claude Code (~/.claude)", subtitle: "Entity · @ferro/harness-discovery@1", body: "Detected harness wired with stdio MCP, SKILL.md, and <=150-token priming hook.", category: .harness, atomKind: nil, atomId: nil, vaultId: "personal", ring: 1, stratumLayer: 0, commitOrder: 0.62, freshness: "fresh", weight: 0.86, tokenCost: 28, spherePos: Vec3D(x: -0.78, y: -0.48, z: 0.04)),
            KnowledgeGraphNode(id: "ent_harness_codex", shortLabel: "Harness: Codex CLI", title: "OpenAI Codex CLI (~/.codex)", subtitle: "Entity · @ferro/harness-discovery@1", body: "Detected harness ready for 1-click config.toml diff wiring and 150-token SessionStart priming.", category: .harness, atomKind: nil, atomId: nil, vaultId: "personal", ring: 1, stratumLayer: 0, commitOrder: 0.65, freshness: "fresh", weight: 0.82, tokenCost: 28, spherePos: Vec3D(x: -0.26, y: -0.76, z: 0.26)),
            KnowledgeGraphNode(id: "ent_peer_alex", shortLabel: "Peer: @alex-studio", title: "Peer Node @alex-studio", subtitle: "Entity · Ring 2 Codeowner", body: "Corroborated G004 fix and Merkle-DAG architecture over refs/ferro/memories.", category: .peer, atomKind: nil, atomId: nil, vaultId: "helms-ai", ring: 2, stratumLayer: 0, commitOrder: 0.52, freshness: "fresh", weight: 0.90, tokenCost: 26, spherePos: Vec3D(x: 0.78, y: -0.46, z: 0.22)),
            KnowledgeGraphNode(id: "ent_rule_core", shortLabel: "Rule: .rules/core.md", title: "Rulebook .rules/core.md", subtitle: "Entity · Graduated Rule", body: "Canonical Rulebook projection governing Helms-AI/ferro-memories across Claude, Codex, and Antigravity.", category: .rule, atomKind: nil, atomId: nil, vaultId: "helms-ai", ring: 2, stratumLayer: 0, commitOrder: 0.25, freshness: "fresh", weight: 0.98, tokenCost: 30, spherePos: Vec3D(x: -0.72, y: 0.62, z: 0.14)),
        ]

        let allEdges: [KnowledgeGraphEdge] = [
            KnowledgeGraphEdge(fromId: "atom_g004_sha256", toId: "ent_file_lock", relation: "applies_to"),
            KnowledgeGraphEdge(fromId: "atom_g004_sha256", toId: "ent_file_router", relation: "impacts"),
            KnowledgeGraphEdge(fromId: "atom_g004_sha256", toId: "ent_err_g004", relation: "resolves"),
            KnowledgeGraphEdge(fromId: "atom_g004_sha256", toId: "atom_ferro_pubfn", relation: "corroborates"),
            KnowledgeGraphEdge(fromId: "atom_g004_sha256", toId: "atom_synapse_novec", relation: "links"),
            KnowledgeGraphEdge(fromId: "atom_g004_sha256", toId: "atom_mcp_boundary", relation: "links"),
            KnowledgeGraphEdge(fromId: "atom_g004_sha256", toId: "ent_commit_8233", relation: "anchored_at"),
            KnowledgeGraphEdge(fromId: "atom_ferro_pubfn", toId: "ent_file_version", relation: "applies_to"),
            KnowledgeGraphEdge(fromId: "atom_ferro_pubfn", toId: "ent_err_buf", relation: "resolves"),
            KnowledgeGraphEdge(fromId: "atom_ferro_pubfn", toId: "ent_rule_core", relation: "graduated_to"),
            KnowledgeGraphEdge(fromId: "atom_synapse_novec", toId: "ent_file_synapse", relation: "applies_to"),
            KnowledgeGraphEdge(fromId: "atom_synapse_novec", toId: "ent_err_ring0", relation: "enforces"),
            KnowledgeGraphEdge(fromId: "atom_synapse_novec", toId: "atom_legacy_v01", relation: "supersedes"),
            KnowledgeGraphEdge(fromId: "atom_synapse_novec", toId: "ent_peer_alex", relation: "corroborated_by"),
            KnowledgeGraphEdge(fromId: "atom_legacy_v01", toId: "ent_file_synapse", relation: "drifted_on"),
            KnowledgeGraphEdge(fromId: "atom_legacy_v01", toId: "ent_commit_old", relation: "anchored_at"),
            KnowledgeGraphEdge(fromId: "atom_mcp_boundary", toId: "atom_pref_tokens", relation: "enforces"),
            KnowledgeGraphEdge(fromId: "atom_mcp_boundary", toId: "ent_commit_8543", relation: "anchored_at"),
            KnowledgeGraphEdge(fromId: "atom_mcp_boundary", toId: "ent_harness_codex", relation: "wires"),
            KnowledgeGraphEdge(fromId: "atom_pref_tokens", toId: "ent_harness_claude", relation: "primes"),
            KnowledgeGraphEdge(fromId: "atom_pref_tokens", toId: "ent_harness_codex", relation: "primes"),
            KnowledgeGraphEdge(fromId: "atom_termset_index", toId: "ent_file_engine", relation: "applies_to"),
            KnowledgeGraphEdge(fromId: "atom_termset_index", toId: "ent_commit_8543", relation: "anchored_at"),
            KnowledgeGraphEdge(fromId: "atom_termset_index", toId: "atom_g004_sha256", relation: "accelerates"),
            KnowledgeGraphEdge(fromId: "atom_open_winui", toId: "ent_commit_8543", relation: "tracks"),
            KnowledgeGraphEdge(fromId: "ent_file_lock", toId: "ent_err_g004", relation: "triggers"),
            KnowledgeGraphEdge(fromId: "atom_iso_canary", toId: "ent_file_client_billing", relation: "applies_to"),
        ]

        // Respect Context Lens for Isolated Vault unless in Vault Islands topology (where isolation wall is showcased)
        if activeLens != .isolated && graphTopology != .vaultIslands {
            nodes.removeAll { MemoryRouter.isIsolatedVault($0.vaultId) }
        }
        if graphFilter == "Atoms" {
            nodes = nodes.filter { $0.category == .atom }
        } else if graphFilter == "Code & Git" {
            nodes = nodes.filter { $0.category == .file || $0.category == .errorSig || $0.category == .commit || $0.id == selectedGraphNodeId }
        } else if graphFilter == "Drifted" {
            let keep: Set<String> = ["atom_legacy_v01", "atom_synapse_novec", "ent_file_synapse", "ent_commit_old", "atom_open_winui"]
            nodes = nodes.filter { keep.contains($0.id) }
        }

        let validIds = Set(nodes.map(\.id))
        let edges = allEdges.filter { validIds.contains($0.fromId) && validIds.contains($0.toId) }
        return (nodes, edges)
    }

    func matchingGraphNodes(nodes: [KnowledgeGraphNode]) -> [KnowledgeGraphNode] {
        let q = graphSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        let tokens = CodeTokenizer.tokenize(q)
        let aliases = tokens.compactMap { CodeTokenizer.expandAlias($0) }
        let allTerms = tokens + aliases
        return nodes.compactMap { node -> (KnowledgeGraphNode, Int)? in
            let hay = "\(node.shortLabel) \(node.title) \(node.subtitle) \(node.body) \(node.category.rawValue) \(node.vaultId) \(node.freshness)".lowercased()
            var score = 0
            for t in allTerms {
                if node.shortLabel.lowercased().contains(t) { score += 5 }
                if node.title.lowercased().contains(t) { score += 3 }
                if hay.contains(t) { score += 1 }
            }
            return score > 0 ? (node, score) : nil
        }
        .sorted { $0.1 > $1.1 }
        .map(\.0)
    }

    func shortestGraphPath(from startId: String, to goalId: String, edges: [KnowledgeGraphEdge]) -> [String] {
        guard !startId.isEmpty, !goalId.isEmpty, startId != goalId else { return [] }
        var adj: [String: [String]] = [:]
        for e in edges {
            adj[e.fromId, default: []].append(e.toId)
            adj[e.toId, default: []].append(e.fromId)
        }
        var queue: [[String]] = [[startId]]
        var visited: Set<String> = [startId]
        while !queue.isEmpty {
            let path = queue.removeFirst()
            guard let cur = path.last else { continue }
            for next in adj[cur] ?? [] {
                if next == goalId { return path + [next] }
                if visited.insert(next).inserted {
                    queue.append(path + [next])
                }
            }
        }
        return []
    }

    func focusCameraOnNode(_ node: KnowledgeGraphNode) {
        graphAutoOrbit = false
        selectedGraphNodeId = node.id
        let p = positionForNode(node, topology: graphTopology)
        // Rotate yaw & pitch smoothly so the target node rotates toward +Z (front of the 3D sphere)
        if abs(p.x) > 0.01 || abs(p.z) > 0.01 {
            graphYaw = -atan2(p.x, max(0.25, p.z + 0.55)) * 0.65
        }
        graphPitch = max(-0.75, min(0.75, p.y * 0.45))
    }

    func applyGraphSearch(_ query: String, autoFocus: Bool = true) {
        graphSearchQuery = query
        let graph = buildKnowledgeGraph()
        if autoFocus, let top = matchingGraphNodes(nodes: graph.nodes).first {
            focusCameraOnNode(top)
        }
    }

    func exportIlluminatedContextPack(nodes: [KnowledgeGraphNode], activeIds: Set<String>, budget: Int = 600) {
        let chosen = nodes.filter { activeIds.contains($0.id) }.sorted { $0.weight > $1.weight }
        var packed: [KnowledgeGraphNode] = []
        var used = 16
        for n in chosen {
            if used + n.tokenCost <= budget {
                used += n.tokenCost
                packed.append(n)
            }
        }
        let lines = packed.map { "- [\($0.category.rawValue) · \($0.freshness)] \($0.title): \($0.body)" }.joined(separator: "\n")
        let payload = "# FerroMemories 3D Subgraph Context Pack (\(packed.count) nodes · \(used)/\(budget) tok · 0 truncated)\n\(lines)"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(payload, forType: .string)
        graphContextPackNotice = "Copied \(packed.count)-node Context Pack (\(used)/\(budget) tok · 0 truncated)"
        statusBanner = graphContextPackNotice
        recordAudit(harness: "3D Graph", tool: "memories_briefing", detail: "Exported \(packed.count) connected nodes (\(used) tok)", status: "Allowed", blocked: false)
    }

    func activatedNodeIds(center: String, edges: [KnowledgeGraphEdge], depth: Int) -> Set<String> {
        guard depth > 0 else { return [center] }
        var visited: Set<String> = [center]
        var frontier: Set<String> = [center]
        for _ in 0..<depth {
            var next: Set<String> = []
            for e in edges {
                if frontier.contains(e.fromId) && !visited.contains(e.toId) { next.insert(e.toId) }
                if frontier.contains(e.toId) && !visited.contains(e.fromId) { next.insert(e.fromId) }
            }
            visited.formUnion(next)
            frontier = next
        }
        return visited
    }

    private func recordAudit(harness: String, tool: String, detail: String, status: String, blocked: Bool) {
        auditRows.insert(AuditLogRow(time: Self.clockLabel(), harness: harness, tool: tool, detail: detail, status: status, blocked: blocked), at: 0)
    }

    private static func clockLabel() -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: Date())
    }

    // MARK: - Pure-Ferro MVU Core Subprocess (`ferro-memories-core`)

    private func resolveCoreBinaryPath() -> String? {
        if let env = ProcessInfo.processInfo.environment["FERRO_MEMORIES_CORE_BIN"],
           FileManager.default.isExecutableFile(atPath: env) { return env }
        if let res = Bundle.main.resourceURL?.appendingPathComponent("ferro-memories-core").path,
           FileManager.default.isExecutableFile(atPath: res) { return res }
        let localBuild = "/Users/ryan/GitHub/helms-ai/ferro-memories/.build/ferro-memories-core"
        if FileManager.default.isExecutableFile(atPath: localBuild) { return localBuild }
        return nil
    }

    private func launchCoreBridge() {
        guard let binPath = resolveCoreBinaryPath() else { return }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binPath)
        proc.arguments = ["--stdio"]
        let inPipe = Pipe()
        let outPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            coreProcess = proc
            coreStdin = inPipe.fileHandleForWriting
            outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
                let audited = !text.contains("\"audit_ok\":false")
                Task { @MainActor [weak self] in self?.coreAuditOk = audited }
            }
        } catch {
            coreProcess = nil
        }
    }

    private func sendCoreCommand(_ dict: [String: String]) {
        guard let stdin = coreStdin,
              let data = try? JSONSerialization.data(withJSONObject: dict),
              var line = String(data: data, encoding: .utf8) else { return }
        line.append("\n")
        try? stdin.write(contentsOf: Data(line.utf8))
    }

    func shutdown() {
        sendCoreCommand(["op": "quit"])
        coreProcess?.terminate()
        coreProcess = nil
    }
}
