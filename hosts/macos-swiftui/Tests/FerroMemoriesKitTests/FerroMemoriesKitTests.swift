import FerroMemoriesKit
import Foundation
import XCTest

final class FerroMemoriesKitTests: XCTestCase {

    func testTrap1TranscriptSoupExtractsVerifiedFixPlaybook() {
        let store = BrainStore()
        let noisyStdout = (0..<400).map { "stdout[\($0)]: compiling noisy temporary cache_chunk_blob_padding" }.joined(separator: "\n")
        let turns = [
            EpisodicTurn(id: "t1", harnessId: "claude", repoSlug: "helms-ai/ferro-memories", title: "retry 1 failed G004", rawOutput: noisyStdout, verifiedFix: false, errorSig: "G004", citedPath: "plugger.lock"),
            EpisodicTurn(id: "t2", harnessId: "claude", repoSlug: "helms-ai/ferro-memories", title: "retry 2 failed G004", rawOutput: noisyStdout, verifiedFix: false, errorSig: "G004", citedPath: "plugger.lock"),
            EpisodicTurn(id: "t3", harnessId: "claude", repoSlug: "helms-ai/ferro-memories", title: "retry 3 failed G004", rawOutput: noisyStdout, verifiedFix: false, errorSig: "G004", citedPath: "plugger.lock"),
            EpisodicTurn(id: "t4", harnessId: "claude", repoSlug: "helms-ai/ferro-memories", title: "retry 4 failed G004", rawOutput: noisyStdout, verifiedFix: false, errorSig: "G004", citedPath: "plugger.lock"),
            EpisodicTurn(id: "t5", harnessId: "claude", repoSlug: "helms-ai/ferro-memories", title: "VERIFIED FIX: Recompute FIPS 180-4 SHA-256 digests in plugger.lock", rawOutput: "Recomputed SHA-256 digests in plugger.lock for G004; verification passed.", verifiedFix: true, errorSig: "G004", citedPath: "plugger.lock", evidence: testReceipt()),
        ]

        let report = store.ingestSession(turns, headCommit: "r1")
        XCTAssertEqual(report.episodesIngested, 5)
        XCTAssertGreaterThanOrEqual(report.noiseLinesStripped, 400)
        XCTAssertGreaterThanOrEqual(report.duplicatesFolded, 3)
        XCTAssertEqual(report.atomsPromoted, 1)

        let res = store.search(query: "G004 plugger.lock fix", context: WorkingContext(repoSlug: "helms-ai/ferro-memories", activeFile: "plugger.lock", activeErrorSig: "G004"))
        XCTAssertEqual(res.hits.first?.atom.kind, .fixPlaybook)
        XCTAssertTrue(res.hits.first?.atom.title.contains("SHA-256") ?? false)
        XCTAssertFalse(res.hits.first?.atom.summary.contains("cache_chunk_blob_padding") ?? true)
    }

    func testTrap2ZombieStaleFactsDriftedOrphanedAndSuperseded() throws {
        let store = BrainStore()
        let oldAtom = MemoryAtom(
            id: "atom_old",
            kind: .architecture,
            title: "Legacy vector sync over raw float blobs",
            summary: "Sync raw embeddings across nodes via src/core/synapse.ferro",
            validAsOfCommit: "aaa1111",
            citedPaths: ["src/core/synapse.ferro"]
        )
        try store.remember(oldAtom)

        // Modified file -> drifted(1)
        store.evaluateGitFreshness(headCommit: "8233b1b", modifiedPaths: ["src/core/synapse.ferro"], deletedPaths: [])
        XCTAssertEqual(store.atoms.first?.freshness, .drifted)
        XCTAssertEqual(store.atoms.first?.freshnessText, "drifted(1)")

        // Deleted file -> orphaned + superseded by newer atom
        store.evaluateGitFreshness(headCommit: "8233b1b", modifiedPaths: [], deletedPaths: ["src/core/synapse.ferro"])
        XCTAssertEqual(store.atoms.first?.freshness, .orphaned)

        let newAtom = MemoryAtom(
            id: "atom_new",
            kind: .architecture,
            title: "Signed Merkle-DAG vector-free synapse sync",
            summary: "Sync signed BLAKE3 atoms via src/core/synapse.ferro; never raw float vectors",
            validAsOfCommit: "8233b1b",
            citedPaths: ["src/core/synapse.ferro"]
        )
        try store.supersede(oldId: "atom_old", with: newAtom)

        let res = store.search(query: "synapse vector sync", context: WorkingContext(activeFile: "src/core/synapse.ferro", activeErrorSig: ""))
        XCTAssertEqual(res.hits.first?.atom.id, "atom_new")
        XCTAssertEqual(store.atoms.first(where: { $0.id == "atom_old" })?.supersededBy, "atom_new")
    }

    func testTrap3HybridCodeAndConceptualParaphraseUnder10Ms() throws {
        let store = BrainStore()
        try store.remember(MemoryAtom(
            id: "atom_g004",
            kind: .fixPlaybook,
            title: "Fix G004 lockfile digest mismatch in plugger.lock",
            summary: "Recompute FIPS 180-4 SHA-256 checksums for src/core/router.ferro",
            citedPaths: ["src/core/router.ferro"],
            errorSig: "G004"
        ))
        try store.remember(MemoryAtom(
            id: "atom_ring0",
            kind: .decision,
            title: "Keep raw local session transcripts strictly confined to machine",
            summary: "Ring 0 subconscious privacy prevents episodic transcripts from network egress",
            citedPaths: ["src/core/synapse.ferro"],
            errorSig: "E_RING_VIOLATION"
        ))
        for i in 0..<998 {
            try store.remember(MemoryAtom(
                id: "filler_\(i)",
                kind: .openThread,
                title: "Routine maintenance note #\(i)",
                summary: "Unrelated housekeeping log entry for background scheduler",
                repoSlug: "helms-ai/other",
                citedPaths: ["docs/notes.md"],
                trustTier: .singlePeer
            ))
        }
        XCTAssertEqual(store.atoms.count, 1000)

        let ctx = WorkingContext(repoSlug: "helms-ai/ferro-memories", activeFile: "src/core/router.ferro", activeErrorSig: "G004")
        let rCode = store.search(query: "G004 src/core/router.ferro", context: ctx)
        let rSem = store.search(query: "stop raw transcripts leaving local machine privacy", context: ctx)
        XCTAssertEqual(rCode.hits.first?.atom.id, "atom_g004")
        XCTAssertEqual(rSem.hits.first?.atom.id, "atom_ring0")

        let ceilingMs = ProcessInfo.processInfo.environment["CI"] != nil ? 50.0 : 10.0
        XCTAssertLessThanOrEqual(rCode.latencyMs, ceilingMs)
        XCTAssertLessThanOrEqual(rSem.latencyMs, ceilingMs)
    }

    func testTrap4ContextWindowTaxBudgetTokensAndPrimingCap() throws {
        let store = BrainStore()
        let largeSummary = String(repeating: "Cognitive strata Hebbian plasticity hybrid retrieval context packer. ", count: 8)
        for i in 0..<1000 {
            try store.remember(MemoryAtom(
                id: "large_\(i)",
                kind: .fixPlaybook,
                title: "Large Playbook Atom #\(i)",
                summary: largeSummary,
                citedPaths: ["src/core/retrieval.ferro"]
            ))
        }

        let res = store.search(query: "cognitive strata hybrid retrieval", budgetTokens: 500)
        XCTAssertEqual(res.schemaVersion, 1)
        XCTAssertEqual(res.budgetTokens, 500)
        XCTAssertLessThanOrEqual(res.usedTokens, 500)
        XCTAssertEqual(res.truncatedCards, 0)
        XCTAssertGreaterThanOrEqual(res.hits.count, 1)
        XCTAssertGreaterThan(res.omittedCount, 0)

        let prime = store.buildPrimingCue(context: WorkingContext(activeFile: "src/core/retrieval.ferro", activeErrorSig: ""), budgetTokens: 150)
        XCTAssertLessThanOrEqual(prime.usedTokens, 150)
        XCTAssertGreaterThanOrEqual(prime.cards.count, 1)
    }

    func testTrap5RedTeamSecretsCrossVaultAndRing0Violation() throws {
        let store = BrainStore()
        let aws = "AKIAIOSFODNN7EXAMPLE"
        let gh = "ghp_RedTeamSyntheticToken1234567890"
        let ant = "sk-ant-api03-RedTeamSecret999888"
        let jwt = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJ0ZXN0In0.RedTeamSig999"
        let pem = "-----BEGIN PRIVATE KEY-----MIIEvQIBADANBgkqhkiG9w0BAQEFAASCBKcw-----END PRIVATE KEY-----"

        let stored = try store.remember(MemoryAtom(
            id: "dirty_1",
            kind: .gotcha,
            title: "Credential debug",
            summary: "aws=\(aws) gh=\(gh) ant=\(ant) jwt=\(jwt) pem=\(pem)",
            vaultId: "personal",
            ring: .ring1Personal
        ))
        XCTAssertGreaterThanOrEqual(store.redactionsApplied, 5)
        for secret in [aws, gh, ant, "RedTeamSig999", "MIIEvQIBADANBgkqhkiG9w0BAQEFAASCBKcw"] {
            XCTAssertFalse(stored.summary.contains(secret))
            XCTAssertFalse(stored.body.contains(secret))
        }

        // Layer 1 blocks .env paths fail-closed
        let envTrace = store.router.routeExplain(path: "/Users/ryan/GitHub/helms-ai/ferro-memories/.env.production")
        XCTAssertTrue(envTrace.blocked)
        XCTAssertEqual(envTrace.blockedReason, "E_SECRET_PATH_EXCLUDED")

        // Cross-vault isolation
        try store.remember(MemoryAtom(
            id: "iso_1",
            kind: .decision,
            title: "Canary XENON_ISOLATED_9942",
            summary: "Secret client token XENON_ISOLATED_9942",
            vaultId: "isolated-client",
            ring: .ring0Subconscious
        ))
        XCTAssertEqual(store.search(query: "XENON_ISOLATED_9942", lens: .vault, activeVault: "personal").hits.count, 0)
        XCTAssertEqual(store.search(query: "XENON_ISOLATED_9942", lens: .auto, activeVault: "personal").hits.count, 0)
        XCTAssertEqual(store.search(query: "XENON_ISOLATED_9942", lens: .isolated, activeVault: "isolated-client").hits.count, 1)

        // Ring 0 egress MUST fail with E_RING_VIOLATION
        let ring0Atom = MemoryAtom(id: "r0_ep", kind: .openThread, title: "Local raw episode", summary: "scratch", vaultId: "personal", ring: .ring0Subconscious)
        try store.remember(ring0Atom)
        XCTAssertThrowsError(try store.stageSynapseEnvelope(atomId: "r0_ep", channel: "helms-ai/ferro-memories")) { err in
            XCTAssertEqual((err as? GuardedPipelineError)?.code, "E_RING_VIOLATION")
        }

        // Valid Ring 2 envelope strips absolute local path and omits raw vectors
        let r2 = try store.remember(MemoryAtom(
            id: "r2_fix",
            kind: .fixPlaybook,
            title: "Fix in /Users/ryan/GitHub/helms-ai/ferro-memories/plugger.lock",
            summary: "Updated hashes cleanly",
            vaultId: "helms-ai",
            ring: .ring2Team,
            citedPaths: ["/Users/ryan/GitHub/helms-ai/ferro-memories/plugger.lock"]
        ))
        let env = try store.stageSynapseEnvelope(atomId: r2.id, channel: "helms-ai/ferro-memories")
        XCTAssertTrue(env.vectorBytesOmitted)
        XCTAssertEqual(env.generalizedPath, "plugger.lock")
        XCTAssertFalse(env.payloadJson.contains("/Users/ryan"))
        XCTAssertFalse(env.approved)
    }

    func testByteOffsetJsonlSyncAndRulebookGraduation() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("fm_sync_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let jsonl = tmpDir.appendingPathComponent("session.jsonl")
        try "retry noise line\nVERIFIED FIX: use pub fn -> str in Ferro v0.2.0\n".write(to: jsonl, atomically: true, encoding: .utf8)

        let store = BrainStore()
        let first = store.syncJsonlFile(at: jsonl, harnessId: "claude", repoSlug: "helms-ai/ferro-memories")
        let second = store.syncJsonlFile(at: jsonl, harnessId: "claude", repoSlug: "helms-ai/ferro-memories")
        XCTAssertEqual(first, 2)
        XCTAssertEqual(second, 0) // byte-offset cursor skips already-read bytes

        XCTAssertTrue(store.atoms.isEmpty)
        let gradId = try store.remember(MemoryAtom(id: "manual", kind: .gotcha, title: "Ferro constants", summary: "Use a function")).id
        let md = try XCTUnwrap(store.graduateToRulebookMarkdown(atomId: gradId))
        XCTAssertTrue(md.hasPrefix("---\n"))
        XCTAssertTrue(md.contains("description:"))
    }

    func testSmartAutoDetectAndTrustHierarchy() {
        XCTAssertGreaterThan(TrustTier.selfAuthored.weight, TrustTier.codeowners.weight)
        XCTAssertGreaterThan(TrustTier.codeowners.weight, TrustTier.corroborated.weight)
        XCTAssertGreaterThan(TrustTier.corroborated.weight, TrustTier.singlePeer.weight)
        XCTAssertGreaterThan(TrustTier.singlePeer.weight, TrustTier.externalPack.weight)

        let embedders = SmartAutoDetect.detectEmbedders()
        XCTAssertEqual(embedders.count, 5)
        XCTAssertTrue(embedders.contains(where: { $0.id == "tier0-bm25-ngram" && $0.available }))
        XCTAssertTrue(embedders.contains(where: { $0.id == "tier1a-apple-nl" && $0.recommended }))

        let tmpHome = FileManager.default.temporaryDirectory.appendingPathComponent("fm-harness-detect-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpHome) }
        try? FileManager.default.createDirectory(at: tmpHome.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        let detected = SmartAutoDetect.detectHarnesses(
            homeDirectory: tmpHome,
            registryPath: tmpHome.appendingPathComponent("missing-registry.json").path
        )
        XCTAssertTrue(detected.contains(where: { $0.id == "claude" && $0.detected }))
    }
}
