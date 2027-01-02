import AppKit
import FerroMemoriesKit
import Foundation
import Observation

public enum OverviewTab: String, CaseIterable, Identifiable, Sendable {
    case memories = "Memories"
    case assistant = "Assistant"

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
        case .graph: return "Map"
        case .search: return "Search"
        case .activitySleep: return "Activity & Sleep"
        case .synapse: return "Sharing"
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
        case "graph", "map": return .graph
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
    let appearance: AppAppearance
    var coreAuditOk: Bool = true
    var statusBanner: String = ""

    // Overview + Remember / Edit / Supersede / Forget Atom CRUD
    var overviewTab: OverviewTab = .memories
    var settingsTab: SettingsTab = .workspace
    var overviewKindFilter: String = "All"
    var selectedOverviewAtomId: String?
    /// The form open on the home screen. One value, so two forms can never be open at once.
    enum HomeForm: Equatable {
        case remember
        case edit(String)
        case replace(String)
        case forget(String)
    }
    var homeForm: HomeForm?
    var rememberTitle: String = ""
    var rememberSummary: String = ""
    var rememberKind: AtomKind = .fixPlaybook
    var rememberVault: String = "helms-ai"
    var rememberRing: TrustRing = .ring2Team
    var rememberPath: String = ""
    var rememberErrorSig: String = ""

    // Edit Atom State
    var editTitle: String = ""
    var editSummary: String = ""
    var editKind: AtomKind = .fixPlaybook
    var editRing: TrustRing = .ring2Team
    var editVault: String = "helms-ai"
    var editCitedPathsText: String = ""
    var editErrorSig: String = ""

    // Supersede Atom State
    var supersedeTitle: String = ""
    var supersedeSummary: String = ""
    var supersedeKind: AtomKind = .architecture

    // Forget Confirmation State

    // Rulebook Graduation Confirmation State
    var graduateResultSummary: String = ""
    var graduatePreviewAtomId: String?

    // The project map
    var mapProject: String = ""
    var mapFilter: ProjectMap.Filter = .all
    var mapSelectedPath: String?
    private(set) var trackedFiles: [String] = []

    // Working Context & Search
    var workingContext: WorkingContext
    var activeLens: ContextLens = .auto
    var searchQuery: String = ""
    var budgetTokensDouble: Double = 600
    var searchResponse: SearchResponse
    var selectedHitId: String?
    /// Every memory that matches the question, without a token budget.
    private(set) var searchMatches: [SearchHit] = []
    /// How many more memories match outside the chosen lens.
    private(set) var searchElsewhere = 0
    /// Whether Apple's model still looks for memories with the same meaning.
    private(set) var isLookingForMeaning = false
    private let meaningSearch = MeaningSearch.onThisMac()
    private var meaningTask: Task<Void, Never>?
    private var meaningAnswer: (asked: MeaningQuestion, response: SearchResponse)?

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
    private(set) var sleepClock = SleepClock()
    @ObservationIgnored private var lastRecordedQuery = ""
    var selectedRemovedId: String?
    var liveIngestEvents: [IngestEvent] = []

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
    var enabledTransports: Set<SynapseTransportKind> = [.gitRef] {
        didSet { persistPreferencesIfReady() }
    }
    var transportHealth: [SynapseTransportKind: TransportHealthStatus] = [:]
    var sharingOutcomes: [SharingOutcome] = []
    var showConnections = false
    var storedPeers: [StoredPeerRecord] = []

    // Vaults & Rule Simulator + Layer 3 Rule CRUD + Layer 2 Disk Readout
    var repoPolicyFile: RepoPolicyFile?
    var ruleDraft: RuleDraft?
    var ruleToDelete: VaultsPresentation.Rule?
    private(set) var vaultsPresentation = VaultsPresentation(router: .default, atoms: [], outsideRules: 0)
    /// The vault that the "one vault" and "isolated" lenses show.
    private var chosenVault: String?

    // Harnesses, Smart Auto-Detect Embedders, CoreML & Keychain BYO Keys
    var detectedHarnesses: [DetectedHarnessItem] = SmartAutoDetect.detectHarnesses()
    var selectedHarnessId: String = ""
    var harnessInstallMcp: Bool = true
    var harnessInstallSkill: Bool = true
    var harnessInstallHook: Bool = true
    var harnessBackups: [URL] = []
    var harnessStatusMessage: String = ""
    var embedders: [EmbedderOption] = SmartAutoDetect.detectEmbedders()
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
        self.appearance = AppAppearance(selection: .init(preferenceID: prefs.themeId))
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
        }

        // Initial live queries (zero seeded data!)
        let initialSearch = brainStore.search(query: "", context: liveCtx, lens: brainStore.activeLens, budgetTokens: 600)
        self.searchResponse = initialSearch
        self.selectedHitId = initialSearch.hits.first?.id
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

    var sentCopies: Set<String> {
        _ = dataRevision
        return store.sentCopies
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
        let activeVault = lensVault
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

        // A memory whose file changed while the app was closed must not show as up to date
        if let root = repoRootURL {
            let brain = store
            Task.detached(priority: .utility) { [weak self] in
                guard GitFreshnessEngine.refreshGitFreshness(store: brain, repoRoot: root) != nil else { return }
                await MainActor.run { [weak self] in self?.refreshFromStore() }
            }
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
        sleepClock = store.sleepClock
        liveAuditEvents = Array(auditLogStore.tail(limit: 100).reversed())
        storedPeers = store.peers()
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
        if activePillar == .vaults { refreshVaults() }
        runSearch()
        syncCoreState()
        onTrayChanged?()
    }

    private func applyExternalPreferences() {
        applyingRemotePrefs = true
        defer { applyingRemotePrefs = false }
        let p = preferencesStore.current
        appearance.select(.init(preferenceID: p.themeId))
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
            themeId: appearance.selection.preferenceID,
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

    func selectTheme(_ selection: ThemeSelection) {
        appearance.select(selection)
        persistPreferencesIfReady()
    }

    func syncThemeToCore() {
        sendCoreCommand(["op": "theme", "theme_id": appearance.style.id])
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

    private struct MeaningQuestion: Equatable {
        let query: String
        let lens: ContextLens
        let vault: String
        let budget: Int
        let atoms: [MemoryAtom]
    }

    /// Shows the word matches at once. The memories with the same meaning follow when the person stops typing.
    private func addMeaning(vault: String) {
        meaningTask?.cancel()
        isLookingForMeaning = false
        guard let meaningSearch, MeaningSearch.isQuestion(searchQuery) else { return }
        let asked = MeaningQuestion(query: searchQuery, lens: activeLens, vault: vault, budget: Int(budgetTokensDouble), atoms: atoms)
        if let meaningAnswer, meaningAnswer.asked == asked {
            searchResponse = meaningAnswer.response
            return
        }
        isLookingForMeaning = true
        let store = store, context = workingContext
        meaningTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            let response = await meaningSearch.search(
                store, query: asked.query, context: context, lens: asked.lens, activeVault: asked.vault, budgetTokens: asked.budget
            )
            guard let self, !Task.isCancelled else { return }
            self.meaningAnswer = (asked, response)
            self.searchResponse = response
            self.isLookingForMeaning = false
        }
    }

    func runSearch() {
        let vault = lensVault
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        searchResponse = store.search(
            query: searchQuery,
            context: workingContext,
            lens: activeLens,
            activeVault: vault,
            budgetTokens: Int(budgetTokensDouble)
        )
        func matches(_ lens: ContextLens) -> [SearchHit] {
            store.search(query: searchQuery, context: workingContext, lens: lens, activeVault: vault, budgetTokens: .max).hits
        }
        searchMatches = matches(activeLens)
        // Every refresh repeats the search, but the person asked only once.
        if servicesStarted && !trimmedQuery.isEmpty && trimmedQuery != lastRecordedQuery {
            lastRecordedQuery = trimmedQuery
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
        // An isolated vault stays apart, so nothing outside it is counted or offered.
        searchElsewhere = searchMatches.isEmpty && activeLens != .isolated ? matches(.auto).count : 0
        addMeaning(vault: vault)
    }

    func openInOverview(_ atom: MemoryAtom) {
        overviewKindFilter = "All"
        selectedOverviewAtomId = atom.id
        selectPillar(.overview)
    }

    func copyText(_ text: String, done: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        statusBanner = done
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
        statusBanner = "Briefing copied"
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
            let stored = try store.remember(atom, repoRoot: repoRootURL, unchosen: [.vault])
            selectedOverviewAtomId = stored.id
            rememberTitle = ""
            rememberSummary = ""
            rememberPath = ""
            rememberErrorSig = ""
            homeForm = nil
            statusBanner = "Saved “\(stored.title)”"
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
        homeForm = .edit(atom.id)
        editTitle = atom.title
        editSummary = atom.summary
        editKind = atom.kind
        editRing = atom.ring
        editVault = atom.vaultId
        editCitedPathsText = atom.citedPaths.joined(separator: ", ")
        editErrorSig = atom.errorSig
    }

    func submitEditAtom() {
        guard case let .edit(aid) = homeForm, let existing = store.atom(id: aid) else { return }
        let paths = editCitedPathsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var updated = existing.edited(summary: editSummary.trimmingCharacters(in: .whitespacesAndNewlines))
        updated.title = editTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.kind = editKind
        updated.ring = editRing
        updated.vaultId = editVault.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.citedPaths = paths
        updated.errorSig = editErrorSig.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try store.updateAtom(updated, repoRoot: repoRootURL)
            store.recordUsageSignal(UsageSignalRecord(surface: "ui", eventType: "edit", atomId: aid))
            store.confirmStillCorrect(id: aid, headCommit: headCommit(for: updated))
            homeForm = nil
            statusBanner = "Saved “\(updated.title)”"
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
        homeForm = .replace(atom.id)
        supersedeTitle = ""
        supersedeSummary = ""
        supersedeKind = atom.kind
    }

    func submitSupersedeAtom() {
        guard case let .replace(oldId) = homeForm, let oldAtom = store.atom(id: oldId) else { return }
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
            homeForm = nil
            selectedOverviewAtomId = stored.id
            statusBanner = "Replaced with “\(stored.title)”"
            recordAudit(command: "memories_supersede", atomId: stored.id, detail: "Superseded \(oldId)", ok: true)
            refreshFromStore()
        } catch {
            statusBanner = error.localizedDescription
            recordAudit(command: "memories_supersede", atomId: oldId, detail: error.localizedDescription, ok: false, errorCode: "E_SUPERSEDE_FAILED")
        }
    }

    func confirmForgetAtom() {
        guard case let .forget(aid) = homeForm else { return }
        let removed = store.forget(id: aid)
        homeForm = nil
        if removed {
            store.recordUsageSignal(UsageSignalRecord(surface: "ui", eventType: "forget", atomId: aid))
            if selectedOverviewAtomId == aid { selectedOverviewAtomId = nil }
            statusBanner = "Forgotten"
            recordAudit(command: "memories_forget", atomId: aid, detail: "Deleted local atom", ok: true)
            refreshFromStore()
        }
    }

    /// The open project's commit, or nothing when the memory belongs to another project.
    private func headCommit(for atom: MemoryAtom) -> String {
        guard atom.repoSlug.isEmpty || atom.repoSlug == workingContext.repoSlug else { return "" }
        return GitFreshnessEngine.currentHeadCommit(repoRoot: repoRootURL) ?? ""
    }

    func confirmStillCorrect(_ atom: MemoryAtom) {
        guard store.confirmStillCorrect(id: atom.id, headCommit: headCommit(for: atom)) != nil else { return }
        statusBanner = "Marked “\(atom.title)” as still correct"
        recordAudit(command: "memories_confirm", atomId: atom.id, detail: atom.title, ok: true)
        refreshFromStore()
    }

    /// Reads the file names of the open project, away from the main thread.
    func loadTrackedFiles() {
        guard let root = repoRootURL else { return }
        Task { [weak self] in
            let files = await Task.detached(priority: .userInitiated) { GitFreshnessEngine.trackedFiles(repoRoot: root) }.value
            self?.trackedFiles = files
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
                ? (quarantine ? "Set aside as noise" : "Marked as noise")
                : "Marked as helpful"
            if rating == "helpful" {
                appendAssistantAction(
                    headline: "Marked as helpful",
                    body: "“\(atomTitle)” now ranks higher.",
                    tag: "feedback"
                )
            } else if !quarantine {
                appendAssistantAction(
                    headline: "Marked as noise",
                    body: "“\(atomTitle)” now ranks lower.",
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
            ? "Ranking adapted"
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
        statusBanner = !currentFrozen ? "Ranking stays as it is" : "Ranking adapts again"
        appendAssistantAction(
            headline: !currentFrozen ? "Ranking stays as it is" : "Ranking adapts again",
            body: !currentFrozen
                ? "I keep the ranking steady until you let it adapt again."
                : "I adapt the ranking in small steps while your Mac is idle.",
            tag: "policy"
        )
        recordAudit(command: "memories_tune", detail: "frozen=\(!currentFrozen)", ok: true)
        refreshFromStore()
    }

    func rollbackPolicyRevision() {
        if let restored = AdaptiveEngineController.rollback(store: store) {
            statusBanner = "The last ranking change is undone"
            appendAssistantAction(
                headline: "Undid the last ranking change",
                body: "The earlier ranking is back.",
                tag: "policy"
            )
            recordAudit(command: "memories_tune", detail: "rollback -> rev #\(restored.revision)", ok: true)
        } else {
            statusBanner = "There is no earlier ranking"
        }
        refreshFromStore()
    }

    func runHygieneQuarantineNoise() {
        let beforeCount = hygieneReport.noiseCandidates.count
        let report = MemoryHygieneEngine.quarantineNoise(store: store, dryRun: false)
        let moved = max(0, beforeCount - report.noiseCandidates.count)
        statusBanner = moved > 0 ? "Set aside \(SleepPresentation.count(moved, "memory", "memories")) as noise" : "No noise found"
        recordAudit(command: "memories_hygiene", detail: "quarantined=\(moved)", ok: true)
        refreshFromStore()
    }

    func runHygieneMergeDuplicates() {
        let merged = MemoryHygieneEngine.mergeNearDuplicates(store: store)
        statusBanner = merged > 0 ? "Merged \(SleepPresentation.count(merged, "near copy", "near copies"))" : "No near copies found"
        if merged > 0 {
            appendAssistantAction(
                headline: "Merged \(SleepPresentation.count(merged, "near copy", "near copies"))",
                body: "You can bring each of them back under Activity & Sleep.",
                tag: "hygiene"
            )
        }
        recordAudit(command: "memories_hygiene", detail: "merged=\(merged)", ok: true)
        refreshFromStore()
    }

    func pruneQuarantinedAtom(id: String) {
        if store.pruneQuarantinedAtom(atomId: id) {
            statusBanner = "Deleted for good"
            recordAudit(command: "memories_hygiene", atomId: id, detail: "pruned", ok: true)
            refreshFromStore()
        }
    }

    func pruneAllQuarantined() {
        let count = store.pruneAllQuarantined()
        statusBanner = "Deleted \(SleepPresentation.count(count, "memory", "memories")) for good"
        recordAudit(command: "memories_hygiene", detail: "pruned_all=\(count)", ok: true)
        refreshFromStore()
    }

    func runStorageMaintenanceNow() {
        let maint = store.runMaintenance(optimizeFts: true, checkpointWal: true)
        statusBanner = "Database optimised"
        appendAssistantAction(
            headline: "Database optimised",
            body: "The search index is compact again.",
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

        let vault = lensVault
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
        overviewKindFilter = "All"
        overviewTab = .memories
        _ = store.reinforceAtom(id: atomId)
        store.recordUsageSignal(UsageSignalRecord(surface: "ui_chat", eventType: "get", atomId: atomId))
        selectPillar(.overview)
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
            statusBanner = "Draft rule ready"
            recordAudit(command: "memories_graduate", atomId: atomId, detail: "Drafted preview", ok: true)
        }
    }

    func writeGraduatedRuleToRepo(atomId: String) {
        guard let atom = store.atom(id: atomId) else { return }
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
            statusBanner = "Checked against Git at \(info.headCommit.prefix(7))"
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
        statusBanner = "Sleep finished"
        appendAssistantAction(headline: "Sleep finished", body: SleepPresentation.summary(of: report), tag: "sleep")
        recordAudit(
            command: "memories_sleep",
            detail: "Set aside \(report.atomsPruned), folded \(report.duplicatesFolded), offered \(report.airlockStaged)", ok: true
        )
        sendCoreCommand(["op": "action", "id": "run_sleep"])
        refreshFromStore()
    }

    func bringBack(_ removed: SleepPresentation.Removed) {
        let isBack = store.restoreQuarantinedAtom(atomId: removed.id) != nil
        if isBack { selectedRemovedId = nil }
        statusBanner = isBack ? "“\(removed.title)” is back" : "Couldn't bring back “\(removed.title)”"
        recordAudit(command: "memories_hygiene", atomId: removed.id, detail: isBack ? "Restored" : "Restore failed", ok: isBack, errorCode: isBack ? "" : "E_RESTORE")
        refreshFromStore()
    }

    // MARK: - Synapse Airlock, Pairing QR, Peer Roster & 5 Transports

    /// Approves one copy that the person has read, and opens the next one that waits.
    func approve(_ copy: SharingReview.Copy) {
        guard copy.canApprove, store.approveAirlock(atomHash: copy.id) else { return }
        finishReview(of: copy, "Approved “\(copy.title)”")
    }

    func withdrawApproval(_ copy: SharingReview.Copy) {
        guard store.withdrawApproval(atomHash: copy.id) else { return }
        statusBanner = "“\(copy.title)” waits for review again"
        recordAudit(command: "memories_synapse", detail: "Withdrew \(copy.id.prefix(12))", ok: true)
        refreshFromStore()
    }

    /// Keeps the memory and changes who may read it, so the next sleep doesn't offer it again.
    func keepHere(_ copy: SharingReview.Copy) {
        if var atom = store.atom(id: copy.atomID), copy.canApprove {
            atom.ring = .ring0Subconscious
            guard (try? store.updateAtom(atom)) != nil else {
                statusBanner = "Couldn't change “\(copy.title)”. It still waits for review"
                return
            }
        } else {
            store.rejectAirlock(atomHash: copy.id)
        }
        finishReview(of: copy, "“\(copy.title)” stays on this Mac")
    }

    private func finishReview(of copy: SharingReview.Copy, _ message: String) {
        selectedAirlockHash = nil
        sharingOutcomes = []
        statusBanner = message
        recordAudit(command: "memories_synapse", detail: message, ok: true)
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
                let cloudDir = AppFolders.cloudSync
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

    /// The routes that Send uses, in the order the screen lists them.
    var sharingRoutes: [SynapseTransportKind] { SynapseTransportKind.sendRoutes.filter(enabledTransports.contains) }

    /// Sends the approved copies and says for each route what really happened.
    func sendApproved() {
        let alreadySent = store.sentCopies
        let copies = store.approvedToShare.filter { !alreadySent.contains($0.envelopeHash) }
        let routes = sharingRoutes
        guard !isSyncingSynapse, !copies.isEmpty, !routes.isEmpty else { return }
        isSyncingSynapse = true
        sharingOutcomes = []
        let repo = repoRootURL
        let channel = workingContext.repoSlug.isEmpty ? "personal" : workingContext.repoSlug
        let secrets = keychainStore

        Task.detached { [weak self] in
            var outcomes: [SharingOutcome] = []
            var incomplete: Set<String> = []
            func record(_ result: (SharingOutcome, Set<String>)) {
                outcomes.append(result.0)
                incomplete.formUnion(result.1)
            }
            for route in routes {
                switch route {
                case .gitRef:
                    record(await Self.send(copies, route: route, through: repo.map { GitRefSynapseTransport(repoURL: $0) }))
                case .byoCloud:
                    let transport = (try? NodeIdentity.loadOrCreate(secretStore: secrets)).map { identity in
                        ByoCloudSyncTransport(
                            backend: .localFolder(AppFolders.cloudSync),
                            channel: channel,
                            channelKey: SynapseAEAD.deriveChannelKey(masterSecret: identity.signingKey.rawRepresentation, channel: channel)
                        )
                    }
                    record(await Self.send(copies, route: route, through: transport))
                case .natsAgentBus, .directP2P, .federatedAsk:
                    continue
                }
            }
            let done = outcomes
            let arrived = copies.filter { !incomplete.contains($0.envelopeHash) }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isSyncingSynapse = false
                self.sharingOutcomes = done
                let succeeded = done.allSatisfy(\.succeeded)
                try? self.store.markSent(arrived)
                self.refreshFromStore()
                self.statusBanner = succeeded ? "Sent" : "Some memories were not sent"
                self.recordAudit(
                    command: "memories_synapse", detail: done.map(\.text).joined(separator: "; "),
                    ok: succeeded, errorCode: succeeded ? "" : "E_SHARE_INCOMPLETE"
                )
            }
        }
    }

    private nonisolated static func send(_ copies: [SynapseEnvelope], route: SynapseTransportKind, through transport: (any SynapseTransportProtocol)?) async -> (SharingOutcome, incomplete: Set<String>) {
        var outcome = SharingOutcome(route: route.routeName, verb: route == .byoCloud ? "saved" : "sent")
        var incomplete: Set<String> = []
        for copy in copies {
            switch try? await transport?.publish(copy) {
            case let result?: if result.remoteSynced { outcome.sent += 1; continue } else { outcome.savedHereOnly += 1 }
            case nil: outcome.failed += 1
            }
            incomplete.insert(copy.envelopeHash)
        }
        return (outcome, incomplete)
    }

    // MARK: - Vaults, Layer 2 TOML & Layer 3 RouteRule CRUD

    /// What would happen to a memory about this file in the open project.
    func vaultAnswer(for path: String) -> VaultsPresentation.Answer {
        let slug = workingContext.repoSlug
        let org = slug.split(separator: "/").first.map(String.init) ?? ""
        let router = projectRouter
        return VaultsPresentation.answer(router.routeExplain(path: path, gitOrg: org, branch: workingContext.branch, harness: "desktop", remoteUrl: slug), router: router)
    }

    private var projectRouter: MemoryRouter {
        repoRootURL.map { MemoryRouter.loadWithRepoPolicy(repoRoot: $0, base: store.router) } ?? store.router
    }

    func refreshVaults() {
        vaultsPresentation = VaultsPresentation(router: store.router, atoms: store.atoms, outsideRules: store.memoriesOutsideRules().count)
    }

    func applyVaultRules() {
        let moved = store.applyRules()
        statusBanner = moved == 1 ? "Moved 1 memory closer" : "Moved \(moved) memories closer"
        recordAudit(command: "memories_rules", detail: statusBanner, ok: true)
        refreshFromStore()
    }

    func editRule(id: String) {
        ruleDraft = store.router.userRules.first { $0.id == id }.map(RuleDraft.init)
    }

    func saveRule(_ draft: RuleDraft) {
        guard draft.problem == nil else { return }
        if draft.isNew { store.addRouteRule(draft.rule) } else { _ = store.updateRouteRule(draft.rule) }
        statusBanner = draft.isNew ? "Added the rule" : "Saved the rule"
        ruleDraft = nil
        refreshFromStore()
    }

    func showVault(_ name: String) {
        chosenVault = name
        selectLens(MemoryRouter.isIsolatedVault(name) ? .isolated : .vault)
        selectPillar(.overview)
    }

    /// The vault that the active lens shows, or the one for new memories.
    private var lensVault: String {
        switch activeLens {
        case .isolated:
            if let chosenVault, MemoryRouter.isIsolatedVault(chosenVault) { return chosenVault }
            return store.atoms.first { MemoryRouter.isIsolatedVault($0.vaultId) }?.vaultId ?? "isolated-client"
        case .vault: return chosenVault ?? rememberVault
        default: return rememberVault
        }
    }

    func moveRouteRuleUp(index: Int) {
        guard index > 0 else { return }
        if store.moveRouteRule(from: index, to: index - 1) {
            refreshFromStore()
        }
    }

    func moveRouteRuleDown(index: Int) {
        guard index + 1 < store.router.userRules.count else { return }
        if store.moveRouteRule(from: index, to: index + 1) {
            refreshFromStore()
        }
    }

    func deleteRouteRule(id: String) {
        store.removeRouteRule(id: id)
        refreshFromStore()
        statusBanner = "Deleted the rule"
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
        refreshHarnessBackups()
        refreshRuntimeProbesAsync()
        statusBanner = "Scanned \(detectedHarnesses.count) harnesses & \(embedders.count) embedders"
    }

    func refreshRuntimeProbesAsync() {
        guard !isProbingRuntimes else { return }
        isProbingRuntimes = true
        Task.detached { [weak self] in
            let updatedEmbedders = await SmartAutoDetect.detectEmbeddersAsync()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.embedders = updatedEmbedders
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
        let opts = HarnessInstallOptions(
            includeMcp: harnessInstallMcp,
            includeSkill: harnessInstallSkill,
            includePrimingHook: harnessInstallHook,
            serverCommand: HarnessInstaller.resolveDefaultServerCommand()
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
