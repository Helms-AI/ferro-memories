import Foundation

// MARK: - Intelligence Engine Streaming Learning Console & Filtered Live Hippocampus

public enum IntelligenceConsoleRole: String, Codable, Sendable, Equatable {
    case engine
    case user
    case learning
}

public struct CitedMemoryRef: Codable, Sendable, Equatable, Identifiable {
    public let atomId: String
    public let title: String
    public let kind: AtomKind
    public let freshness: String
    public let saliencePct: Int
    public let citedPath: String
    public let score: Double

    public var id: String { atomId }

    public init(
        atomId: String,
        title: String,
        kind: AtomKind,
        freshness: String,
        saliencePct: Int,
        citedPath: String,
        score: Double
    ) {
        self.atomId = atomId
        self.title = title
        self.kind = kind
        self.freshness = freshness
        self.saliencePct = saliencePct
        self.citedPath = citedPath
        self.score = score
    }
}

public struct IntelligenceConsoleMessage: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let role: IntelligenceConsoleRole
    public let timestamp: Date
    public var headline: String
    public var body: String
    public var citations: [CitedMemoryRef]
    public var intentTag: String
    public var isStreaming: Bool
    public var suggestedAction: String?

    public init(
        id: String = "msg_\(UUID().uuidString.prefix(10).lowercased())",
        role: IntelligenceConsoleRole,
        timestamp: Date = Date(),
        headline: String,
        body: String,
        citations: [CitedMemoryRef] = [],
        intentTag: String = "",
        isStreaming: Bool = false,
        suggestedAction: String? = nil
    ) {
        self.id = id
        self.role = role
        self.timestamp = timestamp
        self.headline = headline
        self.body = body
        self.citations = citations
        self.intentTag = intentTag
        self.isStreaming = isStreaming
        self.suggestedAction = suggestedAction
    }
}

public struct MemoryDialogueResponse: Codable, Sendable, Equatable {
    public let headline: String
    public let body: String
    public let citations: [CitedMemoryRef]
    public let intentTag: String
    public let usedLocalLlm: Bool
    public let latencyMs: Double
    public let suggestedAction: String?

    public init(
        headline: String,
        body: String,
        citations: [CitedMemoryRef],
        intentTag: String,
        usedLocalLlm: Bool,
        latencyMs: Double,
        suggestedAction: String? = nil
    ) {
        self.headline = headline
        self.body = body
        self.citations = citations
        self.intentTag = intentTag
        self.usedLocalLlm = usedLocalLlm
        self.latencyMs = latencyMs
        self.suggestedAction = suggestedAction
    }
}

public enum HippocampusFilterMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case importantOnly = "Important Only"
    case promotedOnly = "Promoted Only"
    case allEvents = "All Events"
    case noiseFolded = "Noise Folded"

    public var id: String { rawValue }
}

public struct HippocampusDisplayItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let timestamp: Date
    public let harnessId: String
    public let headline: String
    public let detail: String
    public let tag: String
    public let statusLabel: String
    public let isNoise: Bool
    public let atomId: String?

    public init(
        id: String,
        timestamp: Date,
        harnessId: String,
        headline: String,
        detail: String,
        tag: String,
        statusLabel: String,
        isNoise: Bool,
        atomId: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.harnessId = harnessId
        self.headline = headline
        self.detail = detail
        self.tag = tag
        self.statusLabel = statusLabel
        self.isNoise = isNoise
        self.atomId = atomId
    }
}

public enum MemoryDialogueEngine {
    public static func makeCitation(from atom: MemoryAtom, score: Double = 1.0, store: BrainStore) -> CitedMemoryRef {
        let sal = store.salience(for: atom.id)?.salience ?? atom.synapticWeight
        return CitedMemoryRef(
            atomId: atom.id,
            title: atom.title,
            kind: atom.kind,
            freshness: atom.freshnessText,
            saliencePct: Int((sal * 100.0).rounded()),
            citedPath: atom.citedPaths.first ?? "",
            score: score
        )
    }

    /// Initial first-person briefing built strictly from real store state.
    public static func buildInitialBriefing(store: BrainStore) -> [IntelligenceConsoleMessage] {
        let st = store.statusSnapshot()
        let hyg = store.auditHygiene()
        let tel = AdaptiveEngineController.analyzeTelemetry(store: store)
        let policy = store.activeTuningPolicy()
        let rev = store.activePolicyRevision()?.revision ?? 0

        if st.atomsCount == 0 {
            return [
                IntelligenceConsoleMessage(
                    role: .engine,
                    headline: "Watching & ready to learn",
                    body: "I don't have any high-signal memories stored yet. As you work in Claude Code, Codex, Antigravity, OpenCode, or Cursor, I'll strip out noisy logs, narrate what I learn right here, and answer questions grounded in your verified memories.",
                    intentTag: "onboarding"
                ),
            ]
        }

        let flaggedNoise = hyg.noiseCandidates.count
        let flaggedDups = hyg.duplicateClusters.reduce(0) { $0 + max(0, $1.count - 1) }
        let usableAtoms = store.atoms
            .filter { $0.supersededBy == nil && isUsableAtom($0, policy: policy, patterns: store.listLearnedNoisePatterns(activeOnly: true)) }
            .sorted { $0.createdAt > $1.createdAt }
        let topCitations = usableAtoms.prefix(3).map { makeCitation(from: $0, score: $0.synapticWeight, store: store) }

        var summaryLines: [String] = [
            "I'm tracking \(hyg.healthyCount) usable memories (from \(st.episodesCount) watched turns) with \(st.redactionsApplied) secret(s) redacted fail-closed.",
            "Policy Rev #\(rev) is \(policy.frozen ? "frozen" : "auto-tuning") · \(tel.signalsAnalyzed) usage signal(s) · CTR \(Int((tel.overallCtr * 100).rounded()))%.",
        ]
        var suggested: String? = nil
        if flaggedNoise > 0 || flaggedDups > 0 {
            summaryLines.append("I spotted \(flaggedNoise) noisy item(s) and \(flaggedDups) near-duplicate(s) that shouldn't clutter retrieval. I can move them safely to Quarantine anytime.")
            suggested = "quarantine_noise"
        } else {
            summaryLines.append("Your memory store looks clean — zero unquarantined noise or duplicate clusters right now.")
        }
        if !topCitations.isEmpty {
            summaryLines.append("Ask me anything about your repos, fixes, decisions, or what I just learned.")
        }

        return [
            IntelligenceConsoleMessage(
                role: .engine,
                headline: "Assistant status & memory overview",
                body: summaryLines.joined(separator: "\n"),
                citations: topCitations,
                intentTag: "briefing",
                suggestedAction: suggested
            ),
        ]
    }

    /// Creates a concise Assistant thought or action message for the dialogue console.
    public static func makeAssistantAction(
        headline: String,
        body: String,
        tag: String,
        citations: [CitedMemoryRef] = [],
        suggestedAction: String? = nil
    ) -> IntelligenceConsoleMessage {
        IntelligenceConsoleMessage(
            role: .learning,
            headline: headline,
            body: body,
            citations: citations,
            intentTag: tag,
            suggestedAction: suggestedAction
        )
    }

    /// Emits first-person Assistant thought/action messages whenever meaningful store state changes.
    /// Filtered noise is intentionally excluded — it belongs strictly in Live Hippocampus.
    public static func narrateLiveDelta(
        previousAtomIds: Set<String>,
        previousIngestIds: Set<String>,
        previousQuarantineCount: Int,
        previousPolicyRevision: Int,
        store: BrainStore
    ) -> [IntelligenceConsoleMessage] {
        _ = previousIngestIds
        var events: [IntelligenceConsoleMessage] = []
        let currentAtoms = store.atoms
        let newAtoms = currentAtoms.filter { !previousAtomIds.contains($0.id) && $0.supersededBy == nil }
        if !newAtoms.isEmpty {
            let cites = newAtoms.prefix(3).map { makeCitation(from: $0, score: $0.synapticWeight, store: store) }
            let kinds = Set(newAtoms.map(\.kind.rawValue)).sorted().joined(separator: ", ")
            events.append(IntelligenceConsoleMessage(
                role: .learning,
                headline: newAtoms.count == 1
                    ? "Learned 1 new \(newAtoms[0].kind.rawValue)"
                    : "Learned \(newAtoms.count) new memories (\(kinds))",
                body: newAtoms.count == 1
                    ? "I promoted \"\(newAtoms[0].title)\" because it passed noise filtering and signal checks."
                    : "I promoted \(newAtoms.count) high-signal item(s) from recent harness activity after stripping noise.",
                citations: cites,
                intentTag: "learned"
            ))
        }

        let currentQuarantine = store.listQuarantinedAtoms(limit: 200).count
        if currentQuarantine > previousQuarantineCount {
            let delta = currentQuarantine - previousQuarantineCount
            events.append(IntelligenceConsoleMessage(
                role: .learning,
                headline: "Quarantined \(delta) low-signal item(s)",
                body: "Moved \(delta) noisy or duplicate atom(s) into Quarantine. You can restore or prune them anytime in Activity & Sleep.",
                intentTag: "hygiene"
            ))
        }

        let activeRev = store.activePolicyRevision()
        let currentRev = activeRev?.revision ?? 0
        if currentRev > previousPolicyRevision, let rev = activeRev {
            events.append(IntelligenceConsoleMessage(
                role: .learning,
                headline: "Adjusted my engine (Policy Rev #\(rev.revision))",
                body: rev.rationale.isEmpty ? "Applied bounded self-tuning after passing all safety benchmarks." : rev.rationale,
                intentTag: "tuned"
            ))
        }
        return events
    }

    /// Filters Live Hippocampus rows, defaulting to usable non-noise items only.
    public static func filterHippocampusItems(
        store: BrainStore,
        ingestEvents: [IngestEvent],
        filter: HippocampusFilterMode,
        limit: Int = 25
    ) -> (items: [HippocampusDisplayItem], hiddenNoiseCount: Int) {
        let policy = store.activeTuningPolicy()
        let patterns = store.listLearnedNoisePatterns(activeOnly: true)
        let activeAtoms = store.atoms
            .filter { $0.supersededBy == nil }
            .sorted { $0.createdAt > $1.createdAt }
        let usableAtoms = activeAtoms.filter { isUsableAtom($0, policy: policy, patterns: patterns) }
        let rawNoiseEvents = ingestEvents.filter { $0.fixesPromoted == 0 && $0.noiseStripped > 0 }

        switch filter {
        case .importantOnly:
            let items = usableAtoms.prefix(limit).map { atom in
                let salPct = Int(((store.salience(for: atom.id)?.salience ?? atom.synapticWeight) * 100.0).rounded())
                return HippocampusDisplayItem(
                    id: "hip_atom_\(atom.id)",
                    timestamp: atom.createdAt,
                    harnessId: atom.harnessId,
                    headline: atom.title,
                    detail: atom.summary,
                    tag: atom.kind.rawValue,
                    statusLabel: "\(salPct)% · \(atom.freshnessText)",
                    isNoise: false,
                    atomId: atom.id
                )
            }
            let hiddenNoise = rawNoiseEvents.count + (activeAtoms.count - usableAtoms.count)
            return (items, max(0, hiddenNoise))

        case .promotedOnly:
            let items = activeAtoms.prefix(limit).map { atom in
                HippocampusDisplayItem(
                    id: "hip_prom_\(atom.id)",
                    timestamp: atom.createdAt,
                    harnessId: atom.harnessId,
                    headline: atom.title,
                    detail: atom.summary,
                    tag: atom.kind.rawValue,
                    statusLabel: atom.freshnessText,
                    isNoise: false,
                    atomId: atom.id
                )
            }
            return (items, rawNoiseEvents.count)

        case .allEvents:
            let items = ingestEvents.prefix(limit).map { ev in
                HippocampusDisplayItem(
                    id: "hip_ev_\(ev.id)",
                    timestamp: ev.timestamp,
                    harnessId: ev.harnessId,
                    headline: "\(ev.harnessId) · \(ev.linesRead) lines -> \(ev.fixesPromoted) promoted",
                    detail: "\(ev.sourcePath) @ +\(ev.byteOffset) B",
                    tag: ev.noiseStripped > 0 ? "Noise -\(ev.noiseStripped)" : "Clean",
                    statusLabel: "\(Int(ev.latencyMs.rounded())) ms",
                    isNoise: ev.fixesPromoted == 0 && ev.noiseStripped > 0,
                    atomId: nil
                )
            }
            return (items, 0)

        case .noiseFolded:
            var out: [HippocampusDisplayItem] = []
            for q in store.listQuarantinedAtoms(limit: limit) {
                out.append(HippocampusDisplayItem(
                    id: "hip_q_\(q.atom.id)",
                    timestamp: q.quarantinedAt,
                    harnessId: q.atom.harnessId,
                    headline: q.atom.title,
                    detail: q.reason,
                    tag: "Quarantined",
                    statusLabel: String(format: "noise %.2f", q.noiseScore),
                    isNoise: true,
                    atomId: nil
                ))
            }
            for ev in rawNoiseEvents {
                if out.count >= limit { break }
                out.append(HippocampusDisplayItem(
                    id: "hip_nf_\(ev.id)",
                    timestamp: ev.timestamp,
                    harnessId: ev.harnessId,
                    headline: "Folded \(ev.noiseStripped) noise line(s) from \(ev.harnessId)",
                    detail: ev.sourcePath,
                    tag: "Noise -\(ev.noiseStripped)",
                    statusLabel: "\(Int(ev.latencyMs.rounded())) ms",
                    isNoise: true,
                    atomId: nil
                ))
            }
            return (out, 0)
        }
    }

    /// Grounded Q&A over memories, learning history, hygiene state, and self-tuning policy.
    public static func answer(
        question rawQuestion: String,
        store: BrainStore,
        context: WorkingContext = WorkingContext(),
        lens: ContextLens = .auto,
        activeVault: String = "helms-ai"
    ) -> MemoryDialogueResponse {
        let t0 = DispatchTime.now().uptimeNanoseconds
        let q = rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        let low = q.lowercased()

        // 1. Hygiene / noise / cleanup questions
        if low.contains("noise") || low.contains("clean") || low.contains("hygiene") || low.contains("quarantine") || low.contains("duplicate") || low.contains("shouldn't be") || low.contains("remove") {
            let hyg = store.auditHygiene()
            let dupCount = hyg.duplicateClusters.reduce(0) { $0 + max(0, $1.count - 1) }
            let pct = Int((hyg.estimatedNoiseRate * 100.0).rounded())
            let body: String
            let suggested: String?
            if hyg.noiseCandidates.isEmpty && dupCount == 0 {
                body = "Your store looks clean right now: \(hyg.healthyCount) of \(hyg.totalAtoms) active memories are healthy, \(hyg.quarantinedCount) are in Quarantine, and the estimated noise rate is \(pct)%."
                suggested = nil
            } else {
                let topReasons = Array(Set(hyg.noiseCandidates.prefix(4).map(\.reason))).joined(separator: "; ")
                body = "I found \(hyg.noiseCandidates.count) noisy item(s) and \(dupCount) near-duplicate(s) across \(hyg.totalAtoms) active memories (\(pct)% noise rate). \(hyg.quarantinedCount) item(s) are already in Quarantine.\(topReasons.isEmpty ? "" : "\nTop reasons: \(topReasons).")"
                suggested = "quarantine_noise"
            }
            let dt = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
            store.recordUsageSignal(UsageSignalRecord(surface: "ui_chat", eventType: "search", query: q, queryClass: "hygiene", latencyMs: dt))
            return MemoryDialogueResponse(
                headline: "Memory hygiene check",
                body: body,
                citations: [],
                intentTag: "hygiene",
                usedLocalLlm: false,
                latencyMs: dt,
                suggestedAction: suggested
            )
        }

        // 2. Self-tuning / policy / health questions
        if low.contains("tuning") || low.contains("tune") || low.contains("policy") || low.contains("weights") || low.contains("how are you") || low.contains("status") || low.contains("stats") || low.contains("optimize") {
            let tel = AdaptiveEngineController.analyzeTelemetry(store: store)
            let policy = store.activeTuningPolicy()
            let rev = store.activePolicyRevision()?.revision ?? 0
            let patterns = store.listLearnedNoisePatterns(activeOnly: true).count
            let body = "I'm running Policy Rev #\(rev) (\(policy.frozen ? "frozen" : "auto-tuning enabled")). Across \(tel.signalsAnalyzed) local signals: CTR is \(Int((tel.overallCtr * 100).rounded()))%, \(tel.reformulationMissCount) query reformulation miss(es), \(tel.helpfulCount) helpful / \(tel.noiseCount) noise rating(s), and \(patterns) learned noise pattern(s). SQLite WAL is \(tel.walBytes / 1024) KB."
            let dt = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
            store.recordUsageSignal(UsageSignalRecord(surface: "ui_chat", eventType: "search", query: q, queryClass: "tuning", latencyMs: dt))
            return MemoryDialogueResponse(
                headline: "Engine & adaptive policy status",
                body: body,
                citations: [],
                intentTag: "tuning",
                usedLocalLlm: false,
                latencyMs: dt,
                suggestedAction: policy.frozen ? nil : "run_tune"
            )
        }

        // 3. What did you learn / recent activity questions
        if low.contains("what did you learn") || low.contains("what's new") || low.contains("whats new") || low.contains("recent") || low.contains("learning") {
            let policy = store.activeTuningPolicy()
            let patterns = store.listLearnedNoisePatterns(activeOnly: true)
            let newest = store.atoms
                .filter { $0.supersededBy == nil && isUsableAtom($0, policy: policy, patterns: patterns) }
                .sorted { $0.createdAt > $1.createdAt }
            let cites = newest.prefix(4).map { makeCitation(from: $0, score: $0.synapticWeight, store: store) }
            let recentEvents = store.ingestEvents(limit: 20)
            let noiseFolded = recentEvents.reduce(0) { $0 + $1.noiseStripped }
            let body: String
            if cites.isEmpty {
                body = "I haven't promoted any usable new memories yet. Recent activity folded \(noiseFolded) noisy line(s)."
            } else {
                let bullets = cites.map { "• [\($0.kind.rawValue)] \($0.title) (\($0.saliencePct)% salience, \($0.freshness))" }.joined(separator: "\n")
                body = "Here are the latest high-signal memories I kept while folding \(noiseFolded) noisy line(s) from recent sessions:\n\(bullets)"
            }
            let dt = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
            store.recordUsageSignal(UsageSignalRecord(surface: "ui_chat", eventType: "search", query: q, queryClass: "learning", hitIds: cites.map(\.atomId), latencyMs: dt))
            return MemoryDialogueResponse(
                headline: cites.isEmpty ? "No new memories yet" : "What I've learned recently",
                body: body,
                citations: cites,
                intentTag: "learning",
                usedLocalLlm: false,
                latencyMs: dt
            )
        }

        // 4. Grounded hybrid memory Q&A
        let kindFilter: Set<AtomKind>?
        if low.contains("why ") || low.contains("decision") || low.contains("architecture") {
            kindFilter = [.decision, .architecture]
        } else if low.contains("fix") || low.contains("error") || low.contains("bug") || low.contains("fail") || low.contains("crash") || low.contains("broken") {
            kindFilter = [.fixPlaybook, .gotcha]
        } else {
            kindFilter = nil
        }

        let primaryRes = store.search(query: q, context: context, lens: lens, activeVault: activeVault, budgetTokens: 900, kindFilter: kindFilter)
        let res = (primaryRes.hits.isEmpty && kindFilter != nil)
            ? store.search(query: q, context: context, lens: lens, activeVault: activeVault, budgetTokens: 900)
            : primaryRes

        let intent = QueryIntentClassifier.classify(q)
        let dt = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
        store.recordUsageSignal(UsageSignalRecord(
            surface: "ui_chat",
            eventType: "search",
            query: q,
            queryClass: intent.rawValue,
            hitIds: res.hits.map(\.id),
            latencyMs: res.latencyMs,
            usedTokens: res.usedTokens,
            budgetTokens: res.budgetTokens
        ))

        if res.hits.isEmpty {
            return MemoryDialogueResponse(
                headline: "No matching memories found",
                body: "I searched your active memories (\(lens.displayName)) for \"\(q)\" and found no grounded matches. Try rephrasing, switching the Context Lens, or clicking + Remember Atom to teach me this.",
                citations: [],
                intentTag: intent.rawValue,
                usedLocalLlm: false,
                latencyMs: dt
            )
        }

        let topHits = Array(res.hits.prefix(4))
        let cites = topHits.map { makeCitation(from: $0.atom, score: $0.scores.rrfScore, store: store) }
        let lead = topHits[0].atom
        var lines: [String] = [
            "I found \(res.hits.count) relevant memor\(res.hits.count == 1 ? "y" : "ies") (in \(String(format: "%.2f", res.latencyMs)) ms). The strongest match is \(lead.title):",
            lead.summary,
        ]
        if topHits.count > 1 {
            let related = topHits.dropFirst().map { "• \($0.atom.title) (\($0.atom.kind.rawValue))" }.joined(separator: "\n")
            lines.append("Related context:\n\(related)")
        }
        return MemoryDialogueResponse(
            headline: "Grounded in \(topHits.count) memor\(topHits.count == 1 ? "y" : "ies")",
            body: lines.joined(separator: "\n"),
            citations: cites,
            intentTag: intent.rawValue,
            usedLocalLlm: false,
            latencyMs: dt
        )
    }

    /// Streams a strictly memory-grounded synthesis via local Ollama when running; returns false to fall back.
    public static func streamOllamaRefinement(
        question: String,
        citations: [CitedMemoryRef],
        store: BrainStore,
        onChunk: @escaping @Sendable (String) -> Void
    ) async -> Bool {
        guard !citations.isEmpty,
              let model = LocalRuntimeProbeCache.get().ollamaModels.first,
              !model.isEmpty,
              let url = URL(string: "http://127.0.0.1:11434/api/chat") else {
            return false
        }

        let atomsById = Dictionary(uniqueKeysWithValues: store.atoms.map { ($0.id, $0) })
        let grounding = citations.compactMap { c -> String? in
            guard let atom = atomsById[c.atomId] else { return nil }
            let cleanSummary = RedactorChain.shared.redact(String(atom.summary.prefix(220))).text
            return "- [\(atom.kind.rawValue)] \(atom.title): \(cleanSummary)"
        }.joined(separator: "\n")
        guard !grounding.isEmpty else { return false }

        let systemPrompt = "You are FerroMemories, a local coding memory engine. Answer concisely in first person using ONLY the provided memories. Never invent facts not listed."
        let payload: [String: Any] = [
            "model": model,
            "stream": true,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": "Memories:\n\(grounding)\n\nQuestion: \(question)"],
            ],
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload) else { return false }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = bodyData
        req.timeoutInterval = 2.5

        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: req)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return false }
            var emitted = false
            for try await line in bytes.lines {
                if Task.isCancelled { return emitted }
                guard let data = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let msg = obj["message"] as? [String: Any],
                      let chunk = msg["content"] as? String,
                      !chunk.isEmpty else {
                    continue
                }
                emitted = true
                onChunk(chunk)
            }
            return emitted
        } catch {
            return false
        }
    }

    private static func isUsableAtom(_ atom: MemoryAtom, policy: EngineTuningPolicy, patterns: [LearnedNoisePattern]) -> Bool {
        let adm = MemoryAdmissionClassifier.evaluate(
            title: atom.title,
            summary: atom.summary,
            body: atom.body,
            kind: atom.kind,
            repoSlug: atom.repoSlug,
            errorSig: atom.errorSig,
            citedPaths: atom.citedPaths,
            learnedPatterns: patterns,
            existingAtoms: [],
            policy: policy
        )
        return adm.noiseScore < policy.admissionMaxNoiseScore
    }
}
