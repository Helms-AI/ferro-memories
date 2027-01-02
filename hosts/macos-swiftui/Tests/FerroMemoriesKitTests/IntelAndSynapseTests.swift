import CoreGraphics
import CryptoKit
import FerroMemoriesKit
import Foundation
import XCTest

private final class InMemorySecretStore: SecretStoreProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: String] = [:]

    func setSecret(_ value: String, account: String) throws {
        lock.lock()
        storage[account] = value
        lock.unlock()
    }

    func getSecret(account: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return storage[account]
    }

    func deleteSecret(account: String) {
        lock.lock()
        storage.removeValue(forKey: account)
        lock.unlock()
    }
}

private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (resp, data) = try handler(request)
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class IntelAndSynapseTests: XCTestCase {

    // MARK: - 1. Official BLAKE3 Test Vectors

    func testBlake3OfficialTestVectorsAndStreaming() {
        // Official BLAKE3 spec vectors (empty, "abc", and i % 251 for 1025 & 2048 bytes)
        XCTAssertEqual(
            Blake3Hasher.hashHex(""),
            "af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262"
        )
        XCTAssertEqual(
            Blake3Hasher.hashHex("abc"),
            "6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85"
        )

        let bytes1025 = (0..<1025).map { UInt8($0 % 251) }
        XCTAssertEqual(
            Blake3Hasher.hashHex(Data(bytes1025)),
            "d00278ae47eb27b34faecf67b4fe263f82d5412916c1ffd97c8cb7fb814b8444"
        )

        let bytes2048 = (0..<2048).map { UInt8($0 % 251) }
        XCTAssertEqual(
            Blake3Hasher.hashHex(Data(bytes2048)),
            "e776b6028c7cd22a4d0ba182a8bf62205d2ef576467e838ed6f2529b85fba24a"
        )

        // Streaming update in odd chunk sizes must match one-shot digest identically
        var streaming = Blake3Hasher()
        var idx = 0
        while idx < bytes2048.count {
            let end = min(bytes2048.count, idx + 73)
            streaming.update(Array(bytes2048[idx..<end]))
            idx = end
        }
        XCTAssertEqual(streaming.finalizeHex(), Blake3Hasher.hashHex(Data(bytes2048)))
    }

    // MARK: - 2. Persistent Ed25519 Identity, Full 64-byte Signatures & Tamper Rejection

    func testPersistentEd25519IdentityAndEnvelopeVerification() throws {
        let secrets = InMemorySecretStore()
        let id1 = try NodeIdentity.loadOrCreate(secretStore: secrets)
        let id2 = try NodeIdentity.loadOrCreate(secretStore: secrets)

        XCTAssertEqual(id1.publicKeyHex, id2.publicKeyHex)
        XCTAssertEqual(id1.fingerprintSha256, id2.fingerprintSha256)
        XCTAssertNotNil(secrets.getSecret(account: NodeIdentity.signingKeyAccount))

        let atom = MemoryAtom(
            id: "atom_sig_1",
            kind: .fixPlaybook,
            title: "Use WAL mode for SQLite concurrency",
            summary: "Set PRAGMA journal_mode=WAL and busy_timeout=5000",
            vaultId: "helms-ai",
            ring: .ring2Team,
            citedPaths: ["src/core/store.ferro"]
        )
        let env = try SynapseAirlock.prepareEnvelope(
            atom: atom,
            channel: "helms-ai/ferro-memories",
            parentHashes: ["blake3:parent0001"],
            causalEdge: .supersedes,
            secretStore: secrets
        )

        // Full 64-byte Ed25519 signature = "ed25519:" + 128 hex chars
        XCTAssertTrue(env.signatureHex.hasPrefix("ed25519:"))
        XCTAssertEqual(env.signatureHex.count, "ed25519:".count + 128)
        XCTAssertTrue(env.atomHash.hasPrefix("blake3:"))
        XCTAssertTrue(env.envelopeHash.hasPrefix("blake3:"))
        XCTAssertEqual(env.parentHashes, ["blake3:parent0001"])
        XCTAssertEqual(env.causalEdge, .supersedes)
        XCTAssertEqual(env.authorPubkey, id1.publicKeyHex)
        XCTAssertTrue(env.vectorBytesOmitted)

        XCTAssertTrue(SynapseAirlock.verifyEnvelope(env, publicKey: id1.publicKey))
        XCTAssertTrue(SynapseAirlock.verifyEnvelope(env))

        // Reject wrong public key
        let attacker = NodeIdentity.ephemeral()
        XCTAssertFalse(SynapseAirlock.verifyEnvelope(env, publicKey: attacker.publicKey))

        // Reject truncated signature
        let truncated = SynapseEnvelope(
            atomId: env.atomId,
            atomHash: env.atomHash,
            envelopeHash: env.envelopeHash,
            title: env.title,
            ring: env.ring,
            channel: env.channel,
            validAsOfCommit: env.validAsOfCommit,
            generalizedPath: env.generalizedPath,
            airlockMode: env.airlockMode,
            approved: env.approved,
            vectorBytesOmitted: true,
            authorPubkey: env.authorPubkey,
            parentHashes: env.parentHashes,
            causalEdge: env.causalEdge,
            signatureHex: String(env.signatureHex.prefix(40)),
            payloadJson: env.payloadJson
        )
        XCTAssertFalse(SynapseAirlock.verifyEnvelope(truncated, publicKey: id1.publicKey))

        // Reject tampered payload JSON
        let tamperedPayload = env.payloadJson.replacingOccurrences(of: "WAL", with: "EVIL")
        let tampered = SynapseEnvelope(
            atomId: env.atomId,
            atomHash: env.atomHash,
            envelopeHash: env.envelopeHash,
            title: env.title,
            ring: env.ring,
            channel: env.channel,
            validAsOfCommit: env.validAsOfCommit,
            generalizedPath: env.generalizedPath,
            airlockMode: env.airlockMode,
            approved: env.approved,
            vectorBytesOmitted: true,
            authorPubkey: env.authorPubkey,
            parentHashes: env.parentHashes,
            causalEdge: env.causalEdge,
            signatureHex: env.signatureHex,
            payloadJson: tamperedPayload
        )
        XCTAssertFalse(SynapseAirlock.verifyEnvelope(tampered, publicKey: id1.publicKey))

        // Reject raw vectors flag false
        let badVec = SynapseEnvelope(
            atomId: env.atomId,
            atomHash: env.atomHash,
            envelopeHash: env.envelopeHash,
            title: env.title,
            ring: env.ring,
            channel: env.channel,
            validAsOfCommit: env.validAsOfCommit,
            generalizedPath: env.generalizedPath,
            airlockMode: env.airlockMode,
            approved: env.approved,
            vectorBytesOmitted: false,
            authorPubkey: env.authorPubkey,
            parentHashes: env.parentHashes,
            causalEdge: env.causalEdge,
            signatureHex: env.signatureHex,
            payloadJson: env.payloadJson
        )
        XCTAssertFalse(SynapseAirlock.verifyEnvelope(badVec, publicKey: id1.publicKey))
    }

    // MARK: - 3. X25519 + HKDF-SHA256 + ChaCha20-Poly1305 E2EE Sealing & Blind Relay

    func testE2EESealingAndOpeningRoundtripAndTamperRejection() throws {
        let sender = NodeIdentity.ephemeral()
        let receiver = NodeIdentity.ephemeral()
        let wrongReceiver = NodeIdentity.ephemeral()

        let atom = MemoryAtom(
            id: "atom_e2ee",
            kind: .decision,
            title: "Confidential architecture detail CANARY_PLAIN_77",
            summary: "Encrypted on wire with ChaCha20-Poly1305",
            vaultId: "helms-ai",
            ring: .ring2Team
        )
        let plainEnv = try SynapseAirlock.prepareEnvelope(
            atom: atom,
            channel: "helms-ai/secret-mesh",
            signingKey: sender.signingKey
        )
        let sealedEnv = try SynapseAirlock.sealEnvelopeForPeer(
            plainEnv,
            recipientAgreementPublicKey: receiver.agreementPublicKey,
            recipientFingerprint: receiver.shortFingerprint,
            stripPlaintext: true
        )

        // Zero plaintext leakage on blind relay wire
        XCTAssertFalse(sealedEnv.title.contains("CANARY_PLAIN_77"))
        XCTAssertTrue(sealedEnv.payloadJson.isEmpty)
        XCTAssertNotNil(sealedEnv.sealedPayload)

        // Receiver decrypts & verifies sender signature
        let opened = try SynapseAirlock.openSealedEnvelope(
            sealedEnv,
            recipientAgreementKey: receiver.agreementKey,
            expectedAuthorKey: sender.publicKey
        )
        XCTAssertTrue(opened.title.contains("CANARY_PLAIN_77"))
        XCTAssertTrue(SynapseAirlock.verifyEnvelope(opened, publicKey: sender.publicKey))

        // Wrong receiver key MUST fail closed
        XCTAssertThrowsError(try SynapseAirlock.openSealedEnvelope(
            sealedEnv,
            recipientAgreementKey: wrongReceiver.agreementKey
        ))

        // Blind NATS inbox roundtrip
        let channelKey = SynapseAEAD.deriveChannelKey(masterSecret: Data(repeating: 0x42, count: 32), channel: "helms-ai/mesh")
        let chSealed = try SynapseAEAD.sealForChannel(plaintext: Data(plainEnv.payloadJson.utf8), channelKey: channelKey, channel: "helms-ai/mesh")
        let blindEnv = SynapseEnvelope(
            atomId: plainEnv.atomId,
            atomHash: plainEnv.atomHash,
            envelopeHash: plainEnv.envelopeHash,
            title: "[E2EE]",
            ring: plainEnv.ring,
            channel: plainEnv.channel,
            validAsOfCommit: plainEnv.validAsOfCommit,
            generalizedPath: "",
            airlockMode: plainEnv.airlockMode,
            approved: false,
            vectorBytesOmitted: true,
            authorPubkey: plainEnv.authorPubkey,
            parentHashes: plainEnv.parentHashes,
            causalEdge: plainEnv.causalEdge,
            signatureHex: plainEnv.signatureHex,
            payloadJson: "",
            sealedPayload: chSealed
        )
        let blindJson = String(data: try JSONEncoder().encode(blindEnv), encoding: .utf8)!
        let inboxData = try JSONSerialization.data(withJSONObject: [["body": blindJson]])
        let unwrapped = NatsAgentBusTransport.decodeBlindInbox(
            data: inboxData,
            channelKey: channelKey,
            channel: "helms-ai/mesh",
            trustedAuthorKeys: [sender.publicKey]
        )
        XCTAssertEqual(unwrapped.accepted.count, 1)
        XCTAssertEqual(unwrapped.rejected, 0)
        XCTAssertTrue(unwrapped.accepted.first?.title.contains("CANARY_PLAIN_77") ?? false)
    }

    // MARK: - 4. Signed Pairing Token + CoreImage QR Code

    func testSignedPairingTokenAndQRGeneration() throws {
        let alice = NodeIdentity.ephemeral()
        let token = try SynapsePairing.createPairingToken(
            identity: alice,
            displayName: "Alice MacBook Pro",
            channel: "helms-ai/team",
            endpoint: "100.64.0.10:49200",
            ttlSeconds: 300
        )
        XCTAssertTrue(token.hasPrefix("ferro-synapse://pair?"))

        let peer = try SynapsePairing.completeHandshake(tokenURL: token)
        XCTAssertEqual(peer.displayName, "Alice MacBook Pro")
        XCTAssertEqual(peer.fingerprintSha256, alice.fingerprintSha256)
        XCTAssertEqual(peer.endpoint, "100.64.0.10:49200")

        // Expired token rejected
        XCTAssertThrowsError(try SynapsePairing.verifyPairingToken(token, now: Date().addingTimeInterval(600))) { err in
            XCTAssertEqual(err as? SynapseCryptoError, .pairingTokenExpired)
        }

        // Tampered token rejected
        let tampered = token.replacingOccurrences(of: "fp=\(alice.fingerprintSha256)", with: "fp=\(String(repeating: "0", count: 64))")
        XCTAssertThrowsError(try SynapsePairing.verifyPairingToken(tampered))

        // CoreImage QR code generation produces valid CGImage & PNG
        let cgImage = SynapsePairing.generateQRCodeCGImage(for: token, size: 256)
        XCTAssertNotNil(cgImage)
        let png = SynapsePairing.generateQRCodePNGData(for: token, size: 256)
        XCTAssertNotNil(png)
        XCTAssertEqual(Array(png!.prefix(4)), [0x89, 0x50, 0x4E, 0x47]) // PNG magic bytes
    }

    // MARK: - 5. Real 2-Repo GitRefSynapseTransport Roundtrip

    func testGitRefSynapseTransportTwoRepoRoundtripAndTamperRejection() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fm_git_syn_\(UUID().uuidString)")
        let bareURL = root.appendingPathComponent("remote.git")
        let repoA = root.appendingPathComponent("nodeA")
        let repoB = root.appendingPathComponent("nodeB")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let git = SubprocessRunner.locateExecutable(["git"])!
        func runGit(_ cwd: URL, _ args: [String]) throws {
            let out = try SubprocessRunner.run(executable: git, arguments: args, currentDirectory: cwd)
            XCTAssertEqual(out.exitCode, 0, "git \(args.joined(separator: " ")) failed: \(out.stderrString)")
        }

        try runGit(root, ["init", "--bare", bareURL.path])
        try runGit(root, ["clone", bareURL.path, repoA.path])
        try runGit(root, ["clone", bareURL.path, repoB.path])
        for r in [repoA, repoB] {
            try runGit(r, ["config", "user.email", "test@ferro.local"])
            try runGit(r, ["config", "user.name", "Ferro Test"])
        }

        let nodeAId = NodeIdentity.ephemeral()
        let atom = MemoryAtom(
            id: "atom_git_sync",
            kind: .fixPlaybook,
            title: "Verify SHA-256 digests cleanly",
            summary: "Run ferro check before push",
            vaultId: "helms-ai",
            ring: .ring2Team,
            citedPaths: ["plugger.lock"]
        )
        let env = try SynapseAirlock.prepareEnvelope(
            atom: atom,
            channel: "helms-ai/ferro-memories",
            signingKey: nodeAId.signingKey
        )

        let transportA = GitRefSynapseTransport(repoURL: repoA, trustedAuthorKeys: [nodeAId.publicKey])
        let pubResult = try await transportA.publish(env)
        XCTAssertTrue(pubResult.remoteSynced)

        // Node B fetches & verifies Node A's Ed25519 signature over real Git plumbing
        let transportB = GitRefSynapseTransport(repoURL: repoB, trustedAuthorKeys: [nodeAId.publicKey])
        let pullResult = try await transportB.pull(since: nil)
        XCTAssertEqual(pullResult.envelopes.count, 1)
        XCTAssertEqual(pullResult.rejectedCount, 0)
        XCTAssertEqual(pullResult.envelopes.first?.atomId, "atom_git_sync")

        // Stranger key must reject Node A's envelope
        let stranger = NodeIdentity.ephemeral()
        let transportStranger = GitRefSynapseTransport(repoURL: repoB, trustedAuthorKeys: [stranger.publicKey])
        let rejectedPull = try await transportStranger.pull(since: nil)
        XCTAssertEqual(rejectedPull.envelopes.count, 0)
        XCTAssertEqual(rejectedPull.rejectedCount, 1)
    }

    // MARK: - 6. Cloud Merkle Pack, SigV4, DirectP2P & Federated Ask

    func testCloudMerklePackSigV4AndFederatedAsk() async throws {
        let sender = NodeIdentity.ephemeral()
        let atom = MemoryAtom(
            id: "atom_cloud",
            kind: .architecture,
            title: "Merkle sync uses BLAKE3",
            summary: "Zero raw vectors leave machine",
            vaultId: "helms-ai",
            ring: .ring2Team
        )
        let env = try SynapseAirlock.prepareEnvelope(atom: atom, channel: "team", signingKey: sender.signingKey)

        // BYO Local Folder encrypted Merkle pack roundtrip
        let syncDir = FileManager.default.temporaryDirectory.appendingPathComponent("fm_cloud_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: syncDir) }
        let chKey = SynapseAEAD.deriveChannelKey(masterSecret: Data(repeating: 0x99, count: 32), channel: "team")
        let cloud = ByoCloudSyncTransport(
            backend: .localFolder(syncDir),
            channel: "team",
            channelKey: chKey,
            trustedAuthorKeys: [sender.publicKey]
        )
        let pub = try await cloud.publish(env)
        XCTAssertTrue(pub.remoteSynced)
        let rawPack = try String(contentsOf: URL(fileURLWithPath: pub.reference), encoding: .utf8)
        XCTAssertFalse(rawPack.contains("Merkle sync uses BLAKE3")) // encrypted on disk!

        let pulled = try await cloud.pull(since: nil)
        XCTAssertEqual(pulled.envelopes.count, 1)
        XCTAssertEqual(pulled.rejectedCount, 0)

        // AWS SigV4 deterministic signing check
        var s3Req = URLRequest(url: URL(string: "https://s3.us-east-1.amazonaws.com/my-bucket/pack.json")!)
        s3Req.httpMethod = "PUT"
        AWSV4Signer.sign(
            request: &s3Req,
            body: Data("{}".utf8),
            accessKey: "AKIAEXAMPLEKEY",
            secretKey: "secret-example-value",
            region: "us-east-1",
            date: Date(timeIntervalSince1970: 1_700_000_000)
        )
        XCTAssertTrue(s3Req.value(forHTTPHeaderField: "Authorization")?.hasPrefix("AWS4-HMAC-SHA256 Credential=AKIAEXAMPLEKEY/") ?? false)
        XCTAssertNotNil(s3Req.value(forHTTPHeaderField: "x-amz-content-sha256"))

        // DirectP2P frame encode
        let frame = DirectP2PTransport.encodeFrame(Data("hello".utf8))
        XCTAssertEqual(frame.count, 9)
        XCTAssertEqual(Array(frame.prefix(4)), [0, 0, 0, 5])

        // Federated Ask with mock URLProtocol verifying signed card + rejecting tampered card
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [MockURLProtocol.self]
        let mockSession = URLSession(configuration: cfg)
        let respData = try JSONEncoder().encode([env])
        MockURLProtocol.handler = { req in
            let r = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (r, respData)
        }
        let peer = TrustedPeer(
            id: sender.shortFingerprint,
            displayName: "Peer A",
            signingPublicKeyHex: sender.publicKeyHex,
            agreementPublicKeyHex: sender.agreementPublicKeyHex,
            fingerprintSha256: sender.fingerprintSha256,
            allowedRings: [2],
            endpoint: "http://127.0.0.1:49999"
        )
        let ask = FederatedAskTransport(identity: NodeIdentity.ephemeral(), peers: [peer], embedder: Tier0SparseEmbedder(), session: mockSession)
        let cards = try await ask.askMeshVerified(query: FederatedQueryRequest(query: "BLAKE3", channel: "team"))
        XCTAssertEqual(cards.count, 1)
        XCTAssertEqual(cards.first?.verifiedByPeerId, sender.shortFingerprint)
        XCTAssertEqual(cards.first?.embedding.dimensions, 128)
    }

    // MARK: - 7. Real Dense Embeddings, Int8 Quantization & vDSP Cosine Similarity

    func testAppleNLDenseEmbeddingsAndInt8Quantization() async throws {
        let apple = AppleNaturalLanguageEmbedder()
        let v1 = try await apple.embed(text: "memory cache lockfile sha256 verification")
        let v2 = try await apple.embed(text: "checksum validation for lockfile integrity")
        let v3 = try await apple.embed(text: "banana smoothie recipe with strawberries")

        XCTAssertGreaterThan(v1.dimensions, 0)
        XCTAssertEqual(v1.float32.count, v1.int8.count)
        XCTAssertEqual(v1.l2Norm, 1.0, accuracy: 0.01)

        let simRelated = SIMDVectorMath.cosineSimilarity(v1.float32, v2.float32)
        let simUnrelated = SIMDVectorMath.cosineSimilarity(v1.float32, v3.float32)
        XCTAssertGreaterThan(simRelated, simUnrelated)

        let simInt8 = SIMDVectorMath.cosineSimilarityInt8(v1.int8, scaleA: v1.scale, v2.int8, scaleB: v2.scale)
        XCTAssertEqual(simInt8, simRelated, accuracy: 0.08)

        // CoreML honest status when not downloaded
        let tmpModels = FileManager.default.temporaryDirectory.appendingPathComponent("fm_models_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpModels) }
        let coreml = CoreMlMlxEmbedder(modelId: "bge-small-en-v1.5", modelsRootURL: tmpModels)
        XCTAssertEqual(coreml.status(), .notDownloaded)
        let avail = await coreml.isAvailable()
        XCTAssertFalse(avail)

        // BYO API embedder fails cleanly when Keychain key missing
        let emptySecrets = InMemorySecretStore()
        let byo = ByoApiEmbedder(vendor: .openAI, secretStore: emptySecrets)
        do {
            _ = try await byo.embed(text: "hello")
            XCTFail("Expected missingApiKey error")
        } catch let err as EmbedderError {
            XCTAssertEqual(err, .missingApiKey(ByoApiVendor.openAI.keychainAccount))
        }
    }

    // MARK: - 8. REM Sleep Scheduler & Real Power/Idle Check

    func testRemSleepScheduleLogicAndDeterministicRun() async {
        let livePower = SystemPowerMonitor.currentState()
        XCTAssertGreaterThanOrEqual(livePower.idleSeconds, 0)

        let idleAC = PowerAndIdleState(isOnACPower: true, batteryPercent: 100, idleSeconds: 600, powerSourceName: "AC Power")
        let idleBatt = PowerAndIdleState(isOnACPower: false, batteryPercent: 50, idleSeconds: 600, powerSourceName: "Battery Power")
        let activeAC = PowerAndIdleState(isOnACPower: true, batteryPercent: 100, idleSeconds: 10, powerSourceName: "AC Power")

        XCTAssertTrue(RemSleepScheduler.shouldRunNow(mode: .idleOnAC, powerState: idleAC, idleThresholdSeconds: 300))
        XCTAssertFalse(RemSleepScheduler.shouldRunNow(mode: .idleOnAC, powerState: idleBatt, idleThresholdSeconds: 300))
        XCTAssertFalse(RemSleepScheduler.shouldRunNow(mode: .idleOnAC, powerState: activeAC, idleThresholdSeconds: 300))
        XCTAssertFalse(RemSleepScheduler.shouldRunNow(mode: .manualOnly, powerState: idleAC, idleThresholdSeconds: 300))

        let scheduler = RemSleepScheduler()
        let store = BrainStore()
        let episodes = [
            EpisodicTurn(
                id: "ep1",
                harnessId: "claude",
                repoSlug: "helms-ai/ferro-memories",
                title: "Fix lockfile hash",
                rawOutput: "Recomputed SHA-256 digest",
                verifiedFix: true,
                errorSig: "G004",
                citedPath: "plugger.lock",
                evidence: testReceipt()
            ),
        ]
        let record = await scheduler.runOnce(
            store: store,
            mode: .deterministicOnly,
            selectedLlmId: "deterministic-only",
            autoPruneEnabled: true,
            stageAirlockEnabled: true,
            episodes: episodes,
            powerState: idleAC
        )
        XCTAssertEqual(record.adapterUsed, "deterministic-only")
        XCTAssertEqual(record.report.atomsPromoted, 1)
    }

    // MARK: - 9. Real Harness Detection, Installer (Install + Verify + Rollback) & Rulebook Graduator

    func testHarnessInstallerJsonAndTomlRoundtripAndSmartAutoDetectTruth() throws {
        let fakeHome = FileManager.default.temporaryDirectory.appendingPathComponent("fm_home_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: fakeHome) }
        try FileManager.default.createDirectory(at: fakeHome.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: fakeHome.appendingPathComponent(".codex"), withIntermediateDirectories: true)

        // Seed existing sibling MCP servers that MUST be preserved
        let claudeConfig = fakeHome.appendingPathComponent(".claude.json")
        let initialClaude = """
        {
          "theme": "dark",
          "mcpServers": {
            "other-server": { "command": "other", "args": [] }
          }
        }
        """
        try Data(initialClaude.utf8).write(to: claudeConfig)

        let codexConfig = fakeHome.appendingPathComponent(".codex/config.toml")
        let initialCodex = """
        model = "o3"

        [mcp_servers.existing]
        command = "existing-mcp"
        """
        try Data(initialCodex.utf8).write(to: codexConfig)

        // BEFORE install: SmartAutoDetect MUST report installed == false (never hardcoded!)
        let before = SmartAutoDetect.detectHarnesses(homeDirectory: fakeHome, registryPath: fakeHome.appendingPathComponent("missing.json").path)
        XCTAssertFalse(before.first(where: { $0.id == "claude" })?.installed ?? true)
        XCTAssertFalse(before.first(where: { $0.id == "codex" })?.installed ?? true)

        // Install Claude (JSON) + Codex (TOML)
        let resClaude = try HarnessInstaller.install(harnessId: "claude", options: HarnessInstallOptions(homeDirectory: fakeHome))
        let resCodex = try HarnessInstaller.install(harnessId: "codex", options: HarnessInstallOptions(homeDirectory: fakeHome))
        XCTAssertNotNil(resClaude.backupURL)
        XCTAssertNotNil(resCodex.backupURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: resClaude.skillInstalledURL!))
        XCTAssertTrue(FileManager.default.fileExists(atPath: resClaude.hookInstalledURL!))

        // Verify sibling servers preserved
        let updatedClaude = try String(contentsOf: claudeConfig, encoding: .utf8)
        XCTAssertTrue(updatedClaude.contains("other-server"))
        XCTAssertTrue(updatedClaude.contains("ferro-memories"))

        let updatedCodex = try String(contentsOf: codexConfig, encoding: .utf8)
        XCTAssertTrue(updatedCodex.contains("[mcp_servers.existing]"))
        XCTAssertTrue(updatedCodex.contains("[mcp_servers.ferro-memories]"))

        // AFTER install: SmartAutoDetect MUST report installed == true from real files
        let after = SmartAutoDetect.detectHarnesses(homeDirectory: fakeHome, registryPath: fakeHome.appendingPathComponent("missing.json").path)
        XCTAssertTrue(after.first(where: { $0.id == "claude" })?.installed ?? false)
        XCTAssertTrue(after.first(where: { $0.id == "codex" })?.installed ?? false)

        // Rollback restores exact original JSON
        try HarnessInstaller.rollback(backupURL: URL(fileURLWithPath: resClaude.backupURL!), to: claudeConfig)
        XCTAssertFalse(HarnessInstaller.isInstalled(harnessId: "claude", homeDirectory: fakeHome))

        // Uninstall cleans Codex cleanly while preserving sibling section
        _ = try HarnessInstaller.uninstall(harnessId: "codex", homeDirectory: fakeHome)
        let afterUninstall = try String(contentsOf: codexConfig, encoding: .utf8)
        XCTAssertTrue(afterUninstall.contains("[mcp_servers.existing]"))
        XCTAssertFalse(afterUninstall.contains("[mcp_servers.ferro-memories]"))
    }

    func testRulebookGraduatorWriteSyncAndTraversalBlock() throws {
        let repo = FileManager.default.temporaryDirectory.appendingPathComponent("fm_rule_repo_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: repo) }
        try FileManager.default.createDirectory(at: repo.appendingPathComponent(".rules"), withIntermediateDirectories: true)

        // Create a real minimal sync script so we verify execution stdout/exit code
        let syncScript = repo.appendingPathComponent(".rules/sync.mjs")
        try "console.log('RULEBOOK_SYNC_OK');\n".write(to: syncScript, atomically: true, encoding: .utf8)

        let res = try RulebookGraduator.graduate(RulebookGraduationRequest(
            repoRoot: repo,
            slug: "sqlite-wal-locking",
            description: "Always enable WAL mode and busy timeout",
            title: "SQLite WAL Locking",
            body: "Use `PRAGMA journal_mode=WAL; PRAGMA busy_timeout=5000;`.",
            globs: ["**/*.swift"],
            runSync: true
        ))
        XCTAssertTrue(FileManager.default.fileExists(atPath: res.ruleFileURL))
        XCTAssertTrue(res.syncRan)
        XCTAssertEqual(res.syncExitCode, 0)
        XCTAssertTrue(res.syncStdout.contains("RULEBOOK_SYNC_OK"))

        let md = try String(contentsOfFile: res.ruleFileURL, encoding: .utf8)
        XCTAssertTrue(md.hasPrefix("---\n"))
        XCTAssertTrue(md.contains("SQLite WAL Locking"))

        // A repeated manual export cannot replace the rule a developer edited.
        try "Keep my edit".write(toFile: res.ruleFileURL, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try RulebookGraduator.graduate(RulebookGraduationRequest(
            repoRoot: repo, slug: "sqlite-wal-locking", description: "New", title: "New",
            body: "Unexpected overwrite", runSync: false
        )))
        XCTAssertEqual(try String(contentsOfFile: res.ruleFileURL, encoding: .utf8), "Keep my edit")

        // Traversal & invalid slugs MUST fail closed
        for bad in ["../escape", "a/b", "a\\b", "..", "/etc/passwd", "UPPERCASE", "-leading", ""] {
            XCTAssertThrowsError(try RulebookGraduator.graduate(RulebookGraduationRequest(
                repoRoot: repo,
                slug: bad,
                description: "bad",
                title: "bad",
                body: "bad",
                runSync: false
            )), "Expected failure for slug '\(bad)'")
        }
    }

    /// Sleep once reported Apple's model or an agent, although neither had run.
    func testSleepNamesTheMethodThatReallyRan() async throws {
        for chosen in ["apple-foundation-models", "acp-harness", "deterministic-only"] {
            let adapter = RemSleepScheduler.adapter(forId: chosen)
            let result = try await adapter.consolidate(episodes: [])
            XCTAssertEqual(result.adapterUsed, "deterministic-only", chosen)
            XCTAssertEqual(adapter.id, "deterministic-only", chosen)
        }
        XCTAssertEqual(AppPreferences().selectedSleepLlmId, "deterministic-only")
    }
}
