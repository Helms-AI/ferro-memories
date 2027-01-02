import AppKit
import FerroMemoriesKit
import Foundation
import Observation

public enum OverviewTab: String, CaseIterable, Identifiable, Sendable {
    case assistant = "Assistant"
    case memories = "Memories"
    case health = "Health & Priming"

    public var id: String { rawValue }
}

public enum ActivitySleepTab: String, CaseIterable, Identifiable, Sendable {
    case engineHygiene = "Engine & Hygiene"
    case remPolicy = "REM & Policy"
    case liveStream = "Live Stream"

    public var id: String { rawValue }
}

public enum SynapseTab: String, CaseIterable, Identifiable, Sendable {
    case airlockTrust = "Airlock & Trust"
    case peersTransports = "Peers & Transports"

    public var id: String { rawValue }
}

public enum VaultsTab: String, CaseIterable, Identifiable, Sendable {
    case rulesPolicy = "Rules & Policy"
    case simulator = "Rule Simulator"

    public var id: String { rawValue }
}

public enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    case workspace = "Appearance & Workspace"
    case cliMcp = "CLI & MCP"
    case auditLog = "Audit Log"

    public var id: String { rawValue }
}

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

    static func resolve(_ raw: String) -> AppPillar {
        if let exact = AppPillar(rawValue: raw) { return exact }
        switch raw.lowercased() {
        case "overview": return .overview
        case "graph": return .graph
        case "search": return .search
        case "activity", "sleep", "inbox", "activity_sleep": return .activitySleep
        case "synapse", "mesh": return .synapse
        case "vaults", "rules": return .vaults
        case "harnesses", "embedders": return .harnesses
        case "settings": return .settings
        default: return .overview
        }
    }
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
    let filePath: String?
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

enum HelpCatalog {
    static func helpLlmsString() -> String {
        """
        # ferro-memories v\(FerroMemoriesConstants.version) (1:1 GUI == CLI == stdio MCP)
        Contract: \(FerroMemoriesConstants.contractId) | Embedder: \(FerroMemoriesConstants.embedderContractId) | Synapse: \(FerroMemoriesConstants.synapseContractId)

        ## 2-Step Progressive Disclosure Rubric
        1. `ferro-memories briefing --repo <slug> --file <path> --budget-tokens 150` (<=150 tok priming)
        2. `ferro-memories search --query "<q>" --budget-tokens 600` (whole compact cards, 0 truncated)
        3. `ferro-memories get --id <atom_id>` (expand full body + Hebbian reinforce)

        ## All 23 Verbs (1:1 MCP tool = `memories_<verb>`)
        Read:   status | briefing | search | get | why | fix | route-explain | help --json | help --llms
        Write:  sync | watch | remember | supersede | pin | forget | graduate | sleep
        Adapt:  tune | hygiene | feedback
        Mesh:   synapse (status|airlock|stage|approve|reject|pair|peers|push|pull|ask|transports)
        Modes:  tui | mcp

        ## Hard Safety Invariants
        - GuardedPipeline redacts AWS/GitHub/API/JWT/PEM secrets fail-closed before disk/index/wire.
        - Isolated vaults never appear in `auto` or `personal` lenses.
        - Ring 0 episodes NEVER leave local node (`E_RING_VIOLATION`); Synapse syncs signed atoms only (0 raw vectors).
        """
    }
}

@Observable
@MainActor
final class FerroMemoriesAppModel {
    let store: BrainStore
    let preferencesStore: PreferencesStore
    let auditLogStore: AuditLogStore
    let keychainStore = KeychainSecretStore()
    let repoRootURL: URL?

    // Live background services & Darwin notification tokens
    private let watcher: HarnessDirectoryWatcher
    private let sleepScheduler = RemSleepScheduler()
    private var sleepTask: Task<Void, Never>?
    private var watcherStartTask: Task<Void, Never>?
    private var dbReloadTask: Task<Void, Never>?
    private var auditReloadTask: Task<Void, Never>?
    private var dbChangeToken: DarwinNotificationToken?
    private var prefsChangeToken: DarwinNotificationToken?
    private var auditChangeToken: DarwinNotificationToken?
    private var servicesStarted = false
    private var applyingRemotePrefs = false

    // Version & revision counters so SwiftUI views react to live DB reloads
    var dataRevision: Int = 0
    var isSyncing: Bool = false
    var isProbingRuntimes: Bool = false
    var isDownloadingModel: Bool = false
    var isSyncingSynapse: Bool = false

    // Navigation, Theme & Workspace Customization
    var activePillar: AppPillar = .overview
    var defaultLanding: AppPillar = .overview {
        didSet { persistPreferencesIfReady() }
    }
    var pinnedPillars: Set<AppPillar> = Set(AppPillar.allCases)
    var trayOnlyMode: Bool = false {
        didSet { persistPreferencesIfReady() }
    }
    var theme: UiThemeStyle = UiThemeStyle(from: .resolve("ferro"))
    var coreAuditOk: Bool = true
    var statusBanner: String = ""

    // Overview + Remember / Edit / Supersede / Forget Atom CRUD
    var overviewTab: OverviewTab = .assistant
    var activitySleepTab: ActivitySleepTab = .engineHygiene
    var synapseTab: SynapseTab = .airlockTrust
    var vaultsTab: VaultsTab = .rulesPolicy
    var settingsTab: SettingsTab = .workspace
    var memoriesPage: Int = 0
    var overviewKindFilter: String = "All" {
        didSet {
            if memoriesPage != 0 { memoriesPage = 0 }
        }
    }
    var selectedOverviewAtomId: String?
    var showRememberSheet: Bool = false
    var rememberTitle: String = ""
    var rememberSummary: String = ""
    var rememberKind: AtomKind = .fixPlaybook
    var rememberVault: String = "helms-ai"
    var rememberRing: TrustRing = .ring2Team
    var rememberPath: String = ""
    var rememberErrorSig: String = ""

    // Edit Atom State
    var editingAtomId: String?
    var editTitle: String = ""
    var editSummary: String = ""
    var editBody: String = ""
    var editKind: AtomKind = .fixPlaybook
    var editRing: TrustRing = .ring2Team
    var editVault: String = "helms-ai"
    var editCitedPathsText: String = ""
    var editErrorSig: String = ""

    // Supersede Atom State
    var supersedingAtomId: String?
    var supersedeTitle: String = ""
    var supersedeSummary: String = ""
    var supersedeKind: AtomKind = .architecture

    // Forget Confirmation State
    var pendingForgetAtomId: String?

    // Rulebook Graduation Confirmation State
    var graduateResultSummary: String = ""
    var graduatePreviewAtomId: String?

    // Interactive 3D Knowledge Graph Explorer
    var selectedGraphNodeId: String = ""
    var graphSearchQuery: String = ""
    var graphTopology: GraphTopologyMode = .neuralSphere
    var graphHopDepth: Int = 1
    var graphFilter: String = "All"
    var graphPathTargetId: String = ""
    var graphYaw: Double = -0.38
    var graphPitch: Double = 0.28
    var graphZoom: Double = 1.04
    var graphAutoOrbit: Bool = false
    var graphBlastRadiusMode: Bool = false
    var graphContextPackNotice: String = ""

    // Working Context & Search Debugger
    var workingContext: WorkingContext
    var activeLens: ContextLens = .auto
    var searchQuery: String = ""
    var budgetTokensDouble: Double = 600
    var searchResponse: SearchResponse
    var selectedHitId: String?
    var searchInspectorTab: String = "Breakdown"

    // Activity & REM Sleep (Live from SQLite `ingest_events`)
    var sleepSchedule: String = "Idle on AC (Recommended)" {
        didSet { persistPreferencesIfReady() }
    }
    var selectedSleepLlmId: String = "apple-foundation-models" {
        didSet { persistPreferencesIfReady() }
    }
    var autoPruneEnabled: Bool = true {
        didSet { persistPreferencesIfReady() }
    }
    var stageAirlockEnabled: Bool = true {
        didSet { persistPreferencesIfReady() }
    }
    var lastSleepReport: SleepReport?
    var liveIngestEvents: [IngestEvent] = []
    var powerState: PowerAndIdleState = SystemPowerMonitor.currentState()

    // Adaptive Engine & Memory Hygiene (Pillar A–D)
    var hygieneReport: HygieneAuditReport
    var quarantinedAtoms: [QuarantinedAtomRecord] = []
    var adaptiveTelemetry: AdaptiveTelemetrySummary = AdaptiveTelemetrySummary()
    var activePolicyRevision: PolicyRevisionRecord?
    var policyHistory: [PolicyRevisionRecord] = []
    var lastTuningEvaluation: AdaptiveTuningEvaluation?

    // Front-and-Center Streaming Intelligence Console & Filtered Live Hippocampus
    var consoleMessages: [IntelligenceConsoleMessage] = []
    var consoleInput: String = ""
    var isConsoleStreaming: Bool = false
    var consoleAutoScrollTick: Int = 0
    var hippocampusFilter: HippocampusFilterMode = .importantOnly
    private var knownAtomIds: Set<String> = []
    private var knownIngestIds: Set<String> = []
    private var knownQuarantineCount: Int = 0
    private var knownPolicyRevision: Int = 0
    private var consoleStreamTask: Task<Void, Never>?

    // Synapse Mesh, Pairing QR & 5 Transports
    var selectedAirlockHash: String?
    var pairingInviteToken: String = ""
    var pairingQrImage: NSImage?
    var showAcceptInviteSheet: Bool = false
    var acceptInviteInput: String = ""
    var pairingStatusMessage: String = ""
    var ring0TestFeedback: String = ""
    var enabledTransports: Set<SynapseTransportKind> = [.gitRef] {
        didSet { persistPreferencesIfReady() }
    }
    var transportHealth: [SynapseTransportKind: TransportHealthStatus] = [:]
    var synapseSyncFeedback: String = ""
    var storedPeers: [StoredPeerRecord] = []

    // Vaults & Rule Simulator + Layer 3 Rule CRUD + Layer 2 Disk Readout
    var simulatorPath: String = ""
    var simulatorOrg: String = ""
    var simulatorTrace: RouteTrace
    var repoPolicyFile: RepoPolicyFile?
    var showNewRuleForm: Bool = false
    var editingRuleId: String?
    var newRulePath: String = ""
    var newRuleGlob: String = ""
    var newRuleVault: String = "personal"
    var newRuleRing: TrustRing = .ring1Personal
    var newRuleIsolated: Bool = false

    // Harnesses, Smart Auto-Detect Embedders, CoreML & Keychain BYO Keys
    var detectedHarnesses: [DetectedHarnessItem] = SmartAutoDetect.detectHarnesses()
    var selectedHarnessId: String = ""
    var harnessInstallMcp: Bool = true
    var harnessInstallSkill: Bool = true
    var harnessInstallHook: Bool = true
    var harnessBackups: [URL] = []
    var harnessStatusMessage: String = ""
    var embedders: [EmbedderOption] = SmartAutoDetect.detectEmbedders()
    var sleepLlms: [SleepLlmOption] = SmartAutoDetect.detectSleepLlms()
    var activeEmbedderId: String
    var selectedCoreMlModel: String = "bge-small-en-v1.5" {
        didSet { persistPreferencesIfReady() }
    }
    var coreMlStatusText: String = ""
    var showByoKeySheet: Bool = false
    var selectedByoVendor: ByoApiVendor = .openAI
    var byoKeyDraft: String = ""
    var byoKeyStatusMessage: String = ""

    // Settings, Plugin Manifest Lockstep, CLI/MCP Help & Live Audit Log
    var graduatedPreview: String = ""
    var cliViewTab: String = "help --llms"
    var gateVerificationSummary: String = ""
    var liveAuditEvents: [AuditEvent] = []
    var pluginLockstepLabel: String = "Standalone build"
    var cachedHelpLlms: String = HelpCatalog.helpLlmsString()

    // Pure-Ferro MVU core subprocess (`ferro-memories-core --stdio`)
    private var coreProcess: Process?
    private var coreStdin: FileHandle?
    var onTrayChanged: (() -> Void)?

    init() {
        let resolvedRepo = Self.detectRepoRoot()
        self.repoRootURL = resolvedRepo

        let prefsStore = PreferencesStore()
        self.preferencesStore = prefsStore
        let prefs = prefsStore.current

        let brainStore = BrainStore(persistenceURL: BrainStore.defaultPersistenceURL(), seedDemoData: false)
        self.store = brainStore
        self.auditLogStore = AuditLogStore()
        self.watcher = HarnessDirectoryWatcher(store: brainStore)

        // Apply persisted preferences
        let mappedThemeId = prefs.themeId == "system" ? "ferro" : prefs.themeId
        self.theme = UiThemeStyle(from: .resolve(mappedThemeId))
        let landingRaw = AppPillar.resolve(prefs.defaultLanding)
        let resolvedLanding = landingRaw.isCoreWorkspacePillar ? landingRaw : .overview
        self.defaultLanding = resolvedLanding
        self.activePillar = resolvedLanding

        var pinned = Set(prefs.pinnedPillars.map { AppPillar.resolve($0) })
        pinned.insert(.overview)
        pinned.insert(.settings)
        if pinned.count <= 2 {
            // Default fresh prefs include all core workspace pillars when empty/legacy
            pinned = Set(AppPillar.allCases)
        }
        self.pinnedPillars = pinned

        self.trayOnlyMode = prefs.trayOnlyMode
        self.sleepSchedule = prefs.sleepSchedule
        self.selectedSleepLlmId = prefs.selectedSleepLlmId
        self.autoPruneEnabled = prefs.autoPruneEnabled
        self.stageAirlockEnabled = prefs.stageAirlockEnabled
        let parsedTransports = Set(prefs.enabledTransports.compactMap { SynapseTransportKind(rawValue: $0) })
        self.enabledTransports = parsedTransports.isEmpty ? [.gitRef] : parsedTransports
        let coreMlModel = prefs.selectedCoreMlModel.components(separatedBy: " ").first ?? "bge-small-en-v1.5"
        self.selectedCoreMlModel = coreMlModel

        self.activeLens = prefs.activeLens
        brainStore.activeLens = prefs.activeLens
        self.activeEmbedderId = prefs.activeEmbedderId
        brainStore.activeEmbedderId = prefs.activeEmbedderId

        // Live working context & repo policy
        let liveCtx = GitFreshnessEngine.detectLiveWorkingContext(repoRoot: resolvedRepo)
        self.workingContext = liveCtx
        if let repo = resolvedRepo {
            let policyFile = TomlPolicyParser.loadRepoPolicy(from: repo)
            self.repoPolicyFile = policyFile
            let mergedRouter = MemoryRouter.loadWithRepoPolicy(repoRoot: repo, base: brainStore.router)
            if let firstPolicy = mergedRouter.repoPolicies.first {
                self.rememberVault = firstPolicy.defaultVault
            }
            let simPath = repo.appendingPathComponent(".ferro-memories.toml").path
            let simOrg = liveCtx.repoSlug.split(separator: "/").first.map(String.init) ?? ""
            self.simulatorPath = simPath
            self.simulatorOrg = simOrg
            self.simulatorTrace = mergedRouter.routeExplain(path: simPath, gitOrg: simOrg, branch: liveCtx.branch, harness: "desktop")
        } else {
            self.simulatorTrace = brainStore.router.routeExplain(path: "", gitOrg: "", branch: "", harness: "desktop")
        }

        // Initial live queries (zero seeded data!)
        let initialSearch = brainStore.search(query: "", context: liveCtx, lens: brainStore.activeLens, budgetTokens: 600)
        self.searchResponse = initialSearch
        self.selectedHitId = initialSearch.hits.first?.id
        self.selectedOverviewAtomId = brainStore.atoms.first?.id
        self.selectedAirlockHash = brainStore.airlockQueue.first?.atomHash
        self.liveIngestEvents = brainStore.ingestEvents(limit: 200)
        self.liveAuditEvents = Array(self.auditLogStore.tail(limit: 100).reversed())
        self.storedPeers = brainStore.peers()
        self.hygieneReport = brainStore.auditHygiene()
        self.quarantinedAtoms = brainStore.listQuarantinedAtoms(limit: 200)
        self.adaptiveTelemetry = AdaptiveEngineController.analyzeTelemetry(store: brainStore)
        self.activePolicyRevision = brainStore.activePolicyRevision()
        self.policyHistory = brainStore.policyRevisionHistory(limit: 20)
        self.knownAtomIds = Set(brainStore.atoms.map(\.id))
        self.knownIngestIds = Set(self.liveIngestEvents.map(\.id))
        self.knownQuarantineCount = self.quarantinedAtoms.count
        self.knownPolicyRevision = self.activePolicyRevision?.revision ?? 0
        self.consoleMessages = MemoryDialogueEngine.buildInitialBriefing(store: brainStore)

        self.coreMlStatusText = Self.describeCoreMlStatus(modelId: coreMlModel)
        self.pluginLockstepLabel = Self.detectPluginLockstepLabel(repoRoot: resolvedRepo)
        self.cachedHelpLlms = HelpCatalog.helpLlmsString()

        if let firstHarness = detectedHarnesses.first {
            self.selectedHarnessId = firstHarness.id
            self.refreshHarnessBackups()
        }

        launchCoreBridge()
        syncCoreState()
        sendCoreCommand(["op": "sys_controls", "os": "macos"])
        observeCrossProcessChanges()
    }

    // MARK: - Derived Live Properties

    var atoms: [MemoryAtom] {
        _ = dataRevision
        return store.atoms
    }

    var status: BrainStatusSnapshot {
        _ = dataRevision
        return store.statusSnapshot()
    }

    var airlockQueue: [SynapseEnvelope] {
        _ = dataRevision
        return store.airlockQueue
    }

    var primingCue: PrimingCue {
        _ = dataRevision
        var ctx = workingContext
        if ctx.repoSlug.isEmpty || ctx.repoSlug == "/" {
            let fallback = repoDisplayName
            if fallback != "No repo open" { ctx.repoSlug = fallback }
        }
        return store.buildPrimingCue(context: ctx, budgetTokens: 150)
    }

    var noiseStrippedTotal: Int {
        liveIngestEvents.reduce(0) { $0 + $1.noiseStripped }
    }

    var averageIngestLatencyMs: Double? {
        guard !liveIngestEvents.isEmpty else { return nil }
        let sample = liveIngestEvents.prefix(25).map(\.latencyMs).sorted()
        let mid = sample.count / 2
        if sample.count % 2 == 0 {
            return (sample[mid - 1] + sample[mid]) / 2.0
        }
        return sample[mid]
    }

    var repoDisplayName: String {
        let slug = workingContext.repoSlug.trimmingCharacters(in: .whitespacesAndNewlines)
        if !slug.isEmpty && slug != "/" { return slug }
        if let recentIngest = liveIngestEvents.first(where: { !$0.repoSlug.isEmpty && $0.repoSlug != "/" })?.repoSlug {
            return recentIngest
        }
        if let recentAtom = atoms.first(where: { !$0.repoSlug.isEmpty && $0.repoSlug != "/" })?.repoSlug {
            return recentAtom
        }
        return "No repo open"
    }

    var isTrayActive: Bool {
        isSyncing || status.airlockPendingCount > 0
    }

    var filteredHippocampusResult: (items: [HippocampusDisplayItem], hiddenNoiseCount: Int) {
        _ = dataRevision
        return MemoryDialogueEngine.filterHippocampusItems(
            store: store,
            ingestEvents: liveIngestEvents,
            filter: hippocampusFilter,
            limit: 25
        )
    }

    var visibleOverviewAtoms: [MemoryAtom] {
        let activeVault = activeLens == .isolated ? "isolated-client" : rememberVault
        let visible = atoms.filter {
            MemoryRouter.isAtomVisible($0, lens: activeLens, activeVault: activeVault, activeRepo: workingContext.repoSlug)
        }
        if overviewKindFilter == "All" { return visible }
        if overviewKindFilter == "Drifted" { return visible.filter { $0.freshness == .drifted || $0.freshness == .orphaned } }
        return visible.filter { $0.kind.rawValue == overviewKindFilter }
    }

    // MARK: - Lifecycle, Watchers & Cross-Process Darwin Sync

    func startLiveServices() {
        guard !servicesStarted else { return }
        servicesStarted = true

        // Start live JSONL directory watcher asynchronously so the main window paints immediately
        let activeWatcher = watcher
        activeWatcher.setOnSyncComplete { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleDebouncedReload()
            }
        }
        watcherStartTask = Task.detached(priority: .utility) {
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            activeWatcher.startWatching()
        }

        // Load help --llms from compiled CLI binary off the main thread
        let repo = repoRootURL
        Task.detached(priority: .utility) { [weak self] in
            let text = Self.loadHelpLlmsText(repoRoot: repo)
            await MainActor.run { [weak self] in
                self?.cachedHelpLlms = text
            }
        }

        // Start REM sleep scheduler reading live persisted preferences
        let brain = store
        let scheduler = sleepScheduler
        let prefsStore = preferencesStore
        sleepTask = Task { [weak self] in
            await scheduler.start(
                store: brain,
                modeProvider: { SleepScheduleMode(rawValue: prefsStore.current.sleepSchedule) ?? .idleOnAC },
                llmIdProvider: { prefsStore.current.selectedSleepLlmId },
                autoPruneProvider: { prefsStore.current.autoPruneEnabled },
                stageAirlockProvider: { prefsStore.current.stageAirlockEnabled },
                onRunComplete: { [weak self] record in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.lastSleepReport = record.report
                        self.powerState = record.powerState
                        self.scheduleDebouncedReload()
                    }
                }
            )
        }

        // Background async probe of local LLM/embedding runtimes (Ollama/LM Studio/Magnitude)
        refreshRuntimeProbesAsync()
        // Initial non-blocking transport health refresh
        refreshTransportHealth()
    }

    func shutdown() {
        watcherStartTask?.cancel()
        watcherStartTask = nil
        dbReloadTask?.cancel()
        dbReloadTask = nil
        auditReloadTask?.cancel()
        auditReloadTask = nil
        consoleStreamTask?.cancel()
        consoleStreamTask = nil
        watcher.setOnSyncComplete(nil)
        watcher.stopWatching()
        sleepTask?.cancel()
        sleepTask = nil
        let scheduler = sleepScheduler
        Task { await scheduler.stop() }
        dbChangeToken?.cancel()
        dbChangeToken = nil
        prefsChangeToken?.cancel()
        prefsChangeToken = nil
        auditChangeToken?.cancel()
        auditChangeToken = nil
        sendCoreCommand(["op": "quit"])
        coreProcess?.terminate()
        coreProcess = nil
    }

    func applyActivationPolicy(hideWindowWhenAccessory: Bool) {
        if trayOnlyMode {
            NSApp.setActivationPolicy(.accessory)
            if hideWindowWhenAccessory {
                for win in NSApp.windows where win.canBecomeKey {
                    win.orderOut(nil)
                }
            }
        } else {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func observeCrossProcessChanges() {
        dbChangeToken = store.observeDatabaseChanges { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleDebouncedReload()
            }
        }
        prefsChangeToken = preferencesStore.observeChanges { [weak self] in
            Task { @MainActor [weak self] in
                self?.applyExternalPreferences()
            }
        }
        auditChangeToken = auditLogStore.observeChanges { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleDebouncedAuditReload()
            }
        }
    }

    private func scheduleDebouncedReload() {
        dbReloadTask?.cancel()
        dbReloadTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, let self else { return }
            self.refreshFromStore()
        }
    }

    private func scheduleDebouncedAuditReload() {
        auditReloadTask?.cancel()
        auditReloadTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled, let self else { return }
            let fresh = Array(self.auditLogStore.tail(limit: 100).reversed())
            if fresh != self.liveAuditEvents {
                self.liveAuditEvents = fresh
            }
        }
    }

    func refreshFromStore() {
        store.reloadFromStore()
        dataRevision += 1
        liveIngestEvents = store.ingestEvents(limit: 200)
        liveAuditEvents = Array(auditLogStore.tail(limit: 100).reversed())
        storedPeers = store.peers()
        powerState = SystemPowerMonitor.currentState()
        hygieneReport = store.auditHygiene()
        quarantinedAtoms = store.listQuarantinedAtoms(limit: 200)
        adaptiveTelemetry = AdaptiveEngineController.analyzeTelemetry(store: store)
        activePolicyRevision = store.activePolicyRevision()
        policyHistory = store.policyRevisionHistory(limit: 20)
        let deltas = MemoryDialogueEngine.narrateLiveDelta(
            previousAtomIds: knownAtomIds,
            previousIngestIds: knownIngestIds,
            previousQuarantineCount: knownQuarantineCount,
            previousPolicyRevision: knownPolicyRevision,
            store: store
        )
        if !deltas.isEmpty {
            consoleMessages.append(contentsOf: deltas)
            if consoleMessages.count > 80 {
                consoleMessages.removeFirst(consoleMessages.count - 80)
            }
            consoleAutoScrollTick += 1
        }
        knownAtomIds = Set(store.atoms.map(\.id))
        knownIngestIds = Set(liveIngestEvents.map(\.id))
        knownQuarantineCount = quarantinedAtoms.count
        knownPolicyRevision = activePolicyRevision?.revision ?? 0
        if selectedOverviewAtomId == nil { selectedOverviewAtomId = store.atoms.first?.id }
        if selectedAirlockHash == nil { selectedAirlockHash = store.airlockQueue.first?.atomHash }
        runSearch()
        syncCoreState()
        onTrayChanged?()
    }

    private func applyExternalPreferences() {
        applyingRemotePrefs = true
        defer { applyingRemotePrefs = false }
        let p = preferencesStore.current
        let mappedThemeId = p.themeId == "system" ? "ferro" : p.themeId
        theme = UiThemeStyle(from: .resolve(mappedThemeId))
        defaultLanding = AppPillar.resolve(p.defaultLanding)
        var pinned = Set(p.pinnedPillars.map { AppPillar.resolve($0) })
        pinned.insert(.overview)
        pinned.insert(.settings)
        pinnedPillars = pinned
        trayOnlyMode = p.trayOnlyMode
        sleepSchedule = p.sleepSchedule
        selectedSleepLlmId = p.selectedSleepLlmId
        autoPruneEnabled = p.autoPruneEnabled
        stageAirlockEnabled = p.stageAirlockEnabled
        enabledTransports = Set(p.enabledTransports.compactMap { SynapseTransportKind(rawValue: $0) })
        selectedCoreMlModel = p.selectedCoreMlModel.components(separatedBy: " ").first ?? "bge-small-en-v1.5"
        activeLens = p.activeLens
        activeEmbedderId = p.activeEmbedderId
        coreMlStatusText = Self.describeCoreMlStatus(modelId: selectedCoreMlModel)
        onTrayChanged?()
    }

    private func persistPreferencesIfReady() {
        guard servicesStarted, !applyingRemotePrefs else { return }
        let snap = AppPreferences(
            themeId: theme.id,
            defaultLanding: defaultLanding.rawValue,
            pinnedPillars: pinnedPillars.map(\.rawValue).sorted(),
            trayOnlyMode: trayOnlyMode,
            sleepSchedule: sleepSchedule,
            selectedSleepLlmId: selectedSleepLlmId,
            autoPruneEnabled: autoPruneEnabled,
            stageAirlockEnabled: stageAirlockEnabled,
            enabledTransports: enabledTransports.map(\.rawValue).sorted(),
            selectedCoreMlModel: selectedCoreMlModel,
            activeLens: activeLens,
            activeEmbedderId: activeEmbedderId
        )
        preferencesStore.replace(snap)
    }

    // MARK: - Navigation, Theme & Lens

    func selectPillar(_ pillar: AppPillar) {
        activePillar = pillar
        sendCoreCommand(["op": "nav", "screen": pillar.rawValue])
    }

    func selectTheme(_ themeId: String) {
        theme = UiThemeStyle(from: .resolve(themeId))
        persistPreferencesIfReady()
        sendCoreCommand(["op": "theme", "theme_id": themeId])
    }

    func selectLens(_ lens: ContextLens) {
        activeLens = lens
        store.activeLens = lens
        persistPreferencesIfReady()
        runSearch()
        sendCoreCommand(["op": "lens", "lens": lens.rawValue])
        onTrayChanged?()
    }

    func togglePillarPinned(_ pillar: AppPillar) {
        guard pillar != .overview && pillar != .settings else { return }
        if pinnedPillars.contains(pillar) {
            pinnedPillars.remove(pillar)
            if activePillar == pillar { activePillar = .overview }
        } else {
            pinnedPillars.insert(pillar)
        }
        persistPreferencesIfReady()
    }

    func updateCoreMlModel(_ modelId: String) {
        selectedCoreMlModel = modelId
        coreMlStatusText = Self.describeCoreMlStatus(modelId: modelId)
        persistPreferencesIfReady()
    }

    // MARK: - Search & Priming Cue

    func runSearch() {
        let vault = activeLens == .isolated ? "isolated-client" : rememberVault
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        searchResponse = store.search(
            query: searchQuery,
            context: workingContext,
            lens: activeLens,
            activeVault: vault,
            budgetTokens: Int(budgetTokensDouble)
        )
        if servicesStarted && !trimmedQuery.isEmpty {
            store.recordUsageSignal(UsageSignalRecord(
                surface: "ui",
                eventType: "search",
                query: trimmedQuery,
                queryClass: QueryIntentClassifier.classify(trimmedQuery).rawValue,
                hitIds: searchResponse.hits.map(\.id),
                latencyMs: searchResponse.latencyMs,
                usedTokens: searchResponse.usedTokens,
                budgetTokens: searchResponse.budgetTokens
            ))
        }
        if let cur = selectedHitId, !searchResponse.hits.contains(where: { $0.id == cur }) {
            selectedHitId = searchResponse.hits.first?.id
        } else if selectedHitId == nil {
            selectedHitId = searchResponse.hits.first?.id
        }
    }

    func applySearchPreset(query: String, lens: ContextLens? = nil) {
        if let lens { selectLens(lens) }
        searchQuery = query
        runSearch()
    }

    func copyPrimingCueToClipboard() {
        let cue = primingCue
        let text = "[ferro-memories priming · repo=\(cue.repoSlug) · \(cue.usedTokens)/150 tok]\n" + cue.cards.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        store.recordUsageSignal(UsageSignalRecord(surface: "ui", eventType: "copy", atomId: selectedOverviewAtomId ?? ""))
        statusBanner = "Copied \(cue.usedTokens)-token priming cue"
    }

    // MARK: - Atom CRUD (Remember, Edit, Supersede, Forget, Pin, Open File, Graduate)

    func submitRememberAtom() {
        let cleanTitle = rememberTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let head = GitFreshnessEngine.currentHeadCommit(repoRoot: repoRootURL) ?? ""
        let trimmedPath = rememberPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let atom = MemoryAtom(
            kind: rememberKind,
            title: cleanTitle,
            summary: rememberSummary.isEmpty ? cleanTitle : rememberSummary,
            body: rememberSummary.isEmpty ? cleanTitle : rememberSummary,
            vaultId: rememberVault,
            ring: rememberRing,
            harnessId: "desktop",
            repoSlug: workingContext.repoSlug,
            validAsOfCommit: head,
            citedPaths: trimmedPath.isEmpty ? [] : [trimmedPath],
            errorSig: rememberErrorSig.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        do {
            let stored = try store.remember(atom, repoRoot: repoRootURL)
            selectedOverviewAtomId = stored.id
            selectedGraphNodeId = stored.id
            rememberTitle = ""
            rememberSummary = ""
            rememberPath = ""
            rememberErrorSig = ""
            showRememberSheet = false
            statusBanner = "Stored \(stored.kind.rawValue) (\(stored.id))"
            recordAudit(command: "memories_remember", atomId: stored.id, detail: stored.title, ok: true)
            refreshFromStore()
        } catch let err as GuardedPipelineError {
            statusBanner = err.code
            recordAudit(command: "memories_remember", detail: err.localizedDescription, ok: false, errorCode: err.code)
        } catch {
            statusBanner = error.localizedDescription
            recordAudit(command: "memories_remember", detail: error.localizedDescription, ok: false, errorCode: "E_REMEMBER_FAILED")
        }
    }

    func beginEditAtom(_ atom: MemoryAtom) {
        editingAtomId = atom.id
        editTitle = atom.title
        editSummary = atom.summary
        editBody = atom.body
        editKind = atom.kind
        editRing = atom.ring
        editVault = atom.vaultId
        editCitedPathsText = atom.citedPaths.joined(separator: ", ")
        editErrorSig = atom.errorSig
    }

    func submitEditAtom() {
        guard let aid = editingAtomId, let existing = store.getAtom(id: aid) else { return }
        let paths = editCitedPathsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var updated = existing
        updated.title = editTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.summary = editSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.body = editBody.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.kind = editKind
        updated.ring = editRing
        updated.vaultId = editVault.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.citedPaths = paths
        updated.errorSig = editErrorSig.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try store.updateAtom(updated, repoRoot: repoRootURL)
            store.recordUsageSignal(UsageSignalRecord(surface: "ui", eventType: "edit", atomId: aid))
            editingAtomId = nil
            statusBanner = "Updated atom \(aid)"
            recordAudit(command: "memories_update", atomId: aid, detail: updated.title, ok: true)
            refreshFromStore()
        } catch let err as GuardedPipelineError {
            statusBanner = err.code
            recordAudit(command: "memories_update", atomId: aid, detail: err.localizedDescription, ok: false, errorCode: err.code)
        } catch {
            statusBanner = error.localizedDescription
        }
    }

    func beginSupersedeAtom(_ atom: MemoryAtom) {
        supersedingAtomId = atom.id
        supersedeTitle = ""
        supersedeSummary = ""
        supersedeKind = atom.kind
    }

    func submitSupersedeAtom() {
        guard let oldId = supersedingAtomId, let oldAtom = store.getAtom(id: oldId) else { return }
        let cleanTitle = supersedeTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let head = GitFreshnessEngine.currentHeadCommit(repoRoot: repoRootURL) ?? ""
        let replacement = MemoryAtom(
            kind: supersedeKind,
            title: cleanTitle,
            summary: supersedeSummary.isEmpty ? cleanTitle : supersedeSummary,
            body: supersedeSummary.isEmpty ? cleanTitle : supersedeSummary,
            vaultId: oldAtom.vaultId,
            ring: oldAtom.ring,
            harnessId: "desktop",
            repoSlug: oldAtom.repoSlug,
            validAsOfCommit: head,
            citedPaths: oldAtom.citedPaths,
            errorSig: oldAtom.errorSig
        )
        do {
            let stored = try store.supersede(oldId: oldId, with: replacement)
            try? store.upsertGraphEdge(GraphEdge(fromId: stored.id, toId: oldId, relation: "supersedes"))
            supersedingAtomId = nil
            selectedOverviewAtomId = stored.id
            selectedGraphNodeId = stored.id
            statusBanner = "Superseded \(oldId) -> \(stored.id)"
            recordAudit(command: "memories_supersede", atomId: stored.id, detail: "Superseded \(oldId)", ok: true)
            refreshFromStore()
        } catch {
            statusBanner = error.localizedDescription
            recordAudit(command: "memories_supersede", atomId: oldId, detail: error.localizedDescription, ok: false, errorCode: "E_SUPERSEDE_FAILED")
        }
    }

    func confirmForgetAtom() {
        guard let aid = pendingForgetAtomId else { return }
        let removed = store.forget(id: aid)
        pendingForgetAtomId = nil
        if removed {
            store.recordUsageSignal(UsageSignalRecord(surface: "ui", eventType: "forget", atomId: aid))
            if selectedOverviewAtomId == aid { selectedOverviewAtomId = store.atoms.first?.id }
            if selectedGraphNodeId == aid { selectedGraphNodeId = "" }
            statusBanner = "Deleted atom \(aid)"
            recordAudit(command: "memories_forget", atomId: aid, detail: "Deleted local atom", ok: true)
            refreshFromStore()
        }
    }

    func togglePin(_ atomId: String) {
        if let existing = atoms.first(where: { $0.id == atomId }) {
            let next = !existing.pinned
            _ = store.pin(id: atomId, pinned: next)
            store.recordUsageSignal(UsageSignalRecord(surface: "ui", eventType: next ? "pin" : "unpin", atomId: atomId))
            recordAudit(command: "memories_pin", atomId: atomId, detail: "pinned=\(next)", ok: true)
            refreshFromStore()
        }
    }

    func openCitedFile(_ rawPath: String) {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let url: URL
        if trimmed.hasPrefix("/") {
            url = URL(fileURLWithPath: trimmed)
        } else if let repo = repoRootURL {
            url = repo.appendingPathComponent(trimmed)
        } else {
            url = URL(fileURLWithPath: trimmed)
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            statusBanner = "File not found on disk: \(trimmed)"
            return
        }
        store.recordUsageSignal(UsageSignalRecord(surface: "ui", eventType: "open_file", query: trimmed, atomId: selectedOverviewAtomId ?? ""))
        NSWorkspace.shared.open(url)
    }

    // MARK: - Adaptive Engine, Feedback & Hygiene Actions

    private func appendAssistantAction(
        headline: String,
        body: String,
        tag: String,
        citations: [CitedMemoryRef] = []
    ) {
        consoleMessages.append(MemoryDialogueEngine.makeAssistantAction(
            headline: headline,
            body: body,
            tag: tag,
            citations: citations
        ))
        if consoleMessages.count > 80 {
            consoleMessages.removeFirst(consoleMessages.count - 80)
        }
        consoleAutoScrollTick += 1
    }

    func submitAtomFeedback(atomId: String, rating: String, quarantine: Bool = false) {
        let atomTitle = store.getAtom(id: atomId)?.title ?? atomId
        let ok = AdaptiveEngineController.applyFeedback(
            store: store,
            atomId: atomId,
            rating: rating,
            surface: "ui",
            quarantineIfNoise: quarantine
        )
        if ok {
            statusBanner = rating == "noise"
                ? (quarantine ? "Marked as noise & quarantined" : "Marked as noise")
                : "Marked helpful — synaptic weight reinforced"
            if rating == "helpful" {
                appendAssistantAction(
                    headline: "Reinforced memory weight",
                    body: "Marked \"\(atomTitle)\" as helpful and increased its synaptic weight for future recall.",
                    tag: "feedback"
                )
            } else if !quarantine {
                appendAssistantAction(
                    headline: "Marked atom as noise",
                    body: "Lowered salience for \"\(atomTitle)\" and updated feedback signals.",
                    tag: "feedback"
                )
            }
            recordAudit(command: "memories_feedback", atomId: atomId, detail: "rating=\(rating) quarantine=\(quarantine)", ok: true)
            if quarantine && selectedOverviewAtomId == atomId {
                selectedOverviewAtomId = store.atoms.first?.id
            }
            refreshFromStore()
        }
    }

    func runAdaptiveTuneNow(dryRun: Bool = false) {
        let eval = AdaptiveEngineController.evaluateAndApply(store: store, trigger: "ui_manual", dryRun: dryRun)
        lastTuningEvaluation = eval
        statusBanner = eval.applied
            ? "Applied policy revision #\(eval.newRevision) (\(eval.adjustments.count) adjustment(s))"
            : eval.rationale
        if !eval.applied {
            appendAssistantAction(
                headline: "Evaluated engine policy",
                body: eval.rationale,
                tag: "thought"
            )
        }
        recordAudit(command: "memories_tune", detail: eval.rationale, ok: !eval.rolledBack)
        refreshFromStore()
    }

    func togglePolicyFrozen() {
        let currentFrozen = activePolicyRevision?.frozen ?? store.activeTuningPolicy().frozen
        if activePolicyRevision == nil {
            _ = try? store.savePolicyRevision(PolicyRevisionRecord(policy: store.activeTuningPolicy(), rationale: "Baseline policy snapshot", trigger: "ui_freeze"))
        }
        try? store.setPolicyFrozen(!currentFrozen)
        statusBanner = !currentFrozen ? "Auto-tuning frozen" : "Auto-tuning resumed"
        appendAssistantAction(
            headline: !currentFrozen ? "Auto-tuning frozen" : "Auto-tuning resumed",
            body: !currentFrozen
                ? "I will hold the current policy weights steady until you resume auto-tuning."
                : "I will continue shadow-evaluating bounded policy adjustments during idle cycles.",
            tag: "policy"
        )
        recordAudit(command: "memories_tune", detail: "frozen=\(!currentFrozen)", ok: true)
        refreshFromStore()
    }

    func rollbackPolicyRevision() {
        if let restored = AdaptiveEngineController.rollback(store: store) {
            statusBanner = "Rolled back to policy revision #\(restored.revision)"
            appendAssistantAction(
                headline: "Rolled back engine to Rev #\(restored.revision)",
                body: "Restored the previous verified policy revision and its bounded weights.",
                tag: "policy"
            )
            recordAudit(command: "memories_tune", detail: "rollback -> rev #\(restored.revision)", ok: true)
        } else {
            statusBanner = "No earlier policy revision available"
        }
        refreshFromStore()
    }

    func runHygieneQuarantineNoise() {
        let beforeCount = hygieneReport.noiseCandidates.count
        let report = MemoryHygieneEngine.quarantineNoise(store: store, dryRun: false)
        let moved = max(0, beforeCount - report.noiseCandidates.count)
        statusBanner = moved > 0 ? "Quarantined \(moved) noise atom(s)" : "No noise atoms to quarantine"
        recordAudit(command: "memories_hygiene", detail: "quarantined=\(moved)", ok: true)
        refreshFromStore()
    }

    func runHygieneMergeDuplicates() {
        let merged = MemoryHygieneEngine.mergeNearDuplicates(store: store)
        statusBanner = merged > 0 ? "Merged \(merged) near-duplicate atom(s)" : "No duplicate clusters found"
        if merged > 0 {
            appendAssistantAction(
                headline: "Merged \(merged) near-duplicate atom(s)",
                body: "Folded redundant memories into canonical entries while preserving provenance.",
                tag: "hygiene"
            )
        }
        recordAudit(command: "memories_hygiene", detail: "merged=\(merged)", ok: true)
        refreshFromStore()
    }

    func restoreQuarantinedAtom(id: String) {
        if store.restoreQuarantinedAtom(atomId: id) != nil {
            statusBanner = "Restored \(id) from quarantine"
            recordAudit(command: "memories_hygiene", atomId: id, detail: "restored", ok: true)
            refreshFromStore()
        }
    }

    func pruneQuarantinedAtom(id: String) {
        if store.pruneQuarantinedAtom(atomId: id) {
            statusBanner = "Pruned \(id) permanently"
            recordAudit(command: "memories_hygiene", atomId: id, detail: "pruned", ok: true)
            refreshFromStore()
        }
    }

    func pruneAllQuarantined() {
        let count = store.pruneAllQuarantined()
        statusBanner = "Pruned \(count) quarantined atom(s)"
        recordAudit(command: "memories_hygiene", detail: "pruned_all=\(count)", ok: true)
        refreshFromStore()
    }

    func runStorageMaintenanceNow() {
        let maint = store.runMaintenance(optimizeFts: true, checkpointWal: true)
        statusBanner = String(format: "DB optimized (FTS5=%@, WAL=%@) in %.1f ms", maint.optimizedFts ? "ok" : "skip", maint.walCheckpointed ? "ok" : "skip", maint.durationMs)
        appendAssistantAction(
            headline: "Optimized local memory index",
            body: String(format: "FTS5 optimize=%@, WAL checkpoint=%@ completed in %.1f ms.", maint.optimizedFts ? "ok" : "skip", maint.walCheckpointed ? "ok" : "skip", maint.durationMs),
            tag: "maintenance"
        )
        recordAudit(command: "memories_tune", detail: "maintenance durationMs=\(String(format: "%.1f", maint.durationMs))", ok: true)
        refreshFromStore()
    }

    // MARK: - Intelligence Engine Streaming Learning & Chat Console Actions

    func sendConsoleMessage(_ overrideText: String? = nil) {
        let raw = (overrideText ?? consoleInput).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        if overrideText == nil {
            consoleInput = ""
        }
        consoleStreamTask?.cancel()

        consoleMessages.append(IntelligenceConsoleMessage(
            role: .user,
            headline: "",
            body: raw,
            intentTag: "prompt"
        ))
        consoleAutoScrollTick += 1

        let vault = activeLens == .isolated ? "isolated-client" : rememberVault
        let response = MemoryDialogueEngine.answer(
            question: raw,
            store: store,
            context: workingContext,
            lens: activeLens,
            activeVault: vault
        )

        let msgId = "msg_\(UUID().uuidString.prefix(10).lowercased())"
        consoleMessages.append(IntelligenceConsoleMessage(
            id: msgId,
            role: .engine,
            headline: response.headline,
            body: "",
            citations: response.citations,
            intentTag: response.intentTag,
            isStreaming: true,
            suggestedAction: response.suggestedAction
        ))
        isConsoleStreaming = true
        consoleAutoScrollTick += 1

        let activeStore = store
        let citations = response.citations
        let fallbackText = response.body
        let shouldTryOllama = !citations.isEmpty
            && response.intentTag == QueryIntent.conceptualDesign.rawValue

        consoleStreamTask = Task { @MainActor [weak self] in
            var streamedAny = false
            if shouldTryOllama {
                let modelBox = self
                streamedAny = await MemoryDialogueEngine.streamOllamaRefinement(
                    question: raw,
                    citations: citations,
                    store: activeStore,
                    onChunk: { @Sendable chunk in
                        Task { @MainActor in
                            guard let idx = modelBox?.consoleMessages.firstIndex(where: { $0.id == msgId }) else { return }
                            modelBox?.consoleMessages[idx].body += chunk
                            modelBox?.consoleAutoScrollTick += 1
                        }
                    }
                )
            }
            if Task.isCancelled {
                self?.isConsoleStreaming = false
                return
            }
            if !streamedAny {
                let words = fallbackText.split(separator: " ", omittingEmptySubsequences: false)
                var buffer = ""
                let stride = max(3, words.count / 12)
                var i = 0
                while i < words.count {
                    if Task.isCancelled { break }
                    let end = min(words.count, i + stride)
                    let slice = words[i..<end].joined(separator: " ")
                    buffer += (buffer.isEmpty ? "" : " ") + slice
                    if let idx = self?.consoleMessages.firstIndex(where: { $0.id == msgId }) {
                        self?.consoleMessages[idx].body = buffer
                        self?.consoleAutoScrollTick += 1
                    }
                    i = end
                    try? await Task.sleep(nanoseconds: 14_000_000)
                }
                if let idx = self?.consoleMessages.firstIndex(where: { $0.id == msgId }) {
                    self?.consoleMessages[idx].body = fallbackText
                }
            }
            if let self, let idx = self.consoleMessages.firstIndex(where: { $0.id == msgId }) {
                self.consoleMessages[idx].isStreaming = false
                self.isConsoleStreaming = false
                self.consoleAutoScrollTick += 1
            }
        }
    }

    func selectCitedMemory(_ atomId: String) {
        selectedOverviewAtomId = atomId
        overviewTab = .memories
        _ = store.reinforceAtom(id: atomId)
        store.recordUsageSignal(UsageSignalRecord(surface: "ui_chat", eventType: "get", atomId: atomId))
        statusBanner = "Expanded cited memory"
        refreshFromStore()
    }

    func executeConsoleSuggestedAction(_ action: String) {
        switch action {
        case "quarantine_noise":
            runHygieneQuarantineNoise()
        case "run_tune":
            runAdaptiveTuneNow()
        case "optimize_db":
            runStorageMaintenanceNow()
        default:
            break
        }
    }

    func clearConsoleMessages() {
        consoleStreamTask?.cancel()
        isConsoleStreaming = false
        consoleMessages = MemoryDialogueEngine.buildInitialBriefing(store: store)
        consoleAutoScrollTick += 1
    }

    func graduateAtom(_ atomId: String) {
        if let md = store.graduateToRulebookMarkdown(atomId: atomId) {
            graduatedPreview = md
            graduatePreviewAtomId = atomId
            graduateResultSummary = ""
            statusBanner = "Drafted canonical .rules/ rule for \(atomId)"
            recordAudit(command: "memories_graduate", atomId: atomId, detail: "Drafted preview", ok: true)
        }
    }

    func writeGraduatedRuleToRepo(atomId: String) {
        guard let atom = store.getAtom(id: atomId) else { return }
        guard let repo = repoRootURL else {
            graduateResultSummary = "Open inside a Git repository to write .rules/graduated-*.md"
            return
        }
        let slug = RulebookGraduator.slugify(atom.title)
        let req = RulebookGraduationRequest(
            repoRoot: repo,
            slug: slug,
            description: atom.summary,
            title: atom.title,
            body: atom.body,
            globs: atom.citedPaths,
            runSync: true
        )
        do {
            let res = try RulebookGraduator.graduate(req)
            let syncNote = res.syncRan ? " · \(res.syncCommand) (exit \(res.syncExitCode))" : " · no sync script found"
            graduateResultSummary = "Wrote .rules/graduated-\(res.slug).md\(syncNote)"
            statusBanner = graduateResultSummary
            recordAudit(command: "memories_graduate", atomId: atomId, detail: graduateResultSummary, ok: true)
        } catch {
            graduateResultSummary = error.localizedDescription
            recordAudit(command: "memories_graduate", atomId: atomId, detail: error.localizedDescription, ok: false, errorCode: "E_GRADUATE_FAILED")
        }
    }

    // MARK: - Live Freshness, Harness Sync & REM Sleep

    func checkGitFreshnessNow() {
        guard let repo = repoRootURL else {
            statusBanner = "No Git repository detected for current working directory"
            return
        }
        workingContext = GitFreshnessEngine.detectLiveWorkingContext(repoRoot: repo)
        if let info = GitFreshnessEngine.refreshGitFreshness(store: store, repoRoot: repo) {
            statusBanner = "Checked Git freshness @ \(info.headCommit.prefix(7)) (\(info.branch))"
            recordAudit(command: "memories_freshness", detail: "HEAD \(info.headCommit.prefix(7)) · \(info.dirtyPaths.count) dirty", ok: true)
        } else {
            statusBanner = "Unable to inspect Git repository at \(repo.path)"
        }
        refreshFromStore()
    }

    func syncHarnessesNow() {
        guard !isSyncing else { return }
        isSyncing = true
        onTrayChanged?()
        let activeWatcher = watcher
        Task.detached { [weak self] in
            let ingested = activeWatcher.syncNow()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isSyncing = false
                self.statusBanner = ingested > 0
                    ? "Synced \(ingested) new turn\(ingested == 1 ? "" : "s") from detected harnesses"
                    : "All harness transcripts are up to date"
                self.recordAudit(command: "memories_sync", detail: "\(ingested) lines ingested", ok: true)
                self.refreshFromStore()
            }
        }
    }

    func triggerRemSleep() {
        let report = store.runRemSleep(options: SleepOptions(removesUnused: autoPruneEnabled, offersToShare: stageAirlockEnabled))
        lastSleepReport = report
        powerState = SystemPowerMonitor.currentState()
        if selectedAirlockHash == nil { selectedAirlockHash = airlockQueue.first?.atomHash }
        statusBanner = "REM Sleep finished in \(String(format: "%.1f", report.durationMs)) ms"
        appendAssistantAction(
            headline: "Completed REM Sleep consolidation",
            body: String(format: "Folded %d duplicate(s), pruned %d atom(s), staged %d for Airlock in %.1f ms.", report.duplicatesFolded, report.atomsPruned, report.airlockStaged, report.durationMs),
            tag: "sleep"
        )
        recordAudit(command: "memories_sleep", detail: "Deduped \(report.duplicatesFolded) · staged \(report.airlockStaged)", ok: true)
        sendCoreCommand(["op": "action", "id": "run_sleep"])
        refreshFromStore()
    }

    // MARK: - Synapse Airlock, Pairing QR, Peer Roster & 5 Transports

    func testRing0EgressBlock() {
        let ep = MemoryAtom(id: "r0_live_test", kind: .openThread, title: "Raw Ring 0 local episode", summary: "Unreviewed terminal turn", vaultId: "personal", ring: .ring0Subconscious)
        sendCoreCommand([
            "op": "synapse_validate",
            "ring": "0",
            "vault": ep.vaultId,
            "title": ep.title,
        ])
        do {
            _ = try SynapseAirlock.prepareEnvelope(atom: ep, channel: workingContext.repoSlug)
            ring0TestFeedback = "Unexpected allow"
        } catch let err as GuardedPipelineError {
            ring0TestFeedback = "BLOCKED (\(err.code)): \(err.localizedDescription)"
            recordAudit(command: "memories_synapse", detail: "Ring 0 episode egress denied", ok: false, errorCode: err.code)
        } catch {
            ring0TestFeedback = error.localizedDescription
        }
    }

    func approveAirlockItem(_ hash: String) {
        if store.approveAirlock(atomHash: hash) {
            statusBanner = "Approved Synapse atom \(hash.prefix(12))"
            recordAudit(command: "memories_synapse", detail: "Approved \(hash.prefix(12))", ok: true)
            refreshFromStore()
        }
    }

    func approveAllAirlock() {
        var count = 0
        for item in airlockQueue where !item.approved {
            if store.approveAirlock(atomHash: item.atomHash) { count += 1 }
        }
        statusBanner = count > 0 ? "Approved \(count) staged Ring 2 Synapse atom\(count == 1 ? "" : "s")" : "No pending envelopes"
        sendCoreCommand(["op": "action", "id": "approve_airlock"])
        refreshFromStore()
    }

    func rejectAirlockItem(_ hash: String) {
        store.rejectAirlock(atomHash: hash)
        if selectedAirlockHash == hash { selectedAirlockHash = airlockQueue.first?.atomHash }
        statusBanner = "Dropped atom from Outbound Airlock"
        refreshFromStore()
    }

    func generatePairingInvite() {
        do {
            let identity = try NodeIdentity.loadOrCreate(secretStore: keychainStore)
            let displayName = Host.current().localizedName ?? "ferro-mac"
            let channel = workingContext.repoSlug.isEmpty ? "personal" : workingContext.repoSlug
            let token = try SynapsePairing.createPairingToken(
                identity: identity,
                displayName: displayName,
                channel: channel,
                ttlSeconds: 900
            )
            pairingInviteToken = token
            if let cg = SynapsePairing.generateQRCodeCGImage(for: token, size: 220) {
                pairingQrImage = NSImage(cgImage: cg, size: NSSize(width: 220, height: 220))
            }
            pairingStatusMessage = "Signed Ring 2 invite (15m TTL) · node \(identity.shortFingerprint)"
            statusBanner = pairingStatusMessage
            recordAudit(command: "memories_synapse", detail: "Generated pairing QR token", ok: true)
        } catch {
            pairingStatusMessage = "Pairing error: \(error.localizedDescription)"
            statusBanner = pairingStatusMessage
        }
    }

    func copyPairingToken() {
        guard !pairingInviteToken.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(pairingInviteToken, forType: .string)
        statusBanner = "Copied signed ferro-synapse:// invite token"
    }

    func acceptPeerInvite() {
        let raw = acceptInviteInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        do {
            let peer = try SynapsePairing.completeHandshake(tokenURL: raw)
            let rec = StoredPeerRecord(
                id: peer.id,
                displayName: peer.displayName,
                publicKeyHex: peer.signingPublicKeyHex,
                fingerprint: peer.fingerprintSha256,
                transport: enabledTransports.first?.rawValue ?? "git-ref",
                endpoint: peer.endpoint ?? "",
                trustedRings: peer.allowedRings,
                verified: true,
                addedAt: peer.addedAt,
                lastSeenAt: peer.verifiedAt
            )
            try store.upsertPeer(rec)
            acceptInviteInput = ""
            showAcceptInviteSheet = false
            pairingStatusMessage = "Paired peer \(rec.displayName) (\(rec.fingerprint.prefix(12)))"
            statusBanner = pairingStatusMessage
            recordAudit(command: "memories_synapse", detail: "Paired \(rec.displayName)", ok: true)
            refreshFromStore()
        } catch {
            pairingStatusMessage = "Invite rejected: \(error.localizedDescription)"
            recordAudit(command: "memories_synapse", detail: error.localizedDescription, ok: false, errorCode: "E_PAIRING_FAILED")
        }
    }

    func removePeer(id: String) {
        if (try? store.removePeer(id: id)) == true {
            statusBanner = "Removed peer \(id)"
            refreshFromStore()
        }
    }

    func refreshTransportHealth() {
        let repo = repoRootURL
        let channel = workingContext.repoSlug.isEmpty ? "personal" : workingContext.repoSlug
        let kc = keychainStore
        Task.detached { [weak self] in
            var map: [SynapseTransportKind: TransportHealthStatus] = [:]
            if let repo {
                let git = GitRefSynapseTransport(repoURL: repo)
                map[.gitRef] = await git.healthCheck()
            } else {
                map[.gitRef] = TransportHealthStatus(transport: .gitRef, healthy: false, statusLabel: "No Repo", detail: "No Git repo open", latencyMs: 0)
            }

            if let identity = try? NodeIdentity.loadOrCreate(secretStore: kc) {
                let key = SynapseAEAD.deriveChannelKey(masterSecret: identity.signingKey.rawRepresentation, channel: channel)
                let nats = NatsAgentBusTransport(channel: channel, channelKey: key)
                map[.natsAgentBus] = await nats.healthCheck()
                let p2p = DirectP2PTransport(identity: identity)
                map[.directP2P] = await p2p.healthCheck()
                let cloudDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ferro-memories/cloud-sync", isDirectory: true)
                let cloud = ByoCloudSyncTransport(backend: .localFolder(cloudDir), channel: channel, channelKey: key)
                map[.byoCloud] = await cloud.healthCheck()
                let fed = FederatedAskTransport(identity: identity, peers: [])
                map[.federatedAsk] = await fed.healthCheck()
            }

            let snapshot = map
            await MainActor.run { [weak self] in
                self?.transportHealth = snapshot
            }
        }
    }

    func syncSynapseNow() {
        guard !isSyncingSynapse else { return }
        isSyncingSynapse = true
        let approved = airlockQueue.filter(\.approved)
        let repo = repoRootURL
        let channel = workingContext.repoSlug.isEmpty ? "personal" : workingContext.repoSlug
        let activeTransports = enabledTransports
        let kc = keychainStore

        Task.detached { [weak self] in
            var notes: [String] = []
            if activeTransports.contains(.gitRef), let repo {
                let t = GitRefSynapseTransport(repoURL: repo)
                var pushed = 0
                for env in approved {
                    if (try? await t.publish(env)) != nil { pushed += 1 }
                }
                if let pull = try? await t.pull(since: nil) {
                    notes.append("Git: +\(pushed) pushed / \(pull.envelopes.count) pulled")
                } else {
                    notes.append("Git: +\(pushed) pushed")
                }
            }
            if activeTransports.contains(.natsAgentBus), let identity = try? NodeIdentity.loadOrCreate(secretStore: kc) {
                let key = SynapseAEAD.deriveChannelKey(masterSecret: identity.signingKey.rawRepresentation, channel: channel)
                let t = NatsAgentBusTransport(channel: channel, channelKey: key)
                let health = await t.healthCheck()
                if health.healthy {
                    var pushed = 0
                    for env in approved {
                        if (try? await t.publish(env)) != nil { pushed += 1 }
                    }
                    notes.append("NATS: +\(pushed) pushed")
                } else {
                    notes.append("NATS: \(health.detail)")
                }
            }
            if activeTransports.contains(.byoCloud), let identity = try? NodeIdentity.loadOrCreate(secretStore: kc) {
                let key = SynapseAEAD.deriveChannelKey(masterSecret: identity.signingKey.rawRepresentation, channel: channel)
                let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ferro-memories/cloud-sync", isDirectory: true)
                let t = ByoCloudSyncTransport(backend: .localFolder(dir), channel: channel, channelKey: key)
                var pushed = 0
                for env in approved {
                    if (try? await t.publish(env)) != nil { pushed += 1 }
                }
                let pulled = (try? await t.pull(since: nil).envelopes.count) ?? 0
                notes.append("Cloud: +\(pushed) / \(pulled)")
            }
            if notes.isEmpty {
                notes.append("Enable a transport (Git/NATS/Cloud) to sync")
            }
            let summary = notes.joined(separator: " · ")
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isSyncingSynapse = false
                self.synapseSyncFeedback = summary
                self.statusBanner = summary
                self.recordAudit(command: "memories_synapse", detail: summary, ok: true)
                self.refreshTransportHealth()
            }
        }
    }

    // MARK: - Vaults, Layer 2 TOML & Layer 3 RouteRule CRUD

    func runSimulator() {
        let base = store.router
        let router = repoRootURL.map { MemoryRouter.loadWithRepoPolicy(repoRoot: $0, base: base) } ?? base
        simulatorTrace = router.routeExplain(
            path: simulatorPath,
            gitOrg: simulatorOrg,
            branch: workingContext.branch,
            harness: "desktop"
        )
        sendCoreCommand([
            "op": "route_explain",
            "path": simulatorPath,
            "branch": workingContext.branch,
            "harness": "desktop",
        ])
    }

    func beginEditRule(_ rule: RouteRule) {
        editingRuleId = rule.id
        newRulePath = rule.pathContains
        newRuleGlob = rule.pathGlob
        newRuleVault = rule.vaultId
        newRuleRing = rule.ring
        newRuleIsolated = rule.isolated
        showNewRuleForm = true
    }

    func saveRouteRule() {
        let trimmedPath = newRulePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedGlob = newRuleGlob.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPath.isEmpty || !trimmedGlob.isEmpty else { return }

        let targetVault = newRuleIsolated
            ? (newRuleVault.hasPrefix("isolated-") ? newRuleVault : "isolated-\(newRuleVault)")
            : newRuleVault
        let rule = RouteRule(
            id: editingRuleId ?? "rule_\(UUID().uuidString.prefix(6).lowercased())",
            pathContains: trimmedPath,
            vaultId: targetVault,
            ring: newRuleIsolated ? .ring0Subconscious : newRuleRing,
            retentionTtlDays: 60,
            airlockMode: newRuleIsolated ? .localOnly : .dailyReview,
            isolated: newRuleIsolated,
            pathGlob: trimmedGlob
        )
        if editingRuleId != nil {
            _ = store.updateRouteRule(rule)
            statusBanner = "Updated rule \(rule.id)"
        } else {
            store.addRouteRule(rule)
            statusBanner = "Added rule \(rule.id)"
        }
        editingRuleId = nil
        newRulePath = ""
        newRuleGlob = ""
        showNewRuleForm = false
        runSimulator()
        refreshFromStore()
    }

    func moveRouteRuleUp(index: Int) {
        guard index > 0 else { return }
        if store.moveRouteRule(from: index, to: index - 1) {
            runSimulator()
            refreshFromStore()
        }
    }

    func moveRouteRuleDown(index: Int) {
        guard index + 1 < store.router.userRules.count else { return }
        if store.moveRouteRule(from: index, to: index + 1) {
            runSimulator()
            refreshFromStore()
        }
    }

    func deleteRouteRule(id: String) {
        store.removeRouteRule(id: id)
        runSimulator()
        refreshFromStore()
        statusBanner = "Deleted rule \(id)"
    }

    // MARK: - Harnesses, Installer, Rollback, Embedders & Keychain BYO Keys

    func selectEmbedder(_ id: String) {
        activeEmbedderId = id
        store.activeEmbedderId = id
        persistPreferencesIfReady()
        sendCoreCommand(["op": "select", "id": "embedder", "value": id])
        syncCoreState()
    }

    func rescanHarnesses() {
        detectedHarnesses = SmartAutoDetect.detectHarnesses()
        embedders = SmartAutoDetect.detectEmbedders()
        sleepLlms = SmartAutoDetect.detectSleepLlms()
        refreshHarnessBackups()
        refreshRuntimeProbesAsync()
        statusBanner = "Scanned \(detectedHarnesses.count) harnesses & \(embedders.count) embedders"
    }

    func refreshRuntimeProbesAsync() {
        guard !isProbingRuntimes else { return }
        isProbingRuntimes = true
        Task.detached { [weak self] in
            let updatedEmbedders = await SmartAutoDetect.detectEmbeddersAsync()
            let updatedLlms = SmartAutoDetect.detectSleepLlms()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.embedders = updatedEmbedders
                self.sleepLlms = updatedLlms
                self.isProbingRuntimes = false
            }
        }
    }

    func refreshHarnessBackups() {
        guard !selectedHarnessId.isEmpty else { harnessBackups = []; return }
        harnessBackups = HarnessInstaller.listBackups(harnessId: selectedHarnessId)
    }

    func installSelectedHarness() {
        guard !selectedHarnessId.isEmpty else { return }
        let skillCandidates = [
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("plugin/skills/ferro-memories/SKILL.md"),
            URL(fileURLWithPath: "/Users/ryan/GitHub/helms-ai/ferro-memories/plugin/skills/ferro-memories/SKILL.md"),
        ]
        let skillURL = skillCandidates.first { FileManager.default.fileExists(atPath: $0.path) }
        let opts = HarnessInstallOptions(
            includeMcp: harnessInstallMcp,
            includeSkill: harnessInstallSkill,
            includePrimingHook: harnessInstallHook,
            serverCommand: HarnessInstaller.resolveDefaultServerCommand(),
            skillSourceURL: skillURL
        )
        do {
            let res = try HarnessInstaller.install(harnessId: selectedHarnessId, options: opts)
            detectedHarnesses = SmartAutoDetect.detectHarnesses()
            refreshHarnessBackups()
            let backupNote = res.backupURL.map { " · backup saved (\((URL(fileURLWithPath: $0)).lastPathComponent))" } ?? ""
            harnessStatusMessage = "Installed \(res.harnessId)\(backupNote)"
            statusBanner = harnessStatusMessage
            recordAudit(command: "harness_install", detail: harnessStatusMessage, ok: true)
        } catch {
            harnessStatusMessage = "Install failed: \(error.localizedDescription)"
            statusBanner = harnessStatusMessage
            recordAudit(command: "harness_install", detail: error.localizedDescription, ok: false, errorCode: "E_INSTALL_FAILED")
        }
    }

    func uninstallSelectedHarness() {
        guard !selectedHarnessId.isEmpty else { return }
        do {
            let res = try HarnessInstaller.uninstall(harnessId: selectedHarnessId)
            detectedHarnesses = SmartAutoDetect.detectHarnesses()
            refreshHarnessBackups()
            harnessStatusMessage = "Uninstalled \(res.harnessId)"
            statusBanner = harnessStatusMessage
            recordAudit(command: "harness_uninstall", detail: harnessStatusMessage, ok: true)
        } catch {
            harnessStatusMessage = "Uninstall failed: \(error.localizedDescription)"
        }
    }

    func rollbackSelectedHarness(backupURL: URL) {
        let layout = HarnessInstaller.layout(for: selectedHarnessId)
        do {
            try HarnessInstaller.rollback(backupURL: backupURL, to: layout.configURL)
            detectedHarnesses = SmartAutoDetect.detectHarnesses()
            harnessStatusMessage = "Rolled back \(selectedHarnessId) to \(backupURL.lastPathComponent)"
            statusBanner = harnessStatusMessage
            recordAudit(command: "harness_rollback", detail: harnessStatusMessage, ok: true)
        } catch {
            harnessStatusMessage = "Rollback failed: \(error.localizedDescription)"
        }
    }

    func downloadCoreMlModel() {
        guard !isDownloadingModel else { return }
        isDownloadingModel = true
        let modelId = selectedCoreMlModel
        coreMlStatusText = "Downloading \(modelId)…"
        Task.detached { [weak self] in
            let embedder = CoreMlMlxEmbedder(modelId: modelId)
            do {
                let dest = try await embedder.downloadAndVerify()
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.isDownloadingModel = false
                    self.coreMlStatusText = "Verified on disk: \(dest.lastPathComponent)"
                    self.embedders = SmartAutoDetect.detectEmbedders()
                    self.recordAudit(command: "embedder_download", detail: "Verified \(modelId)", ok: true)
                }
            } catch {
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.isDownloadingModel = false
                    self.coreMlStatusText = "Download failed: \(error.localizedDescription)"
                }
            }
        }
    }

    func hasByoKey(for vendor: ByoApiVendor) -> Bool {
        keychainStore.hasSecret(account: vendor.keychainAccount)
    }

    func saveByoKey() {
        let key = byoKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        do {
            try keychainStore.setSecret(key, account: selectedByoVendor.keychainAccount)
            byoKeyDraft = "" // Zero echo / immediately cleared from memory
            byoKeyStatusMessage = "Saved \(selectedByoVendor.displayName) key to macOS Keychain"
            embedders = SmartAutoDetect.detectEmbedders()
            recordAudit(command: "keychain_set", detail: "Updated \(selectedByoVendor.rawValue) credential", ok: true)
        } catch {
            byoKeyStatusMessage = "Keychain write failed: \(error.localizedDescription)"
        }
    }

    func deleteByoKey(for vendor: ByoApiVendor) {
        keychainStore.deleteSecret(account: vendor.keychainAccount)
        byoKeyStatusMessage = "Removed \(vendor.displayName) key from Keychain"
        embedders = SmartAutoDetect.detectEmbedders()
        recordAudit(command: "keychain_delete", detail: "Removed \(vendor.rawValue) credential", ok: true)
    }

    // MARK: - Settings Self-Check, Help & Audit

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
        recordAudit(command: "verify_5_traps", detail: gateVerificationSummary, ok: allPass, errorCode: allPass ? "" : "E_GATE_WARN")
    }

    func copyHelpLlms() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(cachedHelpLlms, forType: .string)
        statusBanner = "Copied help --llms (\(cachedHelpLlms.utf8.count) B)"
    }

    func clearAuditLog() {
        auditLogStore.clear()
        liveAuditEvents = []
        statusBanner = "Cleared audit log"
    }

    // MARK: - Dynamic Live 3D Knowledge Graph (0..1,000+ Nodes, Deterministic Fibonacci Sphere)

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
        _ = dataRevision
        let allAtoms = store.atoms
        guard !allAtoms.isEmpty else {
            return ([], [])
        }

        // Respect Context Lens for isolated vaults unless in Vault Islands topology
        let visibleAtoms: [MemoryAtom] = (activeLens == .isolated || graphTopology == .vaultIslands)
            ? allAtoms
            : allAtoms.filter { !MemoryRouter.isIsolatedVault($0.vaultId) }

        var rawNodes: [KnowledgeGraphNode] = []
        var rawEdges: [KnowledgeGraphEdge] = []
        var seenNodeIds: Set<String> = []
        var seenEdgeKeys: Set<String> = []

        func addEdge(_ from: String, _ to: String, _ rel: String) {
            let key = "\(from)->\(to):\(rel)"
            guard from != to, seenEdgeKeys.insert(key).inserted else { return }
            rawEdges.append(KnowledgeGraphEdge(fromId: from, toId: to, relation: rel))
        }

        // Compute normalized commit order from oldest to newest atom timestamps
        let sortedDates = visibleAtoms.map(\.createdAt).sorted()
        let minTime = sortedDates.first?.timeIntervalSince1970 ?? 0
        let maxTime = sortedDates.last?.timeIntervalSince1970 ?? (minTime + 1)
        let spanTime = max(1.0, maxTime - minTime)

        for atom in visibleAtoms {
            let order = ((atom.createdAt.timeIntervalSince1970 - minTime) / spanTime) * 1.8 - 0.9
            let shortTitle = atom.title.count > 22 ? String(atom.title.prefix(21)) + "…" : atom.title
            let stratum = atom.pinned ? 3 : (atom.ring == .ring0Subconscious ? 0 : 2)
            let subtitle = "\(atom.contentHash) · Ring \(atom.ring.rawValue)\(atom.pinned ? " · pinned" : "") · \(atom.recallCount) recalls"
            let node = KnowledgeGraphNode(
                id: atom.id,
                shortLabel: "\(atom.kind.rawValue): \(shortTitle)",
                title: atom.title,
                subtitle: subtitle,
                body: atom.body,
                category: .atom,
                atomKind: atom.kind,
                atomId: atom.id,
                filePath: atom.citedPaths.first,
                vaultId: atom.vaultId,
                ring: atom.ring.rawValue,
                stratumLayer: stratum,
                commitOrder: order,
                freshness: atom.freshnessText,
                weight: atom.synapticWeight,
                tokenCost: max(20, atom.summary.count / 4 + 28),
                spherePos: Vec3D(x: 0, y: 0, z: 0)
            )
            if seenNodeIds.insert(node.id).inserted { rawNodes.append(node) }

            for path in atom.citedPaths where !path.isEmpty {
                let fid = "file:\(path)"
                if seenNodeIds.insert(fid).inserted {
                    let leaf = URL(fileURLWithPath: path).lastPathComponent
                    rawNodes.append(KnowledgeGraphNode(
                        id: fid,
                        shortLabel: "File: \(leaf)",
                        title: path,
                        subtitle: "Cited File Entity · vault:\(atom.vaultId)",
                        body: "Referenced by memory atoms in \(atom.repoSlug). Use Open File to inspect in default editor.",
                        category: .file,
                        atomKind: nil,
                        atomId: nil,
                        filePath: path,
                        vaultId: atom.vaultId,
                        ring: atom.ring.rawValue,
                        stratumLayer: 1,
                        commitOrder: order,
                        freshness: "fresh",
                        weight: 0.72,
                        tokenCost: 24,
                        spherePos: Vec3D(x: 0, y: 0, z: 0)
                    ))
                }
                addEdge(atom.id, fid, "applies_to")
            }

            if !atom.validAsOfCommit.isEmpty {
                let shortSha = String(atom.validAsOfCommit.prefix(7))
                let cid = "commit:\(shortSha)"
                if seenNodeIds.insert(cid).inserted {
                    rawNodes.append(KnowledgeGraphNode(
                        id: cid,
                        shortLabel: "Commit: \(shortSha)",
                        title: "Git Anchor \(shortSha)",
                        subtitle: "Commit Entity · \(atom.repoSlug)",
                        body: "Git commit anchor used for drift detection via GitFreshnessEngine.",
                        category: .commit,
                        atomKind: nil,
                        atomId: nil,
                        filePath: nil,
                        vaultId: atom.vaultId,
                        ring: atom.ring.rawValue,
                        stratumLayer: 1,
                        commitOrder: order,
                        freshness: "fresh",
                        weight: 0.65,
                        tokenCost: 18,
                        spherePos: Vec3D(x: 0, y: 0, z: 0)
                    ))
                }
                addEdge(atom.id, cid, "anchored_at")
            }

            if !atom.errorSig.isEmpty {
                let eid = "err:\(atom.errorSig)"
                if seenNodeIds.insert(eid).inserted {
                    rawNodes.append(KnowledgeGraphNode(
                        id: eid,
                        shortLabel: "Error: \(atom.errorSig)",
                        title: "Error Signature \(atom.errorSig)",
                        subtitle: "Diagnostic Entity · vault:\(atom.vaultId)",
                        body: "Error or diagnostic signature linked to verified fix atoms.",
                        category: .errorSig,
                        atomKind: nil,
                        atomId: nil,
                        filePath: nil,
                        vaultId: atom.vaultId,
                        ring: atom.ring.rawValue,
                        stratumLayer: 1,
                        commitOrder: order,
                        freshness: "fresh",
                        weight: 0.78,
                        tokenCost: 20,
                        spherePos: Vec3D(x: 0, y: 0, z: 0)
                    ))
                }
                addEdge(atom.id, eid, "resolves")
            }

            if let sup = atom.supersededBy, !sup.isEmpty {
                addEdge(sup, atom.id, "supersedes")
            }
        }

        // Real persisted SQLite graph edges
        for edge in store.allGraphEdges() {
            addEdge(edge.fromId, edge.toId, edge.relation)
        }

        // Real paired Synapse peers
        for peer in store.peers() {
            let pid = "peer:\(peer.id)"
            if seenNodeIds.insert(pid).inserted {
                rawNodes.append(KnowledgeGraphNode(
                    id: pid,
                    shortLabel: "Peer: \(peer.displayName)",
                    title: peer.displayName,
                    subtitle: "Trusted Synapse Peer · \(peer.fingerprint.prefix(12))",
                    body: "Paired via Ed25519/X25519 handshake over \(peer.transport).",
                    category: .peer,
                    atomKind: nil,
                    atomId: nil,
                    filePath: nil,
                    vaultId: "helms-ai",
                    ring: peer.trustedRings.max() ?? 2,
                    stratumLayer: 0,
                    commitOrder: 0.85,
                    freshness: peer.verified ? "fresh" : "aged",
                    weight: 0.85,
                    tokenCost: 22,
                    spherePos: Vec3D(x: 0, y: 0, z: 0)
                ))
            }
        }

        // Real detected harnesses wired or referenced by atoms
        let activeHarnessIds = Set(visibleAtoms.map(\.harnessId))
        for h in detectedHarnesses where h.installed || activeHarnessIds.contains(h.id) {
            let hid = "harness:\(h.id)"
            if seenNodeIds.insert(hid).inserted {
                rawNodes.append(KnowledgeGraphNode(
                    id: hid,
                    shortLabel: "Harness: \(h.displayName)",
                    title: h.displayName,
                    subtitle: h.configDir,
                    body: h.installed ? "Wired with FerroMemories MCP / Skill / Priming Hook." : "Source of stored memory atoms.",
                    category: .harness,
                    atomKind: nil,
                    atomId: nil,
                    filePath: nil,
                    vaultId: "personal",
                    ring: 1,
                    stratumLayer: 0,
                    commitOrder: 0.70,
                    freshness: "fresh",
                    weight: 0.75,
                    tokenCost: 20,
                    spherePos: Vec3D(x: 0, y: 0, z: 0)
                ))
            }
            for atom in visibleAtoms where atom.harnessId == h.id {
                addEdge(hid, atom.id, "captured")
            }
        }

        // Apply category filter
        var filtered = rawNodes
        if graphFilter == "Atoms" {
            filtered = rawNodes.filter { $0.category == .atom }
        } else if graphFilter == "Code & Git" {
            filtered = rawNodes.filter { $0.category == .file || $0.category == .errorSig || $0.category == .commit || $0.id == selectedGraphNodeId }
        } else if graphFilter == "Drifted" {
            filtered = rawNodes.filter { $0.freshness.contains("drifted") || $0.freshness == "orphaned" || $0.freshness == "aged" || $0.id == selectedGraphNodeId }
        }

        // Deterministic Fibonacci sphere positioning seeded by sorted node IDs (stable across refreshes!)
        let sorted = filtered.sorted { $0.id < $1.id }
        let n = max(1, sorted.count)
        let goldenAngle = Double.pi * (3.0 - sqrt(5.0))
        var positioned: [KnowledgeGraphNode] = []
        positioned.reserveCapacity(sorted.count)

        for (i, node) in sorted.enumerated() {
            let y = n == 1 ? 0.0 : (1.0 - (Double(i) / Double(n - 1)) * 2.0) * 0.88
            let radius = sqrt(max(0.0, 1.0 - y * y))
            let hashShift = Double(Self.stableHash(node.id) % 100) * 0.0005
            let theta = goldenAngle * Double(i) + hashShift
            let layerScale: Double = node.category == .atom ? 0.82 : 0.94
            let pos = Vec3D(x: cos(theta) * radius * layerScale, y: y * layerScale, z: sin(theta) * radius * layerScale)
            positioned.append(KnowledgeGraphNode(
                id: node.id,
                shortLabel: node.shortLabel,
                title: node.title,
                subtitle: node.subtitle,
                body: node.body,
                category: node.category,
                atomKind: node.atomKind,
                atomId: node.atomId,
                filePath: node.filePath,
                vaultId: node.vaultId,
                ring: node.ring,
                stratumLayer: node.stratumLayer,
                commitOrder: node.commitOrder,
                freshness: node.freshness,
                weight: node.weight,
                tokenCost: node.tokenCost,
                spherePos: pos
            ))
        }

        let validIds = Set(positioned.map(\.id))
        let validEdges = rawEdges.filter { validIds.contains($0.fromId) && validIds.contains($0.toId) }
        return (positioned, validEdges)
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
        recordAudit(command: "memories_briefing", detail: "Exported \(packed.count) connected nodes (\(used) tok)", ok: true)
    }

    func activatedNodeIds(center: String, edges: [KnowledgeGraphEdge], depth: Int) -> Set<String> {
        guard !center.isEmpty else { return [] }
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

    // MARK: - Helpers

    private func recordAudit(command: String, atomId: String = "", detail: String, ok: Bool, errorCode: String = "") {
        auditLogStore.append(AuditEvent(command: command, harness: "desktop", atomId: atomId, detail: detail, ok: ok, errorCode: errorCode))
        liveAuditEvents = Array(auditLogStore.tail(limit: 100).reversed())
    }

    private static func stableHash(_ s: String) -> UInt64 {
        var h: UInt64 = 14695981039346656037
        for b in s.utf8 {
            h ^= UInt64(b)
            h &*= 1099511628211
        }
        return h
    }

    private static func detectRepoRoot() -> URL? {
        if let env = ProcessInfo.processInfo.environment["FERRO_MEMORIES_REPO"],
           !env.isEmpty {
            let u = URL(fileURLWithPath: env)
            if FileManager.default.fileExists(atPath: u.appendingPathComponent(".git").path) { return u }
        }
        var cur = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        for _ in 0..<6 {
            if FileManager.default.fileExists(atPath: cur.appendingPathComponent(".git").path) {
                return cur
            }
            let parent = cur.deletingLastPathComponent()
            if parent.path == cur.path { break }
            cur = parent
        }
        return nil
    }

    private static func describeCoreMlStatus(modelId: String) -> String {
        let embedder = CoreMlMlxEmbedder(modelId: modelId)
        switch embedder.status() {
        case .notDownloaded: return "Not downloaded · ready to fetch (\(embedder.spec.approximateSizeMB) MB)"
        case .ready(let path, let format): return "Ready on disk (\(format)): \(URL(fileURLWithPath: path).lastPathComponent)"
        case .loaded(let path): return "Loaded CoreML: \(URL(fileURLWithPath: path).lastPathComponent)"
        case .checksumFailed(let expected, let actual): return "Checksum mismatch (\(expected.prefix(8)) != \(actual.prefix(8)))"
        case .invalidPath: return "Invalid model path"
        }
    }

    private static func detectPluginLockstepLabel(repoRoot: URL?) -> String {
        guard let repo = repoRoot else { return "v\(FerroMemoriesConstants.version) · Standalone build" }
        let manifestPaths = [
            "plugin/plugin.json",
            "plugin/.claude-plugin/plugin.json",
            "plugin/.codex-plugin/plugin.json",
            "plugin/.gemini-extension/gemini-extension.json",
            "plugin/opencode-plugin/package.json",
        ]
        var checked = 0
        var matching = 0
        for rel in manifestPaths {
            let url = repo.appendingPathComponent(rel)
            guard let data = try? Data(contentsOf: url),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let ver = obj["version"] as? String else { continue }
            checked += 1
            if ver == FerroMemoriesConstants.version { matching += 1 }
        }
        guard checked > 0 else { return "v\(FerroMemoriesConstants.version) · Standalone build" }
        return "Plugin Lockstep: v\(FerroMemoriesConstants.version) (\(matching)/\(checked) manifests)"
    }

    nonisolated private static func loadHelpLlmsText(repoRoot: URL?) -> String {
        var candidates: [String] = []
        if let res = Bundle.main.resourceURL?.appendingPathComponent("ferro-memories").path {
            candidates.append(res)
        }
        if let repo = repoRoot {
            candidates.append(repo.appendingPathComponent("plugin/runtime/ferro-memories").path)
            candidates.append(repo.appendingPathComponent("hosts/macos-swiftui/.build/debug/ferro-memories").path)
            candidates.append(repo.appendingPathComponent("hosts/macos-swiftui/.build/release/ferro-memories").path)
        }
        for bin in candidates where FileManager.default.isExecutableFile(atPath: bin) {
            if let out = try? SubprocessRunner.run(executable: URL(fileURLWithPath: bin), arguments: ["help", "--llms"], timeoutSeconds: 2.0),
               out.exitCode == 0 {
                let text = out.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { return text }
            }
        }
        return HelpCatalog.helpLlmsString()
    }

    // MARK: - Pure-Ferro MVU Core Subprocess (`ferro-memories-core`)

    private func resolveCoreBinaryPath() -> String? {
        if let env = ProcessInfo.processInfo.environment["FERRO_MEMORIES_CORE_BIN"],
           FileManager.default.isExecutableFile(atPath: env) { return env }
        if let res = Bundle.main.resourceURL?.appendingPathComponent("ferro-memories-core").path,
           FileManager.default.isExecutableFile(atPath: res) { return res }
        if let repo = repoRootURL {
            let local = repo.appendingPathComponent(".build/ferro-memories-core").path
            if FileManager.default.isExecutableFile(atPath: local) { return local }
        }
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

    private func syncCoreState() {
        let st = store.statusSnapshot()
        sendCoreJSON([
            "op": "sync_state",
            "atoms_count": st.atomsCount,
            "airlock_pending": st.airlockPendingCount,
            "episodes_count": st.episodesCount,
            "redactions_applied": st.redactionsApplied,
            "embedder_tier": st.activeEmbedder,
        ])
    }

    private func sendCoreCommand(_ dict: [String: String]) {
        sendCoreJSON(dict)
    }

    private func sendCoreJSON(_ dict: [String: Any]) {
        guard let stdin = coreStdin,
              let data = try? JSONSerialization.data(withJSONObject: dict),
              var line = String(data: data, encoding: .utf8) else { return }
        line.append("\n")
        try? stdin.write(contentsOf: Data(line.utf8))
    }
}
