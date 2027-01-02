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

    /// The first message: how much there is to ask about, and whether something needs tidying.
    public static func buildInitialBriefing(store: BrainStore) -> [IntelligenceConsoleMessage] {
        guard store.statusSnapshot().atomsCount > 0 else {
            return [IntelligenceConsoleMessage(
                role: .engine,
                headline: "Nothing saved yet",
                body: "Work with a connected agent. What I learn from its sessions appears here, and you can ask about it.",
                intentTag: "onboarding"
            )]
        }
        let tidying = tidying(store.auditHygiene())
        return [IntelligenceConsoleMessage(
            role: .engine,
            headline: "Ask about \(counted(store.auditHygiene().healthyCount, "memory", "memories"))",
            body: ["I answer with what you and your agents saved about your projects, fixes and decisions.", tidying?.text].compactMap { $0 }.joined(separator: "\n\n"),
            citations: newest(in: store, limit: 3),
            intentTag: "briefing",
            suggestedAction: tidying?.action
        )]
    }

    private static func counted(_ number: Int, _ one: String, _ many: String) -> String { "\(number) \(number == 1 ? one : many)" }

    /// What could be tidied up, and the action for it. Nil if nothing could.
    private static func tidying(_ report: HygieneAuditReport) -> (text: String, action: String)? {
        let noise = report.noiseCandidates.count
        let copies = report.duplicateClusters.reduce(0) { $0 + max(0, $1.count - 1) }
        var parts: [String] = []
        if noise > 0 { parts.append("\(counted(noise, "memory looks", "memories look")) like noise.") }
        if copies > 0 { parts.append("\(counted(copies, "memory nearly repeats", "memories nearly repeat")) another one.") }
        guard !parts.isEmpty else { return nil }
        return (parts.joined(separator: " ") + " You can bring everything back later.", noise > 0 ? "quarantine_noise" : "merge_duplicates")
    }

    private static func newest(in store: BrainStore, limit: Int) -> [CitedMemoryRef] {
        let policy = store.activeTuningPolicy()
        let patterns = store.listLearnedNoisePatterns(activeOnly: true)
        return store.atoms
            .filter { $0.supersededBy == nil && isUsableAtom($0, policy: policy, patterns: patterns) }
            .sorted { $0.createdAt > $1.createdAt }
            .prefix(limit)
            .map { makeCitation(from: $0, score: $0.synapticWeight, store: store) }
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
            events.append(IntelligenceConsoleMessage(
                role: .learning,
                headline: newAtoms.count == 1 ? "A new memory" : "\(newAtoms.count) new memories",
                body: newAtoms.count == 1 ? newAtoms[0].title : "The newest ones are below.",
                citations: cites,
                intentTag: "learned"
            ))
        }

        let currentQuarantine = store.listQuarantinedAtoms(limit: 200).count
        if currentQuarantine > previousQuarantineCount {
            let delta = currentQuarantine - previousQuarantineCount
            events.append(IntelligenceConsoleMessage(
                role: .learning,
                headline: "\(counted(delta, "memory", "memories")) set aside",
                body: "You can bring them back under Activity & Sleep.",
                intentTag: "hygiene"
            ))
        }

        let activeRev = store.activePolicyRevision()
        let currentRev = activeRev?.revision ?? 0
        if currentRev > previousPolicyRevision {
            events.append(IntelligenceConsoleMessage(
                role: .learning,
                headline: "The ranking adapted",
                body: "Results come in a slightly different order now, based on what you and your agents opened.",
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
                    headline: "\(ev.harnessId): \(counted(ev.linesRead, "line", "lines")) read, \(counted(ev.fixesPromoted, "memory", "memories")) saved",
                    detail: ev.sourcePath,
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
                    headline: "\(ev.harnessId): \(counted(ev.noiseStripped, "line", "lines")) ignored",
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

    /// Questions about the memories themselves. Everything else is about a project.
    enum Topic: Equatable { case newest, noise, ranking }

    /// A question has a topic only if every word of its subject belongs to it,
    /// so "how do I remove a user" stays a question about the project.
    static func topic(of question: String) -> Topic? {
        let subject = Set(CodeTokenizer.subjectWords(question)).subtracting(["memory", "memories", "any", "there", "store"])
        guard !subject.isEmpty else { return nil }
        return topicWords.first { subject.isSubset(of: $0.words) }?.topic
    }

    public static func isAboutAProject(_ question: String) -> Bool { topic(of: question) == nil }

    private static let topicWords: [(topic: Topic, words: Set<String>)] = [
        (.newest, ["learn", "learned", "learning", "new", "newest", "latest", "recent", "recently"]),
        (.noise, ["noise", "noisy", "clean", "cleanup", "tidy", "duplicate", "duplicates", "copies", "quarantine", "hygiene", "remove"]),
        (.ranking, ["tuning", "tune", "ranking", "rank", "adapt", "adapting", "weights", "policy"]),
    ]

    static func caution(_ freshness: FreshnessState) -> String? {
        switch freshness {
        case .fresh, .aged: return nil
        case .drifted: return "Its files have changed since. Check it before you rely on it."
        case .orphaned: return "Its files are gone. Check it before you rely on it."
        }
    }

    /// Answers with the memories themselves.
    /// - Parameter found: results of a better search. Without them, the words of the question decide.
    public static func answer(
        question rawQuestion: String,
        store: BrainStore,
        context: WorkingContext = WorkingContext(),
        lens: ContextLens = .auto,
        activeVault: String = "helms-ai",
        found: SearchResponse? = nil
    ) -> MemoryDialogueResponse {
        let start = DispatchTime.now().uptimeNanoseconds
        let question = rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        func reply(_ headline: String, _ body: String, _ citations: [CitedMemoryRef] = [], tag: String, action: String? = nil) -> MemoryDialogueResponse {
            let duration = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
            store.recordUsageSignal(UsageSignalRecord(
                surface: "ui_chat", eventType: "search", query: question, queryClass: tag, hitIds: citations.map(\.atomId), latencyMs: duration
            ))
            return MemoryDialogueResponse(
                headline: headline, body: body, citations: citations, intentTag: tag, usedLocalLlm: false, latencyMs: duration, suggestedAction: action
            )
        }

        switch topic(of: question) {
        case .noise:
            let report = store.auditHygiene()
            let aside = report.quarantinedCount == 0 ? nil : "\(counted(report.quarantinedCount, "memory is", "memories are")) already set aside under Activity & Sleep."
            guard let tidying = tidying(report) else {
                return reply("Your memories look clean", ["None looks like noise or repeats another one.", aside].compactMap { $0 }.joined(separator: " "), tag: "hygiene")
            }
            let noisy = Set(report.noiseCandidates.prefix(4).map(\.atomId))
            let cites = store.atoms.filter { noisy.contains($0.id) }.map { makeCitation(from: $0, store: store) }
            return reply("Some memories could go", [tidying.text, aside].compactMap { $0 }.joined(separator: " "), cites, tag: "hygiene", action: tidying.action)
        case .ranking:
            let isPaused = store.activeTuningPolicy().frozen
            let uses = AdaptiveEngineController.analyzeTelemetry(store: store).signalsAnalyzed
            return reply(
                isPaused ? "The ranking stays as it is" : "The ranking adapts to you",
                "What you and your agents open moves up. \(isPaused ? "You paused this under Activity & Sleep." : "I have seen \(counted(uses, "search or use", "searches and uses")) so far.")",
                tag: "tuning", action: isPaused ? nil : "run_tune"
            )
        case .newest:
            let cites = newest(in: store, limit: 4)
            return cites.isEmpty
                ? reply("Nothing new yet", "No session has given me something worth keeping.", tag: "learning")
                : reply("The newest memories", "I kept these last.", cites, tag: "learning")
        case nil:
            let result = found ?? store.search(query: question, context: context, lens: lens, activeVault: activeVault, budgetTokens: 900)
            let tag = QueryIntentClassifier.classify(question).rawValue
            guard let best = result.hits.first?.atom else {
                return reply("I don't know that yet", "No memory answers this. Save the answer as a memory, and I can find it next time.", tag: tag)
            }
            return reply(
                best.title, [best.summary, caution(best.freshness)].compactMap { $0 }.joined(separator: "\n\n"),
                result.hits.prefix(4).map { makeCitation(from: $0.atom, score: $0.scores.rrfScore, store: store) }, tag: tag
            )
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
