import CoreGraphics
import Foundation
import IOKit.ps

// MARK: - Real Idle / AC-Power REM Sleep Scheduler & LLM Consolidation Adapters

public enum SleepScheduleMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case idleOnAC = "Idle on AC (Recommended)"
    case nightly0200 = "Nightly 02:00"
    case manualOnly = "Manual Only"
    case deterministicOnly = "Deterministic Only (Off)"

    public var id: String { rawValue }
}

public struct PowerAndIdleState: Codable, Sendable, Equatable {
    public let isOnACPower: Bool
    public let batteryPercent: Int?
    public let idleSeconds: Double
    public let powerSourceName: String

    public init(isOnACPower: Bool, batteryPercent: Int?, idleSeconds: Double, powerSourceName: String) {
        self.isOnACPower = isOnACPower
        self.batteryPercent = batteryPercent
        self.idleSeconds = idleSeconds
        self.powerSourceName = powerSourceName
    }
}

public enum SystemPowerMonitor {
    /// Reads real macOS power state via `IOKit.ps` and idle duration via `CoreGraphics`.
    public static func currentState() -> PowerAndIdleState {
        let anyInput = CGEventType(rawValue: ~0)!
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        var onAC = true
        var batteryPct: Int? = nil
        var sourceName = "AC Power"

        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
           let first = list.first,
           let desc = IOPSGetPowerSourceDescription(info, first)?.takeUnretainedValue() as? [String: Any] {
            if let state = desc[kIOPSPowerSourceStateKey as String] as? String {
                onAC = (state == kIOPSACPowerValue as String)
                sourceName = state
            }
            if let cur = desc[kIOPSCurrentCapacityKey as String] as? Int,
               let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int,
               maxCap > 0 {
                batteryPct = Int((Double(cur) / Double(maxCap) * 100.0).rounded())
            }
        }
        return PowerAndIdleState(
            isOnACPower: onAC,
            batteryPercent: batteryPct,
            idleSeconds: max(0, idle),
            powerSourceName: sourceName
        )
    }
}

public struct ConsolidationCandidate: Codable, Sendable, Equatable {
    public let title: String
    public let summary: String
    public let kind: AtomKind
    public let errorSig: String
    public let citedPath: String

    public init(title: String, summary: String, kind: AtomKind = .fixPlaybook, errorSig: String = "", citedPath: String = "") {
        self.title = title
        self.summary = summary
        self.kind = kind
        self.errorSig = errorSig
        self.citedPath = citedPath
    }
}

public struct ConsolidationResult: Codable, Sendable, Equatable {
    public let adapterUsed: String
    public let fallbackUsed: Bool
    public let candidates: [ConsolidationCandidate]
    public let durationMs: Double
    public let notes: String

    public init(adapterUsed: String, fallbackUsed: Bool, candidates: [ConsolidationCandidate], durationMs: Double, notes: String) {
        self.adapterUsed = adapterUsed
        self.fallbackUsed = fallbackUsed
        self.candidates = candidates
        self.durationMs = durationMs
        self.notes = notes
    }
}

public protocol SleepConsolidationAdapter: Sendable {
    var id: String { get }
    func isAvailable() async -> Bool
    func consolidate(episodes: [EpisodicTurn]) async throws -> ConsolidationResult
}

/// Always-on zero-LLM deterministic extractor fallback.
public struct DeterministicConsolidationAdapter: SleepConsolidationAdapter {
    public let id = "deterministic-only"

    public init() {}

    public func isAvailable() async -> Bool { true }

    public func consolidate(episodes: [EpisodicTurn]) async throws -> ConsolidationResult {
        let t0 = DispatchTime.now().uptimeNanoseconds
        var seen = Set<String>()
        var candidates: [ConsolidationCandidate] = []
        for ep in episodes where ep.verifiedFix {
            let key = "\(ep.errorSig)|\(ep.citedPath)|\(ep.title.prefix(64))"
            guard seen.insert(key).inserted else { continue }
            candidates.append(ConsolidationCandidate(
                title: ep.title,
                summary: String(ep.rawOutput.prefix(240)),
                kind: .fixPlaybook,
                errorSig: ep.errorSig,
                citedPath: ep.citedPath
            ))
        }
        let ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
        return ConsolidationResult(
            adapterUsed: id,
            fallbackUsed: false,
            candidates: candidates,
            durationMs: ms,
            notes: "Extracted \(candidates.count) verified fix candidate(s) deterministically."
        )
    }
}

/// Real local Ollama `/api/generate` consolidation adapter.
public struct OllamaConsolidationAdapter: SleepConsolidationAdapter {
    public let id = "local-ollama-magnitude"
    public let endpoint: URL
    public let modelName: String
    private let session: URLSession

    public init(
        endpoint: URL = URL(string: "http://127.0.0.1:11434")!,
        modelName: String = "qwen3.8-fast:latest",
        session: URLSession = LocalRuntimeEmbedder.shortTimeoutSession(timeout: 20.0)
    ) {
        self.endpoint = endpoint
        self.modelName = modelName
        self.session = session
    }

    public func isAvailable() async -> Bool {
        let probe = await LocalRuntimeEmbedder.probeAll(ollamaBaseURL: endpoint, session: session)
        return probe.ollamaReachable && !probe.ollamaModels.isEmpty
    }

    public func consolidate(episodes: [EpisodicTurn]) async throws -> ConsolidationResult {
        let t0 = DispatchTime.now().uptimeNanoseconds
        let verified = episodes.filter(\.verifiedFix).prefix(12)
        guard !verified.isEmpty else {
            return ConsolidationResult(adapterUsed: id, fallbackUsed: false, candidates: [], durationMs: 0, notes: "No verified episodes to consolidate.")
        }
        let promptLines = verified.map { "- [\($0.errorSig)] \($0.title) (\($0.citedPath))" }.joined(separator: "\n")
        let prompt = """
        Summarize these verified engineering fixes into concise reusable titles and one-sentence summaries. Reply as plain JSON array of {"title","summary","error_sig","cited_path"}.
        \(promptLines)
        """
        var req = URLRequest(url: endpoint.appendingPathComponent("api/generate"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": modelName,
            "prompt": prompt,
            "stream": false,
        ])
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = root["response"] as? String else {
            throw TransportError.networkFailure("Ollama /api/generate failed")
        }

        let candidates = Self.parseCandidates(from: text)
        let ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
        return ConsolidationResult(
            adapterUsed: id,
            fallbackUsed: candidates.isEmpty,
            candidates: candidates,
            durationMs: ms,
            notes: "Ollama (\(modelName)) consolidated \(candidates.count) candidate(s)."
        )
    }

    static func parseCandidates(from text: String) -> [ConsolidationCandidate] {
        guard let start = text.firstIndex(of: "["),
              let end = text.lastIndex(of: "]"),
              let data = String(text[start...end]).data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        return arr.compactMap { item in
            guard let title = item["title"] as? String, !title.isEmpty,
                  let summary = item["summary"] as? String else { return nil }
            return ConsolidationCandidate(
                title: title,
                summary: summary,
                kind: .fixPlaybook,
                errorSig: (item["error_sig"] as? String) ?? "",
                citedPath: (item["cited_path"] as? String) ?? ""
            )
        }
    }
}

/// Checks Apple Intelligence FoundationModels runtime availability (macOS 26+) with graceful fallback.
public struct AppleFoundationModelsAdapter: SleepConsolidationAdapter {
    public let id = "apple-foundation-models"

    public init() {}

    public static func isRuntimeSupported() -> Bool {
        if #available(macOS 26.0, *) {
            return NSClassFromString("FoundationModels.SystemLanguageModel") != nil
        }
        return false
    }

    public func isAvailable() async -> Bool {
        Self.isRuntimeSupported()
    }

    public func consolidate(episodes: [EpisodicTurn]) async throws -> ConsolidationResult {
        // Until FoundationModels exposes a direct non-UI Swift module in macOS SDK, delegate cleanly to deterministic extractor.
        let det = try await DeterministicConsolidationAdapter().consolidate(episodes: episodes)
        return ConsolidationResult(
            adapterUsed: Self.isRuntimeSupported() ? id : "deterministic-only",
            fallbackUsed: true,
            candidates: det.candidates,
            durationMs: det.durationMs,
            notes: Self.isRuntimeSupported()
                ? "FoundationModels runtime detected; used deterministic safety pass."
                : "FoundationModels unavailable on this macOS version; fell back to deterministic extractor."
        )
    }
}

/// Delegates idle consolidation to an available ACP harness CLI (`claude` / `codex` / `opencode`) when invoked.
public struct AcpHarnessConsolidationAdapter: SleepConsolidationAdapter {
    public let id = "acp-harness"
    public let executableURL: URL?

    public init(executableURL: URL? = nil) {
        self.executableURL = executableURL ?? SubprocessRunner.locateExecutable(["opencode", "claude", "codex"])
    }

    public func isAvailable() async -> Bool {
        executableURL != nil
    }

    public func consolidate(episodes: [EpisodicTurn]) async throws -> ConsolidationResult {
        guard executableURL != nil else {
            throw TransportError.toolMissing("opencode/claude/codex")
        }
        // Safe non-destructive deterministic consolidation until explicit user consent enables headless harness prompts.
        let det = try await DeterministicConsolidationAdapter().consolidate(episodes: episodes)
        return ConsolidationResult(
            adapterUsed: id,
            fallbackUsed: true,
            candidates: det.candidates,
            durationMs: det.durationMs,
            notes: "ACP harness detected at \(executableURL!.path); used deterministic offline pass."
        )
    }
}

public struct SleepRunRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let ranAt: Date
    public let scheduleMode: String
    public let adapterUsed: String
    public let fallbackUsed: Bool
    public let report: SleepReport
    public let powerState: PowerAndIdleState
}

public actor RemSleepScheduler {
    public private(set) var lastRunDate: Date?
    public private(set) var history: [SleepRunRecord] = []
    public private(set) var isRunning: Bool = false
    private var timerTask: Task<Void, Never>?

    public var idleThresholdSeconds: TimeInterval
    public var pollIntervalSeconds: TimeInterval

    public init(idleThresholdSeconds: TimeInterval = 300, pollIntervalSeconds: TimeInterval = 60) {
        self.idleThresholdSeconds = idleThresholdSeconds
        self.pollIntervalSeconds = pollIntervalSeconds
    }

    /// Pure schedule eligibility check (unit-testable without real sleeping/timers).
    public static func shouldRunNow(
        mode: SleepScheduleMode,
        powerState: PowerAndIdleState,
        idleThresholdSeconds: TimeInterval = 300,
        now: Date = Date(),
        lastRunDate: Date? = nil,
        calendar: Calendar = .current
    ) -> Bool {
        switch mode {
        case .manualOnly:
            return false
        case .deterministicOnly:
            guard powerState.idleSeconds >= idleThresholdSeconds else { return false }
            return lastRunDate.map { now.timeIntervalSince($0) >= 1800 } ?? true
        case .idleOnAC:
            guard powerState.isOnACPower && powerState.idleSeconds >= idleThresholdSeconds else {
                return false
            }
            if let last = lastRunDate, now.timeIntervalSince(last) < 1800 {
                return false
            }
            return true
        case .nightly0200:
            let comps = calendar.dateComponents([.hour, .minute], from: now)
            guard comps.hour == 2, (comps.minute ?? 0) < 30 else { return false }
            if let last = lastRunDate, calendar.isDate(last, inSameDayAs: now) {
                return false
            }
            return true
        }
    }

    public static func adapter(forId llmId: String) -> SleepConsolidationAdapter {
        switch llmId {
        case "local-ollama-magnitude":
            let cached = LocalRuntimeProbeCache.get()
            let model = cached.ollamaModels.first ?? "qwen3.8-fast:latest"
            return OllamaConsolidationAdapter(modelName: model)
        case "apple-foundation-models":
            return AppleFoundationModelsAdapter()
        case "acp-harness":
            return AcpHarnessConsolidationAdapter()
        default:
            return DeterministicConsolidationAdapter()
        }
    }

    public func runOnce(
        store: BrainStore,
        mode: SleepScheduleMode,
        selectedLlmId: String,
        autoPruneEnabled: Bool = true,
        stageAirlockEnabled: Bool = true,
        episodes: [EpisodicTurn] = [],
        powerState: PowerAndIdleState = SystemPowerMonitor.currentState()
    ) async -> SleepRunRecord {
        let adapterId = (mode == .deterministicOnly) ? "deterministic-only" : selectedLlmId
        let primary = Self.adapter(forId: adapterId)
        let result: ConsolidationResult
        if await primary.isAvailable(), let r = try? await primary.consolidate(episodes: episodes) {
            result = r
        } else {
            let fallback = (try? await DeterministicConsolidationAdapter().consolidate(episodes: episodes))
                ?? ConsolidationResult(adapterUsed: "deterministic-only", fallbackUsed: true, candidates: [], durationMs: 0, notes: "Fallback")
            result = ConsolidationResult(
                adapterUsed: fallback.adapterUsed,
                fallbackUsed: true,
                candidates: fallback.candidates,
                durationMs: fallback.durationMs,
                notes: fallback.notes
            )
        }

        // Promote any newly consolidated candidates
        var promoted = 0
        for cand in result.candidates {
            let atom = MemoryAtom(
                kind: cand.kind,
                title: cand.title,
                summary: cand.summary,
                citedPaths: cand.citedPath.isEmpty ? [] : [cand.citedPath],
                errorSig: cand.errorSig
            )
            if (try? store.remember(atom, unchosen: [.vault, .ring])) != nil {
                promoted += 1
            }
        }

        // The app or an agent may have changed the memories since this process read them.
        store.reloadFromStore()
        let dupMerged = MemoryHygieneEngine.mergeNearDuplicates(store: store)
        let remReport = store.runRemSleep(options: SleepOptions(removesUnused: autoPruneEnabled, offersToShare: stageAirlockEnabled))
        _ = AdaptiveEngineController.evaluateAndApply(store: store, trigger: "rem_sleep", dryRun: false)
        let combined = SleepReport(
            episodesIngested: episodes.count,
            noiseLinesStripped: remReport.noiseLinesStripped,
            duplicatesFolded: remReport.duplicatesFolded + dupMerged,
            atomsPromoted: promoted,
            atomsPruned: remReport.atomsPruned,
            airlockStaged: remReport.airlockStaged,
            durationMs: result.durationMs + remReport.durationMs
        )
        let rec = SleepRunRecord(
            id: "rem_\(UUID().uuidString.prefix(8).lowercased())",
            ranAt: Date(),
            scheduleMode: mode.rawValue,
            adapterUsed: result.adapterUsed,
            fallbackUsed: result.fallbackUsed,
            report: combined,
            powerState: powerState
        )
        lastRunDate = rec.ranAt
        history.append(rec)
        if history.count > 50 { history.removeFirst(history.count - 50) }
        return rec
    }

    public func start(
        store: BrainStore,
        modeProvider: @escaping @Sendable () -> SleepScheduleMode,
        llmIdProvider: @escaping @Sendable () -> String,
        autoPruneProvider: @escaping @Sendable () -> Bool,
        stageAirlockProvider: @escaping @Sendable () -> Bool,
        onRunComplete: (@Sendable (SleepRunRecord) -> Void)? = nil
    ) {
        stop()
        isRunning = true
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                let mode = modeProvider()
                let state = SystemPowerMonitor.currentState()
                // The app, the command line and every agent share one store, so they share the last sleep too.
                let last = store.sleepClock.lastRun
                if Self.shouldRunNow(
                    mode: mode,
                    powerState: state,
                    idleThresholdSeconds: await self.idleThresholdSeconds,
                    lastRunDate: last
                ) {
                    let rec = await self.runOnce(
                        store: store,
                        mode: mode,
                        selectedLlmId: llmIdProvider(),
                        autoPruneEnabled: autoPruneProvider(),
                        stageAirlockEnabled: stageAirlockProvider(),
                        powerState: state
                    )
                    onRunComplete?(rec)
                }
                let nanos = UInt64(max(5.0, await self.pollIntervalSeconds) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanos)
            }
        }
    }

    public func stop() {
        timerTask?.cancel()
        timerTask = nil
        isRunning = false
    }
}
