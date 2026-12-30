@testable import FerroMemoriesKit
import Foundation
import XCTest

final class IntelligenceBenchmarkTests: XCTestCase {
    private func makeTempDir(_ prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testIntelligenceBenchmarkSuiteMeetsPrecisionRecallAndRetrievalTargets() {
        let report = IntelligenceBenchmarkSuite.run()

        XCTAssertTrue(report.safetyClampOk, "Adversarial extreme policy must be safely clamped")
        XCTAssertGreaterThanOrEqual(report.admission.precision, 0.98, "Admission precision \(report.admission.precision) < 0.98 (FP=\(report.admission.falsePositives))")
        XCTAssertGreaterThanOrEqual(report.admission.recall, 0.95, "Admission recall \(report.admission.recall) < 0.95 (FN=\(report.admission.falseNegatives))")

        XCTAssertEqual(report.retrieval.exactHitAt1, 1.0, "Exact identifier Hit@1 must be 1.0")
        XCTAssertEqual(report.retrieval.paraphraseHitAt1, 1.0, "Paraphrase Hit@1 must be 1.0")
        XCTAssertGreaterThanOrEqual(report.retrieval.ndcgAt5, 0.90)
        XCTAssertGreaterThanOrEqual(report.retrieval.mrrAt1, 0.90)
        XCTAssertGreaterThanOrEqual(report.retrieval.uniqueFactRatio, 0.85)
        XCTAssertLessThan(report.retrieval.p95LatencyMs, 10.0)

        XCTAssertTrue(report.lifecycle.staleDemotionOk)
        XCTAssertTrue(report.lifecycle.kindDecayOrderingOk)
        XCTAssertTrue(report.lifecycle.quarantineRestoreOk)
        XCTAssertEqual(report.lifecycle.duplicateFoldRate, 1.0)
    }

    func testRealWorldLiveNoisePatternsRejectedBeforePromotion() {
        let lines = [
            // Genuine failure starts pendingFailure
            #"{"type":"function_call","name":"exec_command","arguments":"{\"command\":\"swift test\"}"}"#,
            #"{"type":"function_call_output","exit_code":1,"output":"error: G004 digest mismatch in plugger.lock"}"#,
            // Read-only file inspection must NOT satisfy pendingFailure
            #"{"type":"function_call","name":"read_file","arguments":"{\"path\":\"plugger.lock\"}"}"#,
            #"{"type":"tool_result","content":"Showing lines 1-320 of 790\n1│ import Darwin\n2│ import Foundation"}"#,
            // Truncation wrapper must NOT satisfy pendingFailure
            #"{"type":"function_call_output","exit_code":0,"output":"The tool's output was truncated due to being too long. Total output lines: 900"}"#,
            // Tabular stdout dump must NOT promote a FixPlaybook
            #"{"type":"function_call","name":"exec_command","arguments":"{\"command\":\"status\"}"}"#,
            #"{"type":"function_call_output","exit_code":1,"output":"error: EXIT_1 in ../vitest/vitest.mjs"}"#,
            #"{"type":"function_call_output","exit_code":0,"output":"URGENT 3 3 HIGH 18 18 MEDIUM 27 27 LOW 5 5 CLOSE 16 18 EPICS 8 8"}"#,
            // Real fix with valid path + error sig MUST promote
            #"{"type":"function_call","name":"exec_command","arguments":"{\"command\":\"ferro test .\"}"}"#,
            #"{"type":"function_call_output","exit_code":1,"output":"error: G004 digest mismatch in plugger.lock"}"#,
            #"{"type":"function_call_output","exit_code":0,"output":"VERIFIED FIX: Recomputed FIPS 180-4 SHA-256 digests in plugger.lock and all tests passed."}"#,
        ]

        let turns = HarnessWatcherService.extractTurns(fromLines: lines, harnessId: "codex", repoSlug: "helms-ai/ferro-memories")
        let promoted = turns.filter(\.verifiedFix)
        XCTAssertEqual(promoted.count, 1, "Expected exactly 1 genuine fix promoted, got \(promoted.map(\.title))")
        XCTAssertEqual(promoted.first?.errorSig, "G004")
        XCTAssertEqual(promoted.first?.citedPath, "plugger.lock")
    }

    func testPolicyClampingAndSQLiteV2MigrationRoundtrip() throws {
        let dir = try makeTempDir("fm_v2_intel")
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbURL = dir.appendingPathComponent("brain.db")

        let store = BrainStore(persistenceURL: dbURL, seedDemoData: false)

        // Usage signals roundtrip
        store.recordUsageSignal(UsageSignalRecord(
            surface: "mcp",
            eventType: "search",
            query: "G004",
            queryClass: QueryIntent.errorDebug.rawValue,
            hitIds: ["a1", "a2"],
            latencyMs: 0.4,
            usedTokens: 120,
            budgetTokens: 600
        ))
        store.recordUsageSignal(UsageSignalRecord(
            surface: "mcp",
            eventType: "get",
            query: "G004",
            queryClass: QueryIntent.errorDebug.rawValue,
            atomId: "a1",
            latencyMs: 0.2
        ))
        let sigs = store.recentUsageSignals(limit: 10)
        XCTAssertEqual(sigs.count, 2)

        // Hostile policy saved -> clamped safely, rollback works, freeze persists
        let hostile = EngineTuningPolicy(
            version: 7,
            bm25FieldWeights: Bm25FieldWeights(errorSig: -9, citedPath: 100, title: 0, summary: 50, body: -1),
            rrfWeightsByIntent: [
                QueryIntent.errorDebug.rawValue: RrfWeightVector(bm25: 100, dense: 0, graph: -5, freshness: 0.0, trust: 0, hebbian: 5, recency: 5),
            ],
            decayHalfLifeDaysByKind: [AtomKind.architecture.rawValue: 1.0, AtomKind.openThread.rawValue: 9999.0],
            hebbianLearningRate: 9.0,
            admissionMinSignalScore: -1.0,
            admissionMaxNoiseScore: 0.99,
            nearDuplicateThreshold: 0.05,
            mmrDiversityLambda: 2.0,
            spreadingActivationMaxHops: 9,
            denseVectorMinSalience: -5.0,
            autoOptimizeIntervalOps: 1,
            frozen: false
        )
        let rev1 = try store.savePolicyRevision(PolicyRevisionRecord(policy: .baseline, rationale: "baseline", trigger: "init"))
        let rev2 = try store.savePolicyRevision(PolicyRevisionRecord(policy: hostile, rationale: "hostile clamp test", trigger: "test"))
        XCTAssertGreaterThan(rev2, rev1)

        let active = store.activeTuningPolicy()
        XCTAssertGreaterThanOrEqual(active.weights(for: .errorDebug).freshness, 0.70)
        XCTAssertLessThanOrEqual(active.admissionMaxNoiseScore, 0.65)
        XCTAssertGreaterThanOrEqual(active.admissionMinSignalScore, 0.25)
        XCTAssertGreaterThanOrEqual(active.halfLifeDays(for: .architecture), 7.0)
        XCTAssertLessThanOrEqual(active.halfLifeDays(for: .openThread), 365.0)
        XCTAssertEqual(active.spreadingActivationMaxHops, 2)

        try store.setPolicyFrozen(true)
        XCTAssertTrue(store.activePolicyRevision()?.frozen ?? false)

        let rolled = try store.activatePolicyRevision(revision: rev1)
        XCTAssertEqual(rolled?.revision, rev1)
        XCTAssertEqual(store.policyRevisionHistory(limit: 10).count, 2)

        // Quarantine -> restore -> prune roundtrip
        let atom = try store.remember(MemoryAtom(
            id: "q_test_1",
            kind: .fixPlaybook,
            title: "Showing lines 1-100 of 500",
            summary: "Showing lines 1-100 of 500 raw dump",
            citedPaths: []
        ))
        XCTAssertTrue(store.quarantineAtom(id: atom.id, reason: "file_read_dump", noiseScore: 0.85))
        XCTAssertFalse(store.atoms.contains(where: { $0.id == atom.id }))
        XCTAssertEqual(store.listQuarantinedAtoms().count, 1)

        let restored = store.restoreQuarantinedAtom(atomId: atom.id)
        XCTAssertEqual(restored?.id, atom.id)
        XCTAssertTrue(store.atoms.contains(where: { $0.id == atom.id }))

        XCTAssertTrue(store.quarantineAtom(id: atom.id, reason: "file_read_dump", noiseScore: 0.85))
        XCTAssertTrue(store.pruneQuarantinedAtom(atomId: atom.id))
        XCTAssertTrue(store.listQuarantinedAtoms().isEmpty)

        // Learned noise pattern roundtrip
        store.learnNoisePattern(LearnedNoisePattern(signature: "sig_raw_dump", pattern: "raw_telemetry_blob", source: "feedback"))
        XCTAssertEqual(store.listLearnedNoisePatterns(activeOnly: true).count, 1)
        let blocked = MemoryAdmissionClassifier.evaluate(
            title: "Fix issue with parser",
            summary: "Contains raw_telemetry_blob from stdout dump",
            kind: .fixPlaybook,
            errorSig: "EXIT_1",
            citedPaths: ["src/parser.swift"],
            learnedPatterns: store.listLearnedNoisePatterns(activeOnly: true)
        )
        XCTAssertFalse(blocked.admitted)
        XCTAssertEqual(blocked.matchedPattern, "learned:sig_raw_dump")

        // Storage telemetry & maintenance
        let telemetry = store.storageTelemetry()
        XCTAssertGreaterThan(telemetry.dbBytes, 0)
        XCTAssertEqual(telemetry.signalsCount, 2)
        let maint = store.runMaintenance(optimizeFts: true, checkpointWal: true)
        XCTAssertTrue(maint.optimizedSqlite)
        XCTAssertTrue(maint.optimizedFts)
    }

    func testMmrDiversityPackingPreventsNearDuplicateTokenWaste() throws {
        let store = BrainStore(persistenceURL: nil, seedDemoData: false)
        // 3 near-duplicate atoms + 1 distinct relevant atom
        for i in 1...3 {
            _ = try store.remember(MemoryAtom(
                id: "dup_\(i)",
                kind: .fixPlaybook,
                title: "Fix G004 digest mismatch in plugger.lock variant \(i)",
                summary: "Recompute FIPS 180-4 SHA-256 digests in plugger.lock after editing provider source files.",
                repoSlug: "helms-ai/ferro-memories",
                citedPaths: ["plugger.lock"],
                errorSig: "G004",
                synapticWeight: 0.90
            ), notify: false)
        }
        _ = try store.remember(MemoryAtom(
            id: "distinct_ci",
            kind: .gotcha,
            title: "Run ferro check before G004 CI lockfile gate",
            summary: "Local check detects missing hashes in plugger.lock before pushing CI workflows.",
            repoSlug: "helms-ai/ferro-memories",
            citedPaths: ["scripts/verify-crossplatform-ci.sh"],
            errorSig: "G004",
            synapticWeight: 0.85
        ), notify: false)

        let res = store.search(query: "G004 plugger.lock", budgetTokens: 160)
        XCTAssertEqual(res.truncatedCards, 0)
        XCTAssertLessThanOrEqual(res.usedTokens, 160)
        let ids = res.hits.map(\.id)
        XCTAssertTrue(ids.contains("distinct_ci"), "MMR packing should surface the distinct G004 atom instead of only near-clones; got \(ids)")
    }

    func testAdaptiveEngineClosedLoopTuningFeedbackLearningAndRollback() throws {
        let dir = try makeTempDir("fm_adaptive_loop")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = BrainStore(persistenceURL: dir.appendingPathComponent("brain.db"), seedDemoData: false)

        // Baseline revision
        let baseRev = try store.savePolicyRevision(PolicyRevisionRecord(policy: .baseline, rationale: "baseline", trigger: "init"))

        let good = try store.remember(MemoryAtom(
            id: "ad_good",
            kind: .fixPlaybook,
            title: "Fix G004 digest mismatch in plugger.lock",
            summary: "Recompute SHA-256 digests in plugger.lock after editing provider source files.",
            repoSlug: "helms-ai/ferro-memories",
            citedPaths: ["plugger.lock"],
            errorSig: "G004"
        ))
        let n1 = try store.remember(MemoryAtom(
            id: "ad_n1",
            kind: .openThread,
            title: "Routine telemetry dump noise payload one",
            summary: "Repeating noisy boilerplate alpha omega for session 1.",
            repoSlug: "helms-ai/ferro-memories"
        ))
        let n2 = try store.remember(MemoryAtom(
            id: "ad_n2",
            kind: .openThread,
            title: "Routine telemetry dump noise payload two",
            summary: "Repeating noisy boilerplate alpha omega for session 2.",
            repoSlug: "helms-ai/ferro-memories"
        ))

        // Simulate telemetry: conceptual reformulation misses + expansions + helpful + repeated noise feedback
        let t0 = Date()
        store.recordUsageSignal(UsageSignalRecord(surface: "mcp", eventType: "search", query: "prevent secret egress design", queryClass: QueryIntent.conceptualDesign.rawValue, hitIds: [good.id], latencyMs: 0.4, usedTokens: 540, budgetTokens: 600, createdAt: t0))
        store.recordUsageSignal(UsageSignalRecord(surface: "mcp", eventType: "search", query: "secret egress privacy rules", queryClass: QueryIntent.conceptualDesign.rawValue, hitIds: [good.id], latencyMs: 0.5, usedTokens: 550, budgetTokens: 600, createdAt: t0.addingTimeInterval(12)))
        store.recordUsageSignal(UsageSignalRecord(surface: "mcp", eventType: "search", query: "privacy egress machine rules", queryClass: QueryIntent.conceptualDesign.rawValue, hitIds: [good.id], latencyMs: 0.4, usedTokens: 560, budgetTokens: 600, createdAt: t0.addingTimeInterval(25)))
        store.recordUsageSignal(UsageSignalRecord(surface: "mcp", eventType: "get", atomId: good.id, createdAt: t0.addingTimeInterval(40)))
        store.recordUsageSignal(UsageSignalRecord(surface: "cli", eventType: "get", atomId: good.id, createdAt: t0.addingTimeInterval(45)))
        store.recordUsageSignal(UsageSignalRecord(surface: "ui", eventType: "get", atomId: good.id, createdAt: t0.addingTimeInterval(50)))
        XCTAssertTrue(AdaptiveEngineController.applyFeedback(store: store, atomId: good.id, rating: "helpful", surface: "ui"))
        XCTAssertTrue(AdaptiveEngineController.applyFeedback(store: store, atomId: n1.id, rating: "noise", surface: "ui", quarantineIfNoise: true))
        XCTAssertTrue(AdaptiveEngineController.applyFeedback(store: store, atomId: n2.id, rating: "noise", surface: "ui", quarantineIfNoise: true))

        // Closed-loop shadow evaluation & apply
        let eval = AdaptiveEngineController.evaluateAndApply(store: store, trigger: "test_loop", dryRun: false)
        XCTAssertTrue(eval.applied, "Expected adaptive policy to apply, rationale=\(eval.rationale)")
        XCTAssertFalse(eval.rolledBack)
        XCTAssertGreaterThan(eval.newRevision, baseRev)
        XCTAssertFalse(eval.adjustments.isEmpty)
        XCTAssertTrue(eval.afterMetrics.safetyClampOk)

        // Learned noise pattern must block future matching admissions
        let patterns = store.listLearnedNoisePatterns(activeOnly: true)
        XCTAssertFalse(patterns.isEmpty)
        let blocked = MemoryAdmissionClassifier.evaluate(
            title: "Fix issue with parser",
            summary: "Repeating noisy boilerplate alpha omega for session 3.",
            kind: .fixPlaybook,
            errorSig: "EXIT_1",
            citedPaths: ["src/parser.swift"],
            learnedPatterns: patterns
        )
        XCTAssertFalse(blocked.admitted)

        // Freeze prevents further auto-tuning
        try store.setPolicyFrozen(true)
        let frozen = AdaptiveEngineController.evaluateAndApply(store: store, trigger: "test_frozen", dryRun: false)
        XCTAssertFalse(frozen.applied)
        XCTAssertTrue(frozen.frozen)

        // Rollback restores baseline revision
        let rolled = AdaptiveEngineController.rollback(store: store)
        XCTAssertEqual(rolled?.revision, baseRev)
    }

    func testMultiKindTranscriptExtractionPromotesDecisionsAndPreferences() {
        let lines = [
            #"{"role":"user","content":"Decision: Sync Ed25519-signed BLAKE3 Merkle-DAG atoms instead of raw dense vectors across Synapse transports."}"#,
            #"{"role":"user","content":"Preference: Always create git worktrees under ~/.worktrees/<repo>/ and prune them immediately after PR merge."}"#,
            #"{"role":"assistant","content":"Gotcha: URL.resolvingSymlinksInPath() strips /private from /private/var while FSEvents emits /private/var; use Darwin.realpath."}"#,
            #"{"role":"assistant","content":"Showing lines 1-320 of 790 import Darwin import Foundation"}"#,
            #"{"type":"function_call","name":"exec_command","arguments":"{\"command\":\"ferro test .\"}"}"#,
            #"{"type":"function_call_output","exit_code":1,"output":"error: G004 digest mismatch in plugger.lock"}"#,
            #"{"type":"function_call_output","exit_code":0,"output":"VERIFIED FIX: Recomputed FIPS 180-4 SHA-256 digests in plugger.lock and all tests passed."}"#,
        ]

        let turns = HarnessWatcherService.extractTurns(fromLines: lines, harnessId: "claude", repoSlug: "helms-ai/ferro-memories")
        let store = BrainStore(persistenceURL: nil, seedDemoData: false)
        let report = store.ingestSession(turns, headCommit: "abc1234", notify: false)
        XCTAssertGreaterThanOrEqual(report.atomsPromoted, 4)

        let kinds = Set(store.atoms.map(\.kind))
        XCTAssertTrue(kinds.contains(.decision), "Expected Decision atom, got \(kinds)")
        XCTAssertTrue(kinds.contains(.preference), "Expected Preference atom, got \(kinds)")
        XCTAssertTrue(kinds.contains(.gotcha), "Expected Gotcha atom, got \(kinds)")
        XCTAssertTrue(kinds.contains(.fixPlaybook), "Expected FixPlaybook atom, got \(kinds)")
        XCTAssertFalse(store.atoms.contains(where: { $0.title.contains("Showing lines") }))
    }

    func testDenseVectorCosineAndAdaptiveMultiHopGraphActivationInSearch() throws {
        let dir = try makeTempDir("fm_vec_graph")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = BrainStore(persistenceURL: dir.appendingPathComponent("brain.db"), seedDemoData: false)

        let aAligned = try store.remember(MemoryAtom(
            id: "vec_aligned",
            kind: .architecture,
            title: "Alpha component overview",
            summary: "Generic neutral description for semantic vector test.",
            repoSlug: "helms-ai/ferro-memories"
        ))
        let aOrth = try store.remember(MemoryAtom(
            id: "vec_orth",
            kind: .architecture,
            title: "Beta component overview",
            summary: "Generic neutral description for semantic vector test.",
            repoSlug: "helms-ai/ferro-memories"
        ))
        let aHop1 = try store.remember(MemoryAtom(
            id: "g_hop1",
            kind: .gotcha,
            title: "Intermediate lockfile verification step",
            summary: "Bridge atom linked from primary anchor.",
            repoSlug: "helms-ai/ferro-memories"
        ))
        let aHop2 = try store.remember(MemoryAtom(
            id: "g_hop2",
            kind: .decision,
            title: "Upstream contract pinning policy",
            summary: "Two-hop linked atom discovered via spreading activation.",
            repoSlug: "helms-ai/ferro-memories"
        ))
        let aErr = try store.remember(MemoryAtom(
            id: "g_err",
            kind: .fixPlaybook,
            title: "Fix G004 digest mismatch in plugger.lock",
            summary: "Recompute FIPS 180-4 SHA-256 digests in plugger.lock.",
            repoSlug: "helms-ai/ferro-memories",
            citedPaths: ["plugger.lock"],
            errorSig: "G004"
        ))

        try store.storeAtomVector(atomId: aAligned.id, vector: [1.0, 0.0, 0.0, 0.0])
        try store.storeAtomVector(atomId: aOrth.id, vector: [0.0, 1.0, 0.0, 0.0])

        let vecRes = store.search(query: "component", budgetTokens: 600, queryVector: [0.99, 0.05, 0.0, 0.0])
        XCTAssertEqual(vecRes.hits.first?.id, aAligned.id, "Dense vector cosine should rank vec_aligned above vec_orth")

        // Graph spreading activation: 1-hop vs 2-hop
        try store.upsertGraphEdge(GraphEdge(fromId: aErr.id, toId: aHop1.id, relation: "links", weight: 0.95))
        try store.upsertGraphEdge(GraphEdge(fromId: aHop1.id, toId: aHop2.id, relation: "links", weight: 0.95))

        var p1 = EngineTuningPolicy.baseline
        p1.spreadingActivationMaxHops = 1
        store.setTuningPolicy(p1)
        let r1 = store.search(query: "G004", budgetTokens: 800)
        XCTAssertTrue(r1.hits.contains(where: { $0.id == aHop1.id }), "1-hop must surface g_hop1")
        XCTAssertFalse(r1.hits.contains(where: { $0.id == aHop2.id }), "1-hop should not boost 2-hop g_hop2")

        var p2 = EngineTuningPolicy.baseline
        p2.spreadingActivationMaxHops = 2
        store.setTuningPolicy(p2)
        let r2 = store.search(query: "G004", budgetTokens: 800)
        XCTAssertTrue(r2.hits.contains(where: { $0.id == aHop2.id }), "2-hop must surface g_hop2")

        let exp = try XCTUnwrap(store.explainRanking(query: "G004", atomId: aErr.id))
        XCTAssertEqual(exp.queryIntent, QueryIntent.errorDebug.rawValue)
        XCTAssertEqual(exp.atomId, aErr.id)
        XCTAssertGreaterThan(exp.salience, 0.0)
    }
}
