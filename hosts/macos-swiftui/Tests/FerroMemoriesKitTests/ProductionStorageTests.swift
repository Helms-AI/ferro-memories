import FerroMemoriesKit
import Foundation
import XCTest

final class ProductionStorageTests: XCTestCase {

    private func makeTempDir(_ prefix: String = "fm_prod") throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testLookingAtAMemoryDoesNotCountAsUse() throws {
        let dir = try makeTempDir("fm_look")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = BrainStore(persistenceURL: dir.appendingPathComponent("brain.db"))
        let saved = try store.remember(MemoryAtom(id: "atom_look", kind: .decision, title: "Prices are whole cents", summary: "Store cents."))

        XCTAssertEqual(store.atom(id: saved.id), saved)
        XCTAssertEqual(store.atom(id: saved.id)?.recallCount, 0)
        XCTAssertNil(store.atom(id: "atom_missing"))

        XCTAssertEqual(store.getAtom(id: saved.id)?.recallCount, 1, "an agent that fetches it does count")
        XCTAssertEqual(store.atom(id: saved.id)?.recallCount, 1)
    }

    func testAPersonCanConfirmAMemoryWhoseFileChanged() throws {
        let dir = try makeTempDir("fm_confirm")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("brain.db")
        let store = BrainStore(persistenceURL: url)
        _ = try store.remember(MemoryAtom(
            id: "atom_tax", kind: .gotcha, title: "The tax table loads once", summary: "Restart after an edit.",
            validAsOfCommit: "aaa", citedPaths: ["src/tax.ferro"]
        ))
        store.applyAtomFreshness(atomId: "atom_tax", headCommit: "bbb", modifiedPaths: ["src/tax.ferro"], deletedPaths: [], isCodeowned: false)
        XCTAssertEqual(store.atom(id: "atom_tax")?.freshness, .drifted)

        let confirmed = try XCTUnwrap(store.confirmStillCorrect(id: "atom_tax", headCommit: "bbb"))
        XCTAssertEqual(confirmed.freshness, .fresh)
        XCTAssertEqual(confirmed.driftedFileCount, 0)
        XCTAssertEqual(confirmed.validAsOfCommit, "bbb", "later checks compare with the commit it was confirmed at")
        XCTAssertEqual(confirmed.recallCount, 0)
        XCTAssertEqual(BrainStore(persistenceURL: url).atom(id: "atom_tax")?.freshness, .fresh, "it is saved")

        XCTAssertNil(store.confirmStillCorrect(id: "atom_missing", headCommit: "bbb"))
        _ = try store.supersede(oldId: "atom_tax", with: MemoryAtom(kind: .gotcha, title: "The tax table reloads", summary: "No restart needed."))
        XCTAssertNil(store.confirmStillCorrect(id: "atom_tax", headCommit: "ccc"), "a replaced memory stays replaced")
    }

    // MARK: - SQLite WAL, Zero Seeded Data, Multi-Handle Concurrency & Raw Byte Secret Scan

    func testZeroSeededDataAndAllTablesRoundTrip() throws {
        let dir = try makeTempDir("fm_sqlite")
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbURL = dir.appendingPathComponent("brain.db")

        let store = try SQLiteBrainStore(databaseURL: dbURL)
        XCTAssertTrue(store.listAtoms().isEmpty)
        XCTAssertTrue(store.listEpisodes().isEmpty)
        XCTAssertTrue(store.listIngestEvents().isEmpty)
        XCTAssertTrue(store.listPeers().isEmpty)
        XCTAssertTrue(store.listGraphEdges().isEmpty)

        // Default BrainStore must have zero seeded demo atoms
        let bs = BrainStore(persistenceURL: dbURL)
        XCTAssertEqual(bs.atoms.count, 0)
        XCTAssertEqual(bs.airlockQueue.count, 0)
        XCTAssertEqual(bs.redactionsApplied, 0)

        let atom = try bs.remember(MemoryAtom(
            id: "atom_persist_1",
            kind: .fixPlaybook,
            title: "Fix SQLITE_BUSY with WAL and busy_timeout",
            summary: "Enable WAL mode and busy_timeout=5000 for multi-process safety",
            citedPaths: ["Sources/FerroMemoriesKit/SQLiteBrainStore.swift"],
            errorSig: "SQLITE_BUSY"
        ))

        // FTS5 BM25F direct match
        let ftsHits = bs.ftsSearch(query: "SQLITE_BUSY")
        XCTAssertEqual(ftsHits.first?.id, atom.id)

        // Update atom
        var edited = atom
        edited.title = "Updated SQLITE_BUSY WAL fix"
        try bs.updateAtom(edited)
        XCTAssertEqual(bs.atoms.first(where: { $0.id == atom.id })?.title, "Updated SQLITE_BUSY WAL fix")

        // Graph edge CRUD
        let edge = GraphEdge(id: "e1", fromId: atom.id, toId: "file_sqlite", relation: "cites", weight: 0.92)
        try bs.upsertGraphEdge(edge)
        XCTAssertEqual(bs.graphEdges(for: atom.id).count, 1)
        XCTAssertTrue(try bs.deleteGraphEdge(id: "e1"))
        XCTAssertEqual(bs.allGraphEdges().count, 0)

        // Atom vectors (float32 + int8)
        let fv: [Float] = [0.25, -0.5, 0.75, 1.0]
        try bs.upsertAtomVector(AtomVectorRecord.fromFloats(atomId: atom.id, embedderId: "apple-nl", vector: fv))
        let loadedVec = try XCTUnwrap(bs.atomVector(atomId: atom.id, embedderId: "apple-nl"))
        XCTAssertEqual(loadedVec.dims, 4)
        XCTAssertEqual(loadedVec.decodeFloats(), fv)

        let iv: [Int8] = [10, -20, 30, 127]
        try bs.upsertAtomVector(AtomVectorRecord.fromInt8(atomId: atom.id, embedderId: "bge-small", vector: iv, scale: 0.01))
        let loadedInt8 = try XCTUnwrap(bs.atomVector(atomId: atom.id, embedderId: "bge-small"))
        XCTAssertEqual(loadedInt8.quantization, "int8")
        XCTAssertEqual(loadedInt8.decodeInt8(), iv)

        // Peer CRUD
        let peer = StoredPeerRecord(
            id: "peer_macstudio",
            displayName: "Mac Studio",
            publicKeyHex: "abcdef0123456789",
            fingerprint: "SHA256:test",
            transport: "direct-p2p",
            endpoint: "100.64.0.2:9442",
            trustedRings: [1, 2],
            verified: true
        )
        try bs.upsertPeer(peer)
        XCTAssertEqual(bs.peers().count, 1)
        XCTAssertEqual(bs.peers().first?.displayName, "Mac Studio")
        XCTAssertTrue(try bs.removePeer(id: "peer_macstudio"))
        XCTAssertTrue(bs.peers().isEmpty)

        // Route rules CRUD + reorder
        let r1 = RouteRule(id: "r_first", gitOrg: "Acme", vaultId: "acme", ring: .ring1Personal)
        let r2 = RouteRule(id: "r_second", vaultId: "isolated-sec", ring: .ring0Subconscious, isolated: true, pathGlob: "**/*.secret")
        bs.addRouteRule(r1)
        bs.addRouteRule(r2)
        XCTAssertEqual(bs.router.userRules.first?.id, "r_second")
        XCTAssertTrue(bs.moveRouteRule(from: 0, to: 1))
        XCTAssertEqual(bs.router.userRules[0].id, "r_first")
        XCTAssertEqual(bs.router.userRules[1].id, "r_second")
        var updatedR1 = r1
        updatedR1.retentionTtlDays = 365
        XCTAssertTrue(bs.updateRouteRule(updatedR1))

        // Re-open in fresh BrainStore handle and verify durability
        let reopened = BrainStore(persistenceURL: dbURL)
        XCTAssertEqual(reopened.atoms.count, 1)
        XCTAssertEqual(reopened.atoms.first?.title, "Updated SQLITE_BUSY WAL fix")
        XCTAssertEqual(reopened.router.userRules.first(where: { $0.id == "r_first" })?.retentionTtlDays, 365)
    }

    func testMultiHandleConcurrentSQLiteWritesZeroLostWrites() throws {
        let dir = try makeTempDir("fm_concurrent")
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbURL = dir.appendingPathComponent("brain.db")

        let writerCount = 4
        let itemsPerWriter = 25
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "test.concurrent.writers", attributes: .concurrent)

        for w in 0..<writerCount {
            group.enter()
            queue.async {
                let store = BrainStore(persistenceURL: dbURL)
                for i in 0..<itemsPerWriter {
                    let atom = MemoryAtom(
                        id: "w\(w)_a\(i)",
                        kind: .decision,
                        title: "Concurrent write \(w)-\(i)",
                        summary: "Testing SQLite WAL multi-handle ACID durability",
                        validAsOfCommit: "abc1234"
                    )
                    _ = try? store.remember(atom)
                }
                group.leave()
            }
        }
        group.wait()

        let reader = BrainStore(persistenceURL: dbURL)
        XCTAssertEqual(reader.atoms.count, writerCount * itemsPerWriter)
    }

    func testLegacyJsonPersistenceMigrationToSqlite() throws {
        let dir = try makeTempDir("fm_migrate")
        defer { try? FileManager.default.removeItem(at: dir) }
        let jsonURL = dir.appendingPathComponent("brain_store.json")
        let expectedDB = dir.appendingPathComponent("brain_store.db")

        let payload: [String: Any] = [
            "atoms": [
                [
                    "id": "legacy_1",
                    "contentHash": "blake3:12345678",
                    "kind": "Gotcha",
                    "title": "Legacy migrated atom",
                    "summary": "Migrated cleanly from JSON",
                    "body": "Migrated cleanly from JSON",
                    "vaultId": "personal",
                    "ring": 1,
                    "harnessId": "claude",
                    "repoSlug": "helms-ai/test",
                    "validAsOfCommit": "1111111",
                    "citedPaths": [],
                    "errorSig": "",
                    "confidence": 0.9,
                    "synapticWeight": 0.8,
                    "recallCount": 0,
                    "pinned": false,
                    "corroborationCount": 0,
                    "trustTier": "self",
                    "freshness": "fresh",
                    "driftedFileCount": 0,
                    "createdAt": 0,
                    "lastRecalledAt": 0,
                ]
            ],
            "episodes": [],
            "deadLetters": [],
            "airlock": [],
            "redactionsApplied": 2,
            "jsonlCursors": [:],
            "router": ["repoPolicies": [], "userRules": []],
            "activeLens": "auto",
            "activeEmbedderId": "tier0-bm25-ngram",
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        try data.write(to: jsonURL)

        let store = BrainStore(persistenceURL: jsonURL)
        XCTAssertEqual(store.databaseURL?.path, expectedDB.path)
        XCTAssertEqual(store.atoms.count, 1)
        XCTAssertEqual(store.atoms.first?.id, "legacy_1")
        XCTAssertEqual(store.redactionsApplied, 2)
    }

    func testExpandedRedactorAndRawDbByteScanZeroSecrets() throws {
        let dir = try makeTempDir("fm_redteam")
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbURL = dir.appendingPathComponent("brain.db")
        let store = BrainStore(persistenceURL: dbURL)

        let secrets: [String] = [
            "AKIAIOSFODNN7EXAMPLE",
            "ghp_RedTeamSyntheticToken1234567890",
            "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJ0ZXN0In0.RedTeamSig999",
            "MIIEvQIBADANBgkqhkiG9w0BAQEFAASCBKcw",
            ["sk", "live", "51RedTeamStripeKey9876543210"].joined(separator: "_"),
            ["rk", "live", "51RedTeamRestricted12345678"].joined(separator: "_"),
            "whsec_RedTeamWebhookSecret123456789",
            ["xoxb", "1234567890", "RedTeamSlackToken"].joined(separator: "-"),
            "GcpPrivateKeyBody9876543210ABCDEFGH",
            "SuperSecretDbPass9876",
            "NetrcMegaSecretToken88",
            "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY",
            "Xk9!mQ2pL7vR4zN8wB5cF1hJ6yT3",
        ]

        let dirtyText = """
        aws_key=AKIAIOSFODNN7EXAMPLE
        aws_secret_access_key=wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY
        gh=ghp_RedTeamSyntheticToken1234567890
        jwt=eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJ0ZXN0In0.RedTeamSig999
        -----BEGIN OPENSSH PRIVATE KEY-----MIIEvQIBADANBgkqhkiG9w0BAQEFAASCBKcw-----END OPENSSH PRIVATE KEY-----
        stripe1=\(["sk", "live", "51RedTeamStripeKey9876543210"].joined(separator: "_")) stripe2=\(["rk", "live", "51RedTeamRestricted12345678"].joined(separator: "_")) wh=whsec_RedTeamWebhookSecret123456789
        slack=\(["xoxb", "1234567890", "RedTeamSlackToken"].joined(separator: "-"))
        {"type": "service_account", "private_key": "GcpPrivateKeyBody9876543210ABCDEFGH"}
        db=postgres://admin:SuperSecretDbPass9876@prod.db.internal:5432/app
        machine example.com login bot password NetrcMegaSecretToken88
        api_key="Xk9!mQ2pL7vR4zN8wB5cF1hJ6yT3"
        """

        _ = try store.remember(MemoryAtom(
            id: "dirty_all",
            kind: .gotcha,
            title: "All secret vectors",
            summary: dirtyText,
            body: dirtyText,
            validAsOfCommit: "deadbeef"
        ))
        _ = store.ingestSession([
            EpisodicTurn(id: "ep_dirty", harnessId: "claude", repoSlug: "helms-ai/test", title: "raw", rawOutput: dirtyText, verifiedFix: false)
        ], headCommit: "deadbeef")

        XCTAssertGreaterThanOrEqual(store.redactionsApplied, 10)

        // Scan raw SQLite DB file + WAL bytes for any leaked secret bytes
        let candidates = [dbURL, URL(fileURLWithPath: dbURL.path + "-wal")]
        for fileURL in candidates where FileManager.default.fileExists(atPath: fileURL.path) {
            let rawData = try Data(contentsOf: fileURL)
            for secret in secrets {
                XCTAssertNil(rawData.range(of: Data(secret.utf8)), "Secret leaked in \(fileURL.lastPathComponent): \(secret)")
            }
        }

        // Hard-excluded secret paths
        for blockedPath in [
            "/Users/dev/.netrc",
            "/Users/dev/.aws/credentials",
            "/tmp/service-account-prod.json",
            "/Users/dev/.kube/config",
        ] {
            XCTAssertTrue(MemoryRouter.isHardExcludedPath(blockedPath), "Expected blocked path: \(blockedPath)")
            let trace = store.router.routeExplain(path: blockedPath)
            XCTAssertTrue(trace.blocked)
            XCTAssertEqual(trace.blockedReason, "E_SECRET_PATH_EXCLUDED")
        }
    }

    // MARK: - Live Git Freshness Engine & CODEOWNERS

    func testRealGitFreshnessEngineHeadModifyDeleteAndCodeowners() throws {
        let repo = try makeTempDir("fm_gitrepo")
        defer { try? FileManager.default.removeItem(at: repo) }

        func git(_ args: String...) throws {
            let res = try XCTUnwrap(GitFreshnessEngine.runGit(args, in: repo))
            XCTAssertEqual(res.status, 0, "git \(args.joined(separator: " ")) failed: \(res.stdout)")
        }

        try git("init", "-b", "develop")
        try git("config", "user.name", "Test Bot")
        try git("config", "user.email", "test@helms.ai")
        try git("remote", "add", "origin", "git@github.com:Helms-AI/sample-repo.git")

        try FileManager.default.createDirectory(at: repo.appendingPathComponent("src"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: repo.appendingPathComponent(".github"), withIntermediateDirectories: true)
        try "let a = 1\n".write(to: repo.appendingPathComponent("src/keep.swift"), atomically: true, encoding: .utf8)
        try "let b = 2\n".write(to: repo.appendingPathComponent("src/old.swift"), atomically: true, encoding: .utf8)
        try "src/*.swift @helms-ai/core\n".write(to: repo.appendingPathComponent(".github/CODEOWNERS"), atomically: true, encoding: .utf8)
        try git("add", ".")
        try git("commit", "-m", "initial")

        let initialHead = try XCTUnwrap(GitFreshnessEngine.currentHeadCommit(repoRoot: repo))
        let ctx = GitFreshnessEngine.detectLiveWorkingContext(repoRoot: repo)
        XCTAssertEqual(ctx.repoSlug, "Helms-AI/sample-repo")
        XCTAssertEqual(ctx.branch, "develop")

        let dbURL = repo.appendingPathComponent("brain.db")
        let store = BrainStore(persistenceURL: dbURL)
        // remember() with empty validAsOfCommit resolves live Git HEAD
        let autoAtom = try store.remember(MemoryAtom(
            id: "a_mod",
            kind: .fixPlaybook,
            title: "Modify test",
            summary: "Anchored at initial HEAD",
            repoSlug: "Helms-AI/sample-repo",
            citedPaths: ["src/keep.swift"],
            trustTier: .singlePeer
        ), repoRoot: repo)
        XCTAssertEqual(autoAtom.validAsOfCommit, initialHead)

        try store.remember(MemoryAtom(
            id: "a_del",
            kind: .decision,
            title: "Deleted file atom",
            summary: "Points at old.swift",
            repoSlug: "Helms-AI/sample-repo",
            validAsOfCommit: initialHead,
            citedPaths: ["src/old.swift"]
        ), repoRoot: repo)

        // Modify keep.swift and delete old.swift, then commit
        try "let a = 999\n".write(to: repo.appendingPathComponent("src/keep.swift"), atomically: true, encoding: .utf8)
        try FileManager.default.removeItem(at: repo.appendingPathComponent("src/old.swift"))
        try git("add", "-A")
        try git("commit", "-m", "refactor")

        let info = try XCTUnwrap(GitFreshnessEngine.refreshGitFreshness(store: store, repoRoot: repo))
        XCTAssertNotEqual(info.headCommit, initialHead)
        XCTAssertEqual(info.gitOrg, "Helms-AI")

        let modAtom = try XCTUnwrap(store.atoms.first(where: { $0.id == "a_mod" }))
        let delAtom = try XCTUnwrap(store.atoms.first(where: { $0.id == "a_del" }))
        XCTAssertEqual(modAtom.freshness, .drifted)
        XCTAssertEqual(modAtom.driftedFileCount, 1)
        XCTAssertEqual(modAtom.trustTier, .codeowners) // elevated via CODEOWNERS
        XCTAssertEqual(delAtom.freshness, .orphaned)
    }

    // MARK: - Multi-Harness JSONL Discovery, Structured Parsers & Watchers

    func testRealClaudeCodexAntigravityJsonlFixturesAndCursorLatency() throws {
        let root = try makeTempDir("fm_watch")
        defer { try? FileManager.default.removeItem(at: root) }

        let claudeDir = root.appendingPathComponent("claude/projects/-Users-dev-helms-ai-ferro", isDirectory: true)
        let codexDir = root.appendingPathComponent("codex/sessions/2026", isDirectory: true)
        let agyDir = root.appendingPathComponent("agy/brain/conv1/.system_generated/logs", isDirectory: true)
        try FileManager.default.createDirectory(at: claudeDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: codexDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: agyDir, withIntermediateDirectories: true)

        let claudeFile = claudeDir.appendingPathComponent("session.jsonl")
        let codexFile = codexDir.appendingPathComponent("rollout.jsonl")
        let agyFile = agyDir.appendingPathComponent("transcript.jsonl")

        let bigNoise = String(repeating: "compile_log_line ", count: 60)
        let claudeLines = [
            #"{"type":"tool_result","command":"ferro check .","exit_code":1,"content":"G004 digest mismatch in plugger.lock \#(bigNoise)"}"#,
            #"{"type":"tool_result","command":"ferro check .","exit_code":1,"content":"G004 still failing in plugger.lock"}"#,
            #"{"type":"tool_result","command":"ferro-architect lock && ferro check .","exit_code":0,"content":"G004 resolved; plugger.lock valid"}"#,
        ].joined(separator: "\n") + "\n"
        try claudeLines.write(to: claudeFile, atomically: true, encoding: .utf8)

        let codexLines = [
            #"{"type":"function_call_output","command":"swift test","exit_code":1,"output":"ERR_TIMEOUT in Sources/Net.swift"}"#,
            #"{"type":"function_call_output","command":"swift test","exit_code":0,"output":"All tests passed in Sources/Net.swift"}"#,
        ].joined(separator: "\n") + "\n"
        try codexLines.write(to: codexFile, atomically: true, encoding: .utf8)

        let agyLines = [
            #"{"role":"assistant","command":"make build","exit_code":2,"content":"E_LINK_FAIL in Package.swift"}"#,
            #"{"role":"assistant","command":"make build","exit_code":0,"content":"Build succeeded for Package.swift"}"#,
        ].joined(separator: "\n") + "\n"
        try agyLines.write(to: agyFile, atomically: true, encoding: .utf8)

        let watchRoots = [
            HarnessWatchRoot(harnessId: "claude", rootURL: root.appendingPathComponent("claude/projects")),
            HarnessWatchRoot(harnessId: "codex", rootURL: root.appendingPathComponent("codex/sessions")),
            HarnessWatchRoot(harnessId: "antigravity", rootURL: root.appendingPathComponent("agy/brain"), filenameFilter: "transcript.jsonl"),
        ]

        let discovered = HarnessWatcherService.discoverSessions(roots: watchRoots)
        XCTAssertEqual(discovered.count, 3)

        let dbURL = root.appendingPathComponent("brain.db")
        let store = BrainStore(persistenceURL: dbURL)
        let watcher = HarnessDirectoryWatcher(store: store, roots: watchRoots)

        let count1 = watcher.syncNow()
        XCTAssertEqual(count1, 7)

        XCTAssertEqual(store.episodes.count, 7)
        XCTAssertTrue(store.atoms.allSatisfy { $0.trustTier == .observed })
        XCTAssertFalse(store.episodes.contains(where: \.verifiedFix))
        // The check adapter supplies independent receipts. The transcript alone never certifies success.
        let checks = [("G004", "plugger.lock"), ("ERR_TIMEOUT", "Sources/Net.swift"), ("E_LINK_FAIL", "Package.swift")]
        for (signature, path) in checks {
            let episode = try XCTUnwrap(store.episodes.first { $0.errorSig == signature })
            let evidence = FixEvidence(
                failure: .init(check: signature, revision: "r1", passed: false, reference: "fail/" + signature),
                success: .init(check: signature, revision: "r1", passed: true, reference: "pass/" + signature)
            )
            let checked = EpisodicTurn(id: "verified_" + episode.id, harnessId: episode.harnessId, repoSlug: episode.repoSlug,
                                       title: "Resolved " + signature, rawOutput: "Check passed", verifiedFix: true,
                                       errorSig: episode.errorSig, citedPath: path, evidence: evidence)
            XCTAssertEqual(store.ingestSession([checked], headCommit: "r1").atomsPromoted, 1)
        }
        let fixes = store.atoms.filter { $0.kind == .fixPlaybook && $0.trustTier == .selfAuthored }
        XCTAssertEqual(fixes.count, 3)
        XCTAssertTrue(fixes.contains(where: { $0.errorSig == "G004" && $0.citedPaths.contains("plugger.lock") }))
        XCTAssertTrue(fixes.contains(where: { $0.errorSig == "ERR_TIMEOUT" && $0.citedPaths.contains("Sources/Net.swift") }))
        XCTAssertTrue(fixes.contains(where: { $0.errorSig == "E_LINK_FAIL" && $0.citedPaths.contains("Package.swift") }))

        // Incremental cursor ingest latency < 50 ms
        let appendLine = #"{"role":"user","content":"Always run swift test before committing."}"# + "\n"
        let handle = try FileHandle(forWritingTo: agyFile)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(appendLine.utf8))
        try handle.close()

        let t0 = DispatchTime.now().uptimeNanoseconds
        let count2 = store.syncJsonlFile(at: agyFile, harnessId: "antigravity", repoSlug: "helms-ai/ferro")
        let dtMs = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
        XCTAssertEqual(count2, 1)
        XCTAssertLessThan(dtMs, 50.0)

        let events = store.ingestEvents()
        XCTAssertGreaterThanOrEqual(events.count, 4)

        // LaunchAgent plist generation & install/uninstall in temp path
        let plistURL = root.appendingPathComponent("LaunchAgents/ai.helms.ferromemories.watch.plist")
        try LaunchAgentHelper.install(binaryPath: "/usr/local/bin/ferro-memories", plistURL: plistURL)
        let plistXML = try String(contentsOf: plistURL, encoding: .utf8)
        XCTAssertTrue(plistXML.contains("ai.helms.ferromemories.watch"))
        XCTAssertTrue(plistXML.contains("/usr/local/bin/ferro-memories"))
        try LaunchAgentHelper.uninstall(plistURL: plistURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: plistURL.path))
    }

    // MARK: - TOML Policy & .memoriesignore Parser + Glob Router

    func testTomlPolicyAndMemoriesIgnoreGlobRouting() throws {
        let repo = try makeTempDir("fm_toml")
        defer { try? FileManager.default.removeItem(at: repo) }

        let toml = """
        default_vault = "helms-team"
        max_ring = 2
        synapse_channel = "helms-ai/widget"
        ignore_globs = ["**/generated/**", "*.snap"]

        [[rules]]
        id = "rule_docs_ring1"
        path_glob = "docs/**/*.md"
        atom_kind = "Decision"
        tag = "rfc"
        vault_id = "helms-docs"
        ring = 1
        airlock_mode = "DailyReview"

        [[rules]]
        id = "rule_secret_remote"
        remote_url = "github.com/secret-org"
        vault_id = "isolated-secret"
        ring = 0
        isolated = true
        """
        let ignore = """
        # Ignore build artifacts
        build/
        **/*.tmp
        !build/keep.md
        """
        try toml.write(to: repo.appendingPathComponent(".ferro-memories.toml"), atomically: true, encoding: .utf8)
        try ignore.write(to: repo.appendingPathComponent(".memoriesignore"), atomically: true, encoding: .utf8)

        let router = MemoryRouter.loadWithRepoPolicy(repoRoot: repo)
        let repoName = repo.lastPathComponent

        // Ignored by .memoriesignore / ignore_globs
        let ignored1 = router.routeExplain(path: "\(repoName)/src/generated/foo.swift")
        XCTAssertTrue(ignored1.blocked)
        XCTAssertEqual(ignored1.blockedReason, "E_PATH_IGNORED")

        let ignored2 = router.routeExplain(path: "\(repoName)/nested/cache/foo.tmp")
        XCTAssertTrue(ignored2.blocked)

        // Negated pattern passes
        let kept = router.routeExplain(path: "\(repoName)/build/keep.md")
        XCTAssertFalse(kept.blocked)

        // Matching [[rules]] with path_glob + atom_kind + tag
        let docsTrace = router.routeExplain(
            path: "\(repoName)/docs/arch/001.md",
            kind: .decision,
            tags: ["rfc"]
        )
        XCTAssertFalse(docsTrace.blocked)
        XCTAssertEqual(docsTrace.matchedRuleId, "rule_docs_ring1")
        XCTAssertEqual(docsTrace.vaultId, "helms-docs")
        XCTAssertEqual(docsTrace.ring, 1)

        // Matching remote_url rule
        let remoteTrace = router.routeExplain(
            path: "\(repoName)/src/main.swift",
            remoteUrl: "https://github.com/secret-org/vault-app.git"
        )
        XCTAssertEqual(remoteTrace.matchedRuleId, "rule_secret_remote")
        XCTAssertEqual(remoteTrace.ring, 0)
    }

    // MARK: - PreferencesStore & AuditLogStore Roundtrips

    func testPreferencesStoreAndAuditLogStoreRoundTrips() throws {
        let dir = try makeTempDir("fm_prefs")
        defer { try? FileManager.default.removeItem(at: dir) }

        let prefsURL = dir.appendingPathComponent("preferences.json")
        let pStore = PreferencesStore(fileURL: prefsURL, postsNotifications: false)
        pStore.update { p in
            p.themeId = "solarized"
            p.defaultLanding = "search"
            p.pinnedPillars = ["overview", "graph"]
            p.trayOnlyMode = true
            p.sleepSchedule = "Nightly 02:00"
            p.selectedSleepLlmId = "local-ollama-magnitude"
            p.autoPruneEnabled = false
            p.stageAirlockEnabled = false
            p.enabledTransports = ["git-ref", "direct-p2p"]
            p.selectedCoreMlModel = "nomic-embed-text-v1.5"
            p.activeLens = .repoOnly
            p.activeEmbedderId = "tier1a-coreml-mlx"
        }

        let reloaded = PreferencesStore(fileURL: prefsURL, postsNotifications: false).current
        XCTAssertEqual(reloaded.themeId, "solarized")
        XCTAssertEqual(reloaded.defaultLanding, "search")
        XCTAssertEqual(reloaded.pinnedPillars, ["overview", "graph"])
        XCTAssertTrue(reloaded.trayOnlyMode)
        XCTAssertEqual(reloaded.sleepSchedule, "Nightly 02:00")
        XCTAssertEqual(reloaded.selectedSleepLlmId, "local-ollama-magnitude")
        XCTAssertFalse(reloaded.autoPruneEnabled)
        XCTAssertFalse(reloaded.stageAirlockEnabled)
        XCTAssertEqual(reloaded.enabledTransports, ["git-ref", "direct-p2p"])
        XCTAssertEqual(reloaded.selectedCoreMlModel, "nomic-embed-text-v1.5")
        XCTAssertEqual(reloaded.activeLens, .repoOnly)
        XCTAssertEqual(reloaded.activeEmbedderId, "tier1a-coreml-mlx")

        let auditURL = dir.appendingPathComponent("audit.jsonl")
        let audit = AuditLogStore(fileURL: auditURL)
        XCTAssertTrue(audit.allEvents().isEmpty) // zero fake rows

        audit.append(AuditEvent(command: "remember", harness: "claude", atomId: "a1", detail: "token ghp_RedTeamSyntheticToken1234567890", ok: true, latencyMs: 1.4))
        audit.append(AuditEvent(command: "search", harness: "mcp", detail: "query=G004", ok: true, latencyMs: 0.8))

        let tail = audit.tail(limit: 1)
        XCTAssertEqual(tail.count, 1)
        XCTAssertEqual(tail.first?.command, "search")

        let all = audit.allEvents()
        XCTAssertEqual(all.count, 2)
        XCTAssertFalse(all[0].detail.contains("ghp_RedTeamSyntheticToken1234567890"))
        XCTAssertTrue(all[0].detail.contains("[REDACTED:GH_TOKEN]"))
    }

    // MARK: - P0 Regression: Non-Blocking Watcher, Bounded Chunks & Self-Notify Suppression

    func testWatcherStartIsNonBlockingBoundedAndChunkAligned() throws {
        let root = try makeTempDir("fm_watch_bounded")
        defer { try? FileManager.default.removeItem(at: root) }

        let projDir = root.appendingPathComponent("claude/projects/demo", isDirectory: true)
        try FileManager.default.createDirectory(at: projDir, withIntermediateDirectories: true)

        // Create 40 session files (watcher default cap is 25, test cap is 5)
        for i in 0..<40 {
            let f = projDir.appendingPathComponent("s_\(i).jsonl")
            let content = (0..<20).map { j in
                #"{"role":"assistant","content":"note \#(i)-\#(j) padding_padding_padding_padding_padding"}"#
            }.joined(separator: "\n") + "\n"
            try content.write(to: f, atomically: true, encoding: .utf8)
        }

        // Write a >10 KB file to test newline-aligned bounded chunk reading
        let bigFile = projDir.appendingPathComponent("big.jsonl")
        let bigLineCount = 80
        let bigContent = (0..<bigLineCount).map { i in
            #"{"role":"assistant","content":"chunk_line_\#(i) \#(String(repeating: "x", count: 140))"}"#
        }.joined(separator: "\n") + "\n"
        try bigContent.write(to: bigFile, atomically: true, encoding: .utf8)

        let dbURL = root.appendingPathComponent("brain.db")
        let store = BrainStore(persistenceURL: dbURL)

        // Bounded chunk read on bigFile advances cleanly without splitting lines
        let chunk1 = store.syncJsonlFile(at: bigFile, harnessId: "claude", repoSlug: "demo/app", maxBytes: 4096)
        XCTAssertGreaterThan(chunk1, 0)
        XCTAssertLessThan(chunk1, bigLineCount)
        var totalLines = chunk1
        for _ in 0..<10 {
            let n = store.syncJsonlFile(at: bigFile, harnessId: "claude", repoSlug: "demo/app", maxBytes: 4096)
            if n == 0 { break }
            totalLines += n
        }
        XCTAssertEqual(totalLines, bigLineCount)

        // discoverSessions respects maxResults cap
        let watchRoot = HarnessWatchRoot(harnessId: "claude", rootURL: projDir)
        let capped = HarnessWatcherService.discoverSessions(roots: [watchRoot], maxResults: 5)
        XCTAssertEqual(capped.count, 5)

        // startWatching() must return immediately (< 50 ms) without blocking caller
        let syncDone = expectation(description: "background watcher sync completes")
        syncDone.assertForOverFulfill = false
        let watcher = HarnessDirectoryWatcher(
            store: store,
            roots: [watchRoot],
            maxFilesPerPass: 5,
            maxBytesPerFile: 4096,
            onSyncComplete: { _ in syncDone.fulfill() }
        )
        let t0 = DispatchTime.now().uptimeNanoseconds
        watcher.startWatching()
        let startMs = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
        XCTAssertLessThan(startMs, 50.0)
        XCTAssertTrue(watcher.isWatching)

        wait(for: [syncDone], timeout: 5.0)
        watcher.stopWatching()
        XCTAssertFalse(watcher.isWatching)
    }

    func testObserveDatabaseChangesSuppressesSelfWritesAndSeesExternalWrites() throws {
        let dir = try makeTempDir("fm_dataver")
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbURL = dir.appendingPathComponent("brain.db")

        let appStore = BrainStore(persistenceURL: dbURL)
        let cliStore = BrainStore(persistenceURL: dbURL)

        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            private var value = 0
            func inc() { lock.lock(); value += 1; lock.unlock() }
            func get() -> Int { lock.lock(); defer { lock.unlock() }; return value }
        }
        let counter = Counter()
        let extExp = expectation(description: "external write observed")
        extExp.assertForOverFulfill = false

        let token = appStore.observeDatabaseChanges {
            counter.inc()
            extExp.fulfill()
        }
        defer { token.cancel() }

        // Self-write on appStore must NOT increment PRAGMA data_version or trigger reload storm
        _ = try appStore.remember(MemoryAtom(id: "self_1", kind: .decision, title: "Self write", summary: "Internal", validAsOfCommit: "abc1234"))
        _ = try appStore.remember(MemoryAtom(id: "self_2", kind: .decision, title: "Self write 2", summary: "Internal", validAsOfCommit: "abc1234"))
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        XCTAssertEqual(counter.get(), 0)

        // External write via separate handle MUST trigger observer and reload atom
        _ = try cliStore.remember(MemoryAtom(id: "ext_1", kind: .gotcha, title: "External CLI write", summary: "Cross-handle", validAsOfCommit: "abc1234"))
        wait(for: [extExp], timeout: 3.0)
        XCTAssertTrue(appStore.atoms.contains(where: { $0.id == "ext_1" }))
    }

    func testDefaultPinnedPillarsAndSystemMessageSoupRejected() {
        let prefs = AppPreferences()
        XCTAssertEqual(prefs.defaultLanding, "brain_overview")
        XCTAssertEqual(Set(prefs.pinnedPillars), Set([
            "brain_overview",
            "knowledge_graph",
            "search_debugger",
            "brain_activity_sleep",
            "synapse_mesh",
            "vaults_routing",
            "harness_embedder",
            "settings_cli_mcp",
        ]))

        // Antigravity SYSTEM_MESSAGE / timestamp wrapper lines must NEVER promote FixPlaybooks
        let soupLines = [
            #"{"role":"user","content":"The following is a <SYSTEM_MESSAGE> not actually sent by the user. It is provided by the system as important information to pay attention to.\n<SYSTEM_MESSAGE>\nCommand exited with code 1\nCreated At: 2026-12-30T15:00:00Z\nCompleted At: 2026-12-30T15:00:01Z\n</SYSTEM_MESSAGE>"}"#,
            #"{"role":"user","content":"<SYSTEM_MESSAGE>\nCommand exited with code 0\n</SYSTEM_MESSAGE>"}"#,
            #"{"role":"assistant","exit_code":1,"content":"Created At: 2026-12-30T15:00:02Z"}"#,
            #"{"role":"assistant","exit_code":0,"content":"Completed At: 2026-12-30T15:00:03Z"}"#,
        ]
        let turns = HarnessWatcherService.extractTurns(fromLines: soupLines, harnessId: "antigravity", repoSlug: "")
        XCTAssertEqual(turns.filter(\.verifiedFix).count, 0)

        let agyURL = URL(fileURLWithPath: "/Users/dev/.gemini/antigravity/brain/b7a8b366-1b1a-485d-aea0-66dbdcaa62e5/.system_generated/logs/transcript.jsonl")
        XCTAssertEqual(HarnessWatcherService.inferRepoSlug(from: agyURL, harnessId: "antigravity"), "")

        let codexUUID = URL(fileURLWithPath: "/Users/dev/.codex/sessions/2026/b7a8b366-1b1a-485d-aea0-66dbdcaa62e5/rollout.jsonl")
        XCTAssertEqual(HarnessWatcherService.inferRepoSlug(from: codexUUID, harnessId: "codex"), "")
    }

    func testKeychainSecretStoreHasSecretAndInMemoryGuardUnderXCTest() throws {
        let store = KeychainSecretStore(service: "ai.helms.ferromemories.unittest")
        let acct = "probe.api.key"
        XCTAssertFalse(store.hasSecret(account: acct))
        try store.setSecret("synthetic_test_val_1234", account: acct)
        XCTAssertTrue(store.hasSecret(account: acct))
        XCTAssertEqual(store.getSecret(account: acct), "synthetic_test_val_1234")
        store.deleteSecret(account: acct)
        XCTAssertFalse(store.hasSecret(account: acct))
    }

    func testCodexV180PayloadUnwrappingAndRepoSlugExtraction() {
        let lines = [
            #"{"type":"session_meta","payload":{"cwd":"/Users/dev/GitHub/Helms-AI/ferro-memories","git":{"repository_url":"https://github.com/Helms-AI/ferro-memories.git","branch":"develop"}}}"#,
            #"{"type":"response_item","payload":{"type":"message","role":"developer","content":[{"type":"input_text","text":"System instruction developer noise"}]}}"#,
            #"{"type":"response_item","payload":{"type":"reasoning","summary":[{"text":"internal thought"}]}}"#,
            #"{"type":"response_item","payload":{"type":"function_call","name":"exec_command","arguments":"{\"command\":\"swift test --package-path hosts/macos-swiftui\"}"}}"#,
            #"{"type":"response_item","payload":{"type":"function_call_output","output":[{"type":"input_text","text":"Process exited with code 1\nerror: G004 digest mismatch in plugger.lock"}]}}"#,
            #"{"type":"response_item","payload":{"type":"function_call_output","output":[{"type":"input_text","text":"Process exited with code 0\nExecuted 34 tests, with 0 failures"}]}}"#,
        ]
        let turns = HarnessWatcherService.extractTurns(fromLines: lines, harnessId: "codex", repoSlug: "")
        let fixes = turns.filter(\.teaches)
        XCTAssertFalse(turns.contains(where: \.verifiedFix))
        XCTAssertEqual(fixes.count, 1)
        XCTAssertEqual(fixes[0].repoSlug, "Helms-AI/ferro-memories")
        XCTAssertEqual(fixes[0].errorSig, "G004")
        XCTAssertEqual(fixes[0].citedPath, "plugger.lock")
        XCTAssertFalse(turns.contains(where: { $0.rawOutput.contains("System instruction developer noise") }))
        XCTAssertFalse(turns.contains(where: { $0.rawOutput.contains("internal thought") }))

        // Codex exec_command boilerplate must be stripped from promoted FixPlaybooks
        let noisyCodex = [
            #"{"type":"session_meta","payload":{"cwd":"/Users/dev/GitHub/Helms-AI/workshop"}}"#,
            #"{"type":"response_item","payload":{"type":"function_call_output","output":[{"type":"input_text","text":"Script completed Wall time 5.1 seconds Output: {\"chunk_id\":\"aa05\",\"output\":\"Process exited with code 1\nFAIL internal/mcp/resources.go\"}"}]}}"#,
            #"{"type":"response_item","payload":{"type":"function_call_output","output":[{"type":"input_text","text":"Script completed Wall time 1.2 seconds Output: Warning: truncated output (original token count: 826) Total output lines: 87\nPASS internal/mcp/resources.go"}]}}"#,
        ]
        let cleanTurns = HarnessWatcherService.extractTurns(fromLines: noisyCodex, harnessId: "codex", repoSlug: "")
        let cleanFixes = cleanTurns.filter(\.teaches)
        XCTAssertEqual(cleanFixes.count, 1)
        XCTAssertFalse(cleanFixes[0].title.contains("Script completed"))
        XCTAssertFalse(cleanFixes[0].title.contains("chunk_id"))
        XCTAssertTrue(cleanFixes[0].title.contains("internal/mcp/resources.go"))
    }

    func testClaudeSettingsHookAndOpenCodeServersV2InstallUninstall() throws {
        let tmpHome = try makeTempDir("fm_harness_hooks")
        defer { try? FileManager.default.removeItem(at: tmpHome) }

        // Pre-seed Claude settings.json with an existing SessionStart hook
        let claudeDir = tmpHome.appendingPathComponent(".claude")
        try FileManager.default.createDirectory(at: claudeDir, withIntermediateDirectories: true)
        let settingsURL = claudeDir.appendingPathComponent("settings.json")
        let initialSettings = #"{"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"echo existing-hook"}]}]}}"#
        try Data(initialSettings.utf8).write(to: settingsURL)

        let opts = HarnessInstallOptions(
            includeMcp: true,
            includeSkill: true,
            includePrimingHook: true,
            serverCommand: "/Users/test/.local/bin/ferro-memories",
            homeDirectory: tmpHome
        )
        _ = try HarnessInstaller.install(harnessId: "claude", options: opts)
        _ = try HarnessInstaller.install(harnessId: "claude", options: opts) // idempotent

        let settingsAfter = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: settingsURL)) as? [String: Any])
        let hooks = try XCTUnwrap(settingsAfter["hooks"] as? [String: Any])
        let sessionStart = try XCTUnwrap(hooks["SessionStart"] as? [[String: Any]])
        XCTAssertEqual(sessionStart.count, 2) // existing + ferro-memories (not duplicated!)

        // Uninstall removes ferro-memories hook while preserving existing hook
        _ = try HarnessInstaller.uninstall(harnessId: "claude", homeDirectory: tmpHome)
        let settingsUninstalled = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: settingsURL)) as? [String: Any])
        let sessionAfterUninstall = try XCTUnwrap((settingsUninstalled["hooks"] as? [String: Any])?["SessionStart"] as? [[String: Any]])
        XCTAssertEqual(sessionAfterUninstall.count, 1)

        // OpenCode v2.2.5 writes under mcp.servers.<name>
        _ = try HarnessInstaller.install(harnessId: "opencode", options: opts)
        XCTAssertTrue(HarnessInstaller.isInstalled(harnessId: "opencode", homeDirectory: tmpHome))
        let ocURL = tmpHome.appendingPathComponent(".config/opencode/opencode.json")
        let ocObj = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: ocURL)) as? [String: Any])
        let ocMcp = try XCTUnwrap(ocObj["mcp"] as? [String: Any])
        let ocServers = try XCTUnwrap(ocMcp["servers"] as? [String: Any])
        XCTAssertNotNil(ocServers["ferro-memories"])
        _ = try HarnessInstaller.uninstall(harnessId: "opencode", homeDirectory: tmpHome)
        XCTAssertFalse(HarnessInstaller.isInstalled(harnessId: "opencode", homeDirectory: tmpHome))
    }

    // MARK: - Real-Time UI Update Gaps (FSEvents + Post-Init Watcher + Audit Notifications + REM Sleep Callback)

    func testFSEventsWatcherDetectsNewlyCreatedNestedSubdirectoryAndFiresOnSyncComplete() throws {
        let dir = try makeTempDir("fm_fsevents_nested")
        defer { try? FileManager.default.removeItem(at: dir) }

        let watchRoot = dir.appendingPathComponent("codex/sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: watchRoot, withIntermediateDirectories: true)

        let dbURL = dir.appendingPathComponent("brain.db")
        let store = BrainStore(persistenceURL: dbURL)

        let watcher = HarnessDirectoryWatcher(
            store: store,
            roots: [HarnessWatchRoot(harnessId: "codex", rootURL: watchRoot)],
            maxFilesPerPass: 25,
            maxBytesPerFile: 256 * 1024
        )

        final class SyncState: @unchecked Sendable {
            private let lock = NSLock()
            var totalLines = 0
            var calls = 0
            var firstExp: XCTestExpectation?
            var secondExp: XCTestExpectation?
            func record(_ count: Int) {
                lock.lock()
                defer { lock.unlock() }
                totalLines += count
                calls += 1
                if calls == 1 {
                    firstExp?.fulfill()
                    firstExp = nil
                } else if calls >= 2 {
                    secondExp?.fulfill()
                    secondExp = nil
                }
            }
        }
        let state = SyncState()
        let firstExp = expectation(description: "first FSEvents sync completes")
        let secondExp = expectation(description: "incremental append FSEvents sync completes")
        state.firstExp = firstExp
        state.secondExp = secondExp

        watcher.setOnSyncComplete { count in
            state.record(count)
        }

        let t0 = DispatchTime.now().uptimeNanoseconds
        watcher.startWatching()
        let startMs = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
        XCTAssertLessThan(startMs, 50.0)
        XCTAssertTrue(watcher.isWatching)

        // Create a brand-new nested directory AFTER watching has started.
        let nestedDir = watchRoot.appendingPathComponent("2026/12/31/nested-repo", isDirectory: true)
        try FileManager.default.createDirectory(at: nestedDir, withIntermediateDirectories: true)

        let transcript = nestedDir.appendingPathComponent("rollout.jsonl")
        let initialLines = [
            #"{"type":"session_meta","payload":{"cwd":"/Users/dev/GitHub/Helms-AI/ferro-memories"}}"#,
            #"{"type":"response_item","payload":{"type":"function_call","name":"exec_command","arguments":"{\"command\":\"ferro test .\"}"}}"#,
            #"{"type":"response_item","payload":{"type":"function_call_output","output":[{"type":"input_text","text":"Process exited with code 1\nerror: G004 digest mismatch in plugger.lock"}]}}"#,
            #"{"type":"response_item","payload":{"type":"function_call_output","output":[{"type":"input_text","text":"Process exited with code 0\nVERIFIED FIX plugger.lock"}]}}"#,
        ].joined(separator: "\n") + "\n"
        try initialLines.write(to: transcript, atomically: true, encoding: .utf8)

        wait(for: [firstExp], timeout: 5.0)
        XCTAssertGreaterThan(state.totalLines, 0)
        XCTAssertTrue(store.atoms.contains(where: { $0.kind == .fixPlaybook && $0.errorSig == "G004" }))
        XCTAssertFalse(store.ingestEvents().isEmpty)

        // Append one more JSONL line and verify live incremental detection.
        let appendLine = #"{"type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Follow-up verified note after patch"}]}}"# + "\n"
        let handle = try FileHandle(forWritingTo: transcript)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(appendLine.utf8))
        try handle.close()

        wait(for: [secondExp], timeout: 5.0)
        XCTAssertGreaterThanOrEqual(state.calls, 2)

        watcher.stopWatching()
        XCTAssertFalse(watcher.isWatching)
    }

    func testAuditLogStorePostsAndObservesCrossProcessNotification() throws {
        let dir = try makeTempDir("fm_audit_notify")
        defer { try? FileManager.default.removeItem(at: dir) }

        let auditURL = dir.appendingPathComponent("audit.jsonl")
        let reader = AuditLogStore(fileURL: auditURL, postsNotifications: true)
        let writer = AuditLogStore(fileURL: auditURL, postsNotifications: true)
        let silentWriter = AuditLogStore(fileURL: auditURL, postsNotifications: false)

        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            private var value = 0
            func inc() { lock.lock(); value += 1; lock.unlock() }
            func get() -> Int { lock.lock(); defer { lock.unlock() }; return value }
        }
        let counter = Counter()
        let notifyExp = expectation(description: "audit notification delivered")
        notifyExp.assertForOverFulfill = false

        let token = reader.observeChanges {
            counter.inc()
            notifyExp.fulfill()
        }
        defer { token.cancel() }

        // Silent writer must not post cross-process notification.
        silentWriter.append(AuditEvent(command: "silent_op", harness: "cli", detail: "no notify", ok: true, latencyMs: 0.2))
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        XCTAssertEqual(counter.get(), 0)

        // Notifying writer must fire observer.
        writer.append(AuditEvent(command: "memories_status", harness: "cli", detail: "read-only status", ok: true, latencyMs: 0.4))
        wait(for: [notifyExp], timeout: 3.0)
        XCTAssertEqual(reader.tail(limit: 1).first?.command, "memories_status")
    }

    func testRemSleepSchedulerNotifiesOnRunComplete() async throws {
        let dir = try makeTempDir("fm_rem_notify")
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = BrainStore(persistenceURL: dir.appendingPathComponent("brain.db"))
        let scheduler = RemSleepScheduler(idleThresholdSeconds: 0, pollIntervalSeconds: 60)
        let exp = expectation(description: "rem sleep run completion callback")
        exp.assertForOverFulfill = false

        await scheduler.start(
            store: store,
            modeProvider: { .deterministicOnly },
            llmIdProvider: { "deterministic-only" },
            autoPruneProvider: { false },
            stageAirlockProvider: { false },
            onRunComplete: { record in
                if record.scheduleMode == SleepScheduleMode.deterministicOnly.rawValue {
                    exp.fulfill()
                }
            }
        )
        await fulfillment(of: [exp], timeout: 3.0)
        await scheduler.stop()
    }
}
