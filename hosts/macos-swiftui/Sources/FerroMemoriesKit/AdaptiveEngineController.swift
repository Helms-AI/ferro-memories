import Foundation

// MARK: - Shadow-Evaluated Closed-Loop Adaptive Engine Controller (Pillar B + Pillar C)

public struct AdaptiveTelemetrySummary: Codable, Sendable, Equatable {
    public let signalsAnalyzed: Int
    public let searchCount: Int
    public let expansionCount: Int
    public let overallCtr: Double
    public let ctrByIntent: [String: Double]
    public let reformulationMissCount: Int
    public let helpfulCount: Int
    public let noiseCount: Int
    public let avgLatencyMs: Double
    public let avgTokenUtilization: Double
    public let walBytes: Int64
    public let atomsCount: Int
    public let quarantinedCount: Int

    public init(
        signalsAnalyzed: Int = 0,
        searchCount: Int = 0,
        expansionCount: Int = 0,
        overallCtr: Double = 0.0,
        ctrByIntent: [String: Double] = [:],
        reformulationMissCount: Int = 0,
        helpfulCount: Int = 0,
        noiseCount: Int = 0,
        avgLatencyMs: Double = 0.0,
        avgTokenUtilization: Double = 0.0,
        walBytes: Int64 = 0,
        atomsCount: Int = 0,
        quarantinedCount: Int = 0
    ) {
        self.signalsAnalyzed = signalsAnalyzed
        self.searchCount = searchCount
        self.expansionCount = expansionCount
        self.overallCtr = overallCtr
        self.ctrByIntent = ctrByIntent
        self.reformulationMissCount = reformulationMissCount
        self.helpfulCount = helpfulCount
        self.noiseCount = noiseCount
        self.avgLatencyMs = avgLatencyMs
        self.avgTokenUtilization = avgTokenUtilization
        self.walBytes = walBytes
        self.atomsCount = atomsCount
        self.quarantinedCount = quarantinedCount
    }
}

public struct AdaptiveTuningEvaluation: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let applied: Bool
    public let frozen: Bool
    public let rolledBack: Bool
    public let previousRevision: Int
    public let newRevision: Int
    public let rationale: String
    public let adjustments: [String]
    public let learnedPatternsAdded: [String]
    public let maintenanceRan: Bool
    public let telemetry: AdaptiveTelemetrySummary
    public let beforeMetrics: IntelligenceBenchmarkReport
    public let afterMetrics: IntelligenceBenchmarkReport

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case applied
        case frozen
        case rolledBack = "rolled_back"
        case previousRevision = "previous_revision"
        case newRevision = "new_revision"
        case rationale
        case adjustments
        case learnedPatternsAdded = "learned_patterns_added"
        case maintenanceRan = "maintenance_ran"
        case telemetry
        case beforeMetrics = "before_metrics"
        case afterMetrics = "after_metrics"
    }
}

public enum AdaptiveEngineController {
    private static let walAutoCheckpointThresholdBytes: Int64 = 2_097_152

    public static func analyzeTelemetry(store: BrainStore, signals rawSignals: [UsageSignalRecord]? = nil) -> AdaptiveTelemetrySummary {
        let signals = rawSignals ?? store.recentUsageSignals(limit: 500)
        let storage = store.storageTelemetry()

        var searchCount = 0
        var expansionCount = 0
        var helpfulCount = 0
        var noiseCount = 0
        var latencySum = 0.0
        var latencyCount = 0
        var utilSum = 0.0
        var utilCount = 0
        var searchesByIntent: [String: Int] = [:]
        var expansionsByIntent: [String: Int] = [:]
        var searchedAtomIntent: [String: String] = [:]

        // Process chronologically (oldest -> newest) for 60s query reformulation detection
        let chronological = signals.sorted { $0.createdAt < $1.createdAt }
        var lastSearchBySurface: [String: (query: String, tokens: Set<String>, ts: Date, hadExpansion: Bool)] = [:]
        var reformulationMisses = 0

        for sig in chronological {
            if sig.latencyMs > 0 {
                latencySum += sig.latencyMs
                latencyCount += 1
            }
            if sig.eventType == "search" {
                searchCount += 1
                let intent = sig.queryClass.isEmpty ? QueryIntentClassifier.classify(sig.query).rawValue : sig.queryClass
                searchesByIntent[intent, default: 0] += 1
                for hitId in sig.hitIds {
                    searchedAtomIntent[hitId] = intent
                }
                if sig.budgetTokens > 0 {
                    utilSum += min(1.0, Double(sig.usedTokens) / Double(sig.budgetTokens))
                    utilCount += 1
                }
                let qTokens = MemoryAdmissionClassifier.normalizedTokenSet(sig.query)
                if let prev = lastSearchBySurface[sig.surface],
                   !prev.hadExpansion,
                   sig.createdAt.timeIntervalSince(prev.ts) <= 60.0,
                   sig.query.lowercased() != prev.query.lowercased(),
                   !qTokens.intersection(prev.tokens).isEmpty {
                    reformulationMisses += 1
                }
                lastSearchBySurface[sig.surface] = (sig.query, qTokens, sig.createdAt, false)
            } else if sig.eventType == "get" || sig.eventType == "expand" || sig.eventType == "open_file" || sig.eventType == "copy" {
                expansionCount += 1
                if var prev = lastSearchBySurface[sig.surface] {
                    prev.hadExpansion = true
                    lastSearchBySurface[sig.surface] = prev
                }
                let intent = !sig.queryClass.isEmpty ? sig.queryClass : (searchedAtomIntent[sig.atomId] ?? "")
                if !intent.isEmpty {
                    expansionsByIntent[intent, default: 0] += 1
                }
            } else if sig.eventType == "helpful" || sig.eventType == "pin" || sig.eventType == "graduate" {
                helpfulCount += 1
            } else if sig.eventType == "noise" || sig.eventType == "forget" || sig.eventType == "dismiss" {
                noiseCount += 1
            }
        }

        var ctrByIntent: [String: Double] = [:]
        for (intent, count) in searchesByIntent where count > 0 {
            ctrByIntent[intent] = min(1.0, Double(expansionsByIntent[intent] ?? 0) / Double(count))
        }
        let overallCtr = searchCount > 0 ? min(1.0, Double(expansionCount) / Double(searchCount)) : 0.0

        return AdaptiveTelemetrySummary(
            signalsAnalyzed: signals.count,
            searchCount: searchCount,
            expansionCount: expansionCount,
            overallCtr: overallCtr,
            ctrByIntent: ctrByIntent,
            reformulationMissCount: reformulationMisses,
            helpfulCount: helpfulCount,
            noiseCount: noiseCount,
            avgLatencyMs: latencyCount > 0 ? latencySum / Double(latencyCount) : 0.0,
            avgTokenUtilization: utilCount > 0 ? utilSum / Double(utilCount) : 0.0,
            walBytes: storage.walBytes,
            atomsCount: storage.atomsCount,
            quarantinedCount: storage.quarantinedCount
        )
    }

    /// Finds distinctive recurring phrases (>= 12 chars) across >= 2 rejected/noise atoms
    /// that never appear in pinned or positively rated atoms.
    public static func extractRecurringNoisePatterns(store: BrainStore, signals: [UsageSignalRecord]) -> [LearnedNoisePattern] {
        var negativeTexts: [String] = []
        let negativeIds = Set(signals.filter { $0.eventType == "noise" || $0.eventType == "dismiss" }.map(\.atomId).filter { !$0.isEmpty })
        let positiveIds = Set(signals.filter { $0.eventType == "helpful" || $0.eventType == "pin" || $0.eventType == "graduate" }.map(\.atomId).filter { !$0.isEmpty })

        let allAtoms = store.atoms
        var protectedTexts: [String] = []
        for atom in allAtoms {
            if atom.pinned || positiveIds.contains(atom.id) {
                protectedTexts.append("\(atom.title) \(atom.summary)".lowercased())
            } else if negativeIds.contains(atom.id) {
                negativeTexts.append("\(atom.title) \(atom.summary)".lowercased())
            }
        }
        for q in store.listQuarantinedAtoms(limit: 200) where q.noiseScore >= 0.50 {
            negativeTexts.append("\(q.atom.title) \(q.atom.summary)".lowercased())
        }
        guard negativeTexts.count >= 2 else { return [] }

        var candidateCounts: [String: Int] = [:]
        for text in negativeTexts {
            let words = text.split { !$0.isLetter && !$0.isNumber && $0 != "_" && $0 != "-" }.map(String.init)
            var seenInDoc = Set<String>()
            if words.count >= 3 {
                for i in 0...(words.count - 3) {
                    let trigram = "\(words[i]) \(words[i + 1]) \(words[i + 2])"
                    guard trigram.count >= 12 else { continue }
                    if seenInDoc.insert(trigram).inserted {
                        candidateCounts[trigram, default: 0] += 1
                    }
                }
            }
        }

        let existing = Set(store.listLearnedNoisePatterns(activeOnly: false).map(\.pattern).map { $0.lowercased() })
        var learned: [LearnedNoisePattern] = []
        for (phrase, count) in candidateCounts.sorted(by: { $0.value > $1.value }) where count >= 2 {
            if existing.contains(phrase) { continue }
            if protectedTexts.contains(where: { $0.contains(phrase) }) { continue }
            let sig = "auto_\(stableHashHex(phrase))"
            learned.append(LearnedNoisePattern(signature: sig, pattern: phrase, source: "adaptive_feedback", hitCount: count))
            if learned.count >= 3 { break }
        }
        return learned
    }

    public static func proposePolicy(
        current: EngineTuningPolicy,
        telemetry: AdaptiveTelemetrySummary,
        store: BrainStore,
        signals: [UsageSignalRecord]
    ) -> (policy: EngineTuningPolicy, adjustments: [String]) {
        var next = current.clamped()
        var adjustments: [String] = []

        let atomsById = Dictionary(uniqueKeysWithValues: store.atoms.map { ($0.id, $0) })

        // --- Serving: per-intent RRF tuning ---
        var conceptCtr = telemetry.ctrByIntent[QueryIntent.conceptualDesign.rawValue] ?? 1.0
        if telemetry.ctrByIntent[QueryIntent.conceptualDesign.rawValue] == nil && telemetry.reformulationMissCount >= 2 {
            conceptCtr = 0.0
        }
        if conceptCtr < 0.30 || telemetry.reformulationMissCount >= 2 {
            var w = next.weights(for: .conceptualDesign)
            let before = w.dense
            w.dense += 0.04
            let clampedW = w.clamped()
            next.rrfWeightsByIntent[QueryIntent.conceptualDesign.rawValue] = clampedW
            adjustments.append(String(format: "serving.conceptual_design.dense: %.2f -> %.2f (low CTR / reformulations=%d)", before, clampedW.dense, telemetry.reformulationMissCount))
        }

        for intent in [QueryIntent.exactCode, QueryIntent.errorDebug, QueryIntent.pathLookup] {
            if let ctr = telemetry.ctrByIntent[intent.rawValue], ctr < 0.30 {
                var w = next.weights(for: intent)
                let before = w.bm25
                w.bm25 += 0.04
                let clampedW = w.clamped()
                next.rrfWeightsByIntent[intent.rawValue] = clampedW
                adjustments.append(String(format: "serving.%@.bm25: %.2f -> %.2f (CTR=%.2f)", intent.rawValue, before, clampedW.bm25, ctr))
            }
        }

        if telemetry.expansionCount >= 3 {
            var w = next.weights(for: .repoBriefing)
            let before = w.hebbian
            w.hebbian += 0.02
            let clampedW = w.clamped()
            next.rrfWeightsByIntent[QueryIntent.repoBriefing.rawValue] = clampedW
            adjustments.append(String(format: "serving.repo_briefing.hebbian: %.2f -> %.2f (expansions=%d)", before, clampedW.hebbian, telemetry.expansionCount))
        }

        if telemetry.avgTokenUtilization > 0.85 {
            let before = next.mmrDiversityLambda
            next.mmrDiversityLambda = max(0.50, before - 0.03)
            adjustments.append(String(format: "serving.mmr_diversity_lambda: %.2f -> %.2f (token util=%.0f%%)", before, next.mmrDiversityLambda, telemetry.avgTokenUtilization * 100.0))
        }

        // --- Indexing: BM25F field weights driven by expanded/helpful atom traits ---
        var errorFieldHits = 0
        var pathFieldHits = 0
        for sig in signals where sig.eventType == "get" || sig.eventType == "helpful" || sig.eventType == "pin" {
            guard let atom = atomsById[sig.atomId] else { continue }
            if !atom.errorSig.isEmpty { errorFieldHits += 1 }
            if !atom.citedPaths.isEmpty { pathFieldHits += 1 }
        }
        if errorFieldHits >= 2 {
            let before = next.bm25FieldWeights.errorSig
            next.bm25FieldWeights.errorSig = min(8.0, before + 0.25)
            adjustments.append(String(format: "indexing.bm25.error_sig: %.2f -> %.2f (helpful_error_hits=%d)", before, next.bm25FieldWeights.errorSig, errorFieldHits))
        }
        if pathFieldHits >= 2 {
            let before = next.bm25FieldWeights.citedPath
            next.bm25FieldWeights.citedPath = min(7.0, before + 0.20)
            adjustments.append(String(format: "indexing.bm25.cited_path: %.2f -> %.2f (helpful_path_hits=%d)", before, next.bm25FieldWeights.citedPath, pathFieldHits))
        }

        // --- Storage: per-AtomKind decay half-life & admission tightness ---
        var kindNetFeedback: [AtomKind: Int] = [:]
        for sig in signals {
            guard let atom = atomsById[sig.atomId] else { continue }
            switch sig.eventType {
            case "helpful", "pin", "graduate", "get":
                kindNetFeedback[atom.kind, default: 0] += 1
            case "noise", "forget", "dismiss":
                kindNetFeedback[atom.kind, default: 0] -= 1
            default:
                break
            }
        }
        for (kind, net) in kindNetFeedback {
            let before = next.halfLifeDays(for: kind)
            if net >= 2 {
                let after = min(365.0, before * 1.10)
                if after > before + 0.5 {
                    next.decayHalfLifeDaysByKind[kind.rawValue] = after
                    adjustments.append(String(format: "storage.decay.%@: %.0fd -> %.0fd (net=+%d)", kind.rawValue, before, after, net))
                }
            } else if net <= -2 {
                let after = max(7.0, before * 0.85)
                if after < before - 0.5 {
                    next.decayHalfLifeDaysByKind[kind.rawValue] = after
                    adjustments.append(String(format: "storage.decay.%@: %.0fd -> %.0fd (net=%d)", kind.rawValue, before, after, net))
                }
            }
        }

        if telemetry.noiseCount >= 2 && telemetry.noiseCount > telemetry.helpfulCount {
            let prevNoise = next.admissionMaxNoiseScore
            let prevSig = next.admissionMinSignalScore
            next.admissionMaxNoiseScore = max(0.25, prevNoise - 0.03)
            next.admissionMinSignalScore = min(0.70, prevSig + 0.02)
            adjustments.append(String(format: "storage.admission.max_noise: %.2f -> %.2f; min_signal: %.2f -> %.2f", prevNoise, next.admissionMaxNoiseScore, prevSig, next.admissionMinSignalScore))
        }

        if !adjustments.isEmpty {
            next.version += 1
        }
        return (next.clamped(), adjustments)
    }

    public static func evaluateAndApply(
        store: BrainStore,
        trigger: String = "manual",
        dryRun: Bool = false
    ) -> AdaptiveTuningEvaluation {
        let activeRec = store.activePolicyRevision()
        let current = (activeRec?.policy ?? store.activeTuningPolicy()).clamped()
        let prevRevision = activeRec?.revision ?? 0
        let signals = store.recentUsageSignals(limit: 500)
        let telemetry = analyzeTelemetry(store: store, signals: signals)
        let beforeMetrics = IntelligenceBenchmarkSuite.run(policy: current)

        if current.frozen {
            return AdaptiveTuningEvaluation(
                schemaVersion: 1,
                applied: false,
                frozen: true,
                rolledBack: false,
                previousRevision: prevRevision,
                newRevision: prevRevision,
                rationale: "Policy is frozen; unfreeze to resume autonomous tuning.",
                adjustments: [],
                learnedPatternsAdded: [],
                maintenanceRan: false,
                telemetry: telemetry,
                beforeMetrics: beforeMetrics,
                afterMetrics: beforeMetrics
            )
        }

        let (candidate, adjustments) = proposePolicy(current: current, telemetry: telemetry, store: store, signals: signals)
        let learned = extractRecurringNoisePatterns(store: store, signals: signals)
        let afterMetrics = IntelligenceBenchmarkSuite.run(policy: candidate)

        // Hard non-regression gate
        let gatePassed = afterMetrics.safetyClampOk
            && afterMetrics.admission.precision >= max(0.98, beforeMetrics.admission.precision - 0.005)
            && afterMetrics.admission.recall >= max(0.95, beforeMetrics.admission.recall - 0.005)
            && afterMetrics.retrieval.exactHitAt1 >= beforeMetrics.retrieval.exactHitAt1
            && afterMetrics.retrieval.paraphraseHitAt1 >= beforeMetrics.retrieval.paraphraseHitAt1
            && afterMetrics.retrieval.ndcgAt5 >= beforeMetrics.retrieval.ndcgAt5 - 0.01
            && afterMetrics.retrieval.mrrAt1 >= beforeMetrics.retrieval.mrrAt1 - 0.01
            && afterMetrics.lifecycle.staleDemotionOk
            && afterMetrics.lifecycle.kindDecayOrderingOk
            && afterMetrics.lifecycle.quarantineRestoreOk

        let needsMaintenance = telemetry.walBytes > walAutoCheckpointThresholdBytes
            || telemetry.signalsAnalyzed >= current.autoOptimizeIntervalOps
        var maintRan = false
        if !dryRun && needsMaintenance {
            let report = store.runMaintenance(optimizeFts: true, checkpointWal: true)
            maintRan = report.optimizedSqlite || report.optimizedFts || report.walCheckpointed
        }

        guard gatePassed else {
            return AdaptiveTuningEvaluation(
                schemaVersion: 1,
                applied: false,
                frozen: false,
                rolledBack: true,
                previousRevision: prevRevision,
                newRevision: prevRevision,
                rationale: "Candidate policy failed shadow benchmark non-regression gate; kept revision \(prevRevision).",
                adjustments: adjustments,
                learnedPatternsAdded: [],
                maintenanceRan: maintRan,
                telemetry: telemetry,
                beforeMetrics: beforeMetrics,
                afterMetrics: afterMetrics
            )
        }

        var addedPatternStrings: [String] = []
        if !dryRun && !learned.isEmpty {
            for pat in learned {
                store.learnNoisePattern(pat)
                addedPatternStrings.append(pat.pattern)
            }
        } else {
            addedPatternStrings = learned.map(\.pattern)
        }

        if adjustments.isEmpty {
            return AdaptiveTuningEvaluation(
                schemaVersion: 1,
                applied: false,
                frozen: false,
                rolledBack: false,
                previousRevision: prevRevision,
                newRevision: prevRevision,
                rationale: learned.isEmpty
                    ? "Engine policy is converged for current telemetry (0 adjustments needed)."
                    : "Learned \(learned.count) recurring noise pattern(s); ranking weights unchanged.",
                adjustments: [],
                learnedPatternsAdded: addedPatternStrings,
                maintenanceRan: maintRan,
                telemetry: telemetry,
                beforeMetrics: beforeMetrics,
                afterMetrics: afterMetrics
            )
        }

        if dryRun {
            return AdaptiveTuningEvaluation(
                schemaVersion: 1,
                applied: false,
                frozen: false,
                rolledBack: false,
                previousRevision: prevRevision,
                newRevision: prevRevision,
                rationale: "Dry-run passed non-regression gate with \(adjustments.count) proposed adjustment(s).",
                adjustments: adjustments,
                learnedPatternsAdded: addedPatternStrings,
                maintenanceRan: false,
                telemetry: telemetry,
                beforeMetrics: beforeMetrics,
                afterMetrics: afterMetrics
            )
        }

        let beforeJson = encodeJson(beforeMetrics)
        let afterJson = encodeJson(afterMetrics)
        let rationale = adjustments.joined(separator: "; ")
        let newRev = (try? store.savePolicyRevision(PolicyRevisionRecord(
            policy: candidate,
            rationale: rationale,
            trigger: trigger,
            metricsBeforeJson: beforeJson,
            metricsAfterJson: afterJson,
            active: true,
            frozen: false
        ))) ?? prevRevision

        return AdaptiveTuningEvaluation(
            schemaVersion: 1,
            applied: true,
            frozen: false,
            rolledBack: false,
            previousRevision: prevRevision,
            newRevision: newRev,
            rationale: rationale,
            adjustments: adjustments,
            learnedPatternsAdded: addedPatternStrings,
            maintenanceRan: maintRan,
            telemetry: telemetry,
            beforeMetrics: beforeMetrics,
            afterMetrics: afterMetrics
        )
    }

    @discardableResult
    public static func rollback(store: BrainStore, toRevision: Int? = nil) -> PolicyRevisionRecord? {
        if let target = toRevision {
            return try? store.activatePolicyRevision(revision: target)
        }
        let history = store.policyRevisionHistory(limit: 10)
        guard let active = history.first(where: \.active),
              let previous = history.first(where: { $0.revision < active.revision }) else {
            return nil
        }
        return try? store.activatePolicyRevision(revision: previous.revision)
    }

    @discardableResult
    public static func applyFeedback(
        store: BrainStore,
        atomId: String,
        rating rawRating: String,
        surface: String,
        reason: String = "",
        quarantineIfNoise: Bool = false
    ) -> Bool {
        let rating = rawRating.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard rating == "helpful" || rating == "noise" else { return false }

        store.recordUsageSignal(UsageSignalRecord(
            surface: surface.lowercased(),
            eventType: rating,
            query: reason,
            atomId: atomId
        ))

        if rating == "helpful" {
            let rate = store.activeTuningPolicy().hebbianLearningRate
            return store.reinforceAtom(id: atomId, factor: rate) != nil
        } else {
            let penalized = store.penalizeAtom(id: atomId, factor: 0.45) != nil
            if quarantineIfNoise {
                _ = store.quarantineAtom(
                    id: atomId,
                    reason: reason.isEmpty ? "User marked as noise" : reason,
                    noiseScore: 0.90,
                    patternSignature: "user_feedback"
                )
            }
            let signals = store.recentUsageSignals(limit: 500)
            let learned = extractRecurringNoisePatterns(store: store, signals: signals)
            for pat in learned {
                store.learnNoisePattern(pat)
            }
            return penalized || quarantineIfNoise
        }
    }

    private static func encodeJson<T: Encodable>(_ value: T) -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return (try? enc.encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    private static func stableHashHex(_ text: String) -> String {
        var h: UInt64 = 14695981039346656037
        for b in text.utf8 {
            h ^= UInt64(b)
            h &*= 1099511628211
        }
        return String(format: "%016llx", h)
    }
}
