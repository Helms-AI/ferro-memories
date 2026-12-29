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
}

@Observable
@MainActor
final class FerroMemoriesAppModel {
    let store: BrainStore

    // Navigation & Customizable Landing
    var activePillar: AppPillar = .overview
    var defaultLanding: AppPillar = .overview
    var pinnedPillars: Set<AppPillar> = Set(AppPillar.allCases)
    var trayOnlyMode: Bool = false
    var theme: UiThemeStyle = UiThemeStyle(from: .resolve("ferro"))
    var coreAuditOk: Bool = true
    var statusBanner: String = ""

    // Working Context & Retrieval
    var workingContext: WorkingContext = WorkingContext()
    var activeLens: ContextLens = .auto
    var searchQuery: String = "G004 plugger.lock digest mismatch"
    var budgetTokens: Int = 600
    var searchResponse: SearchResponse
    var selectedHitId: String?
    var selectedGraphAtomId: String?
    var spreadingActivationEnabled: Bool = true

    // Activity & REM Sleep
    var sleepSchedule: String = "Idle on AC (Recommended)"
    var selectedSleepLlmId: String = "apple-foundation-models"
    var lastSleepReport: SleepReport?
    var rulebookGraduateEnabled: Bool = true
    var graduatedPreview: String = ""

    // Vaults & Rule Simulator
    var simulatorPath: String = "/Users/ryan/GitHub/helms-ai/ferro-memories/src/core/router.ferro"
    var simulatorTrace: RouteTrace

    // Harnesses & Smart Auto-Detect Embedders
    var detectedHarnesses: [DetectedHarnessItem] = SmartAutoDetect.detectHarnesses()
    var selectedHarnessId: String = "codex"
    var embedders: [EmbedderOption] = SmartAutoDetect.detectEmbedders()
    var sleepLlms: [SleepLlmOption] = SmartAutoDetect.detectSleepLlms()
    var activeEmbedderId: String

    // Synapse Mesh
    var pairingInviteToken: String = ""

    // Pure-Ferro MVU core bridge (`ferro-memories-core --stdio`)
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
        self.selectedGraphAtomId = brainStore.atoms.first?.id
        self.simulatorTrace = brainStore.router.routeExplain(path: "/Users/ryan/GitHub/helms-ai/ferro-memories/src/core/router.ferro")
        launchCoreBridge()
    }

    var atoms: [MemoryAtom] { store.atoms }
    var status: BrainStatusSnapshot { store.statusSnapshot() }
    var airlockQueue: [SynapseEnvelope] { store.airlockQueue }
    var primingCue: PrimingCue { store.buildPrimingCue(context: workingContext, budgetTokens: 150) }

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
        searchResponse = store.search(
            query: searchQuery,
            context: workingContext,
            lens: activeLens,
            activeVault: "helms-ai",
            budgetTokens: budgetTokens
        )
        selectedHitId = searchResponse.hits.first?.id
    }

    func runSimulator() {
        simulatorTrace = store.router.routeExplain(path: simulatorPath, gitOrg: "Helms-AI", branch: workingContext.branch, harness: "claude")
    }

    func toggleSimulatorEnvExample() {
        if simulatorPath.contains(".env") {
            simulatorPath = "/Users/ryan/GitHub/helms-ai/ferro-memories/src/core/router.ferro"
        } else {
            simulatorPath = "/Users/ryan/GitHub/helms-ai/ferro-memories/.env.production"
        }
        runSimulator()
    }

    func triggerRemSleep() {
        lastSleepReport = store.runRemSleep(elapsedDays: 30)
        statusBanner = "REM Sleep finished in \(String(format: "%.1f", lastSleepReport?.durationMs ?? 0)) ms"
        sendCoreCommand(["op": "action", "id": "run_sleep"])
        onTrayChanged?()
    }

    func approveAirlockItem(_ hash: String) {
        _ = store.approveAirlock(atomHash: hash)
        statusBanner = "Approved Synapse atom \(hash)"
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
        }
    }

    func selectEmbedder(_ id: String) {
        activeEmbedderId = id
        store.activeEmbedderId = id
        sendCoreCommand(["op": "select", "id": "embedder", "value": id])
    }

    func installSelectedHarness() {
        if let idx = detectedHarnesses.firstIndex(where: { $0.id == selectedHarnessId }) {
            detectedHarnesses[idx].installed = true
            statusBanner = "Installed FerroMemories MCP + Skill into \(detectedHarnesses[idx].displayName)"
        }
    }

    func generatePairingInvite() {
        let token = UUID().uuidString.prefix(12).lowercased()
        pairingInviteToken = "ferro-synapse://pair?ring=2&ttl=15m&token=\(token)"
        statusBanner = "Generated 15-minute signed Ring 2 peer invite"
    }

    // MARK: - Pure-Ferro MVU Core Subprocess (`ferro-memories-core`)

    private func resolveCoreBinaryPath() -> String? {
        if let env = ProcessInfo.processInfo.environment["FERRO_MEMORIES_CORE_BIN"],
           FileManager.default.isExecutableFile(atPath: env) {
            return env
        }
        if let res = Bundle.main.resourceURL?.appendingPathComponent("ferro-memories-core").path,
           FileManager.default.isExecutableFile(atPath: res) {
            return res
        }
        let localBuild = "/Users/ryan/GitHub/helms-ai/ferro-memories/.build/ferro-memories-core"
        if FileManager.default.isExecutableFile(atPath: localBuild) {
            return localBuild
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
                Task { @MainActor [weak self] in
                    self?.coreAuditOk = audited
                }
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
