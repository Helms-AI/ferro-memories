import CryptoKit
import Foundation
import Network

// MARK: - All 5 Real Pluggable Synapse Transports (@ferro/synapse-transport@1)

public enum TransportError: Error, Sendable, Equatable, LocalizedError {
    case ringViolation(Int)
    case vectorBytesPresent
    case commandFailed(tool: String, exitCode: Int32, stderr: String)
    case commandTimedOut(tool: String)
    case toolMissing(String)
    case missingCredential(String)
    case networkFailure(String)
    case invalidPayload(String)
    case peerNotAuthorized(String)
    case merkleMismatch(expected: String, actual: String)

    public var errorDescription: String? {
        switch self {
        case .ringViolation(let r): return "E_RING_VIOLATION: Ring \(r) cannot egress over Synapse transport."
        case .vectorBytesPresent: return "E_VECTOR_EGRESS_FORBIDDEN: Transport refused envelope carrying raw vector bytes."
        case .commandFailed(let tool, let code, let err): return "\(tool) exited with code \(code): \(err.prefix(240))"
        case .commandTimedOut(let tool): return "\(tool) timed out."
        case .toolMissing(let tool): return "Required CLI tool not found: \(tool)"
        case .missingCredential(let acct): return "Missing Keychain credential: \(acct)"
        case .networkFailure(let msg): return "Transport network failure: \(msg)"
        case .invalidPayload(let msg): return "Invalid transport payload: \(msg)"
        case .peerNotAuthorized(let id): return "Peer is not authorized in trusted peer set: \(id)"
        case .merkleMismatch(let exp, let act): return "Merkle pack digest mismatch (expected \(exp.prefix(12)), got \(act.prefix(12)))"
        }
    }
}

public struct TransportPublishResult: Codable, Sendable, Equatable {
    public let transport: SynapseTransportKind
    public let envelopeHash: String
    public let remoteSynced: Bool
    public let reference: String
    public let detail: String

    public init(
        transport: SynapseTransportKind,
        envelopeHash: String,
        remoteSynced: Bool,
        reference: String,
        detail: String
    ) {
        self.transport = transport
        self.envelopeHash = envelopeHash
        self.remoteSynced = remoteSynced
        self.reference = reference
        self.detail = detail
    }
}

public struct TransportPullResult: Codable, Sendable, Equatable {
    public let transport: SynapseTransportKind
    public let envelopes: [SynapseEnvelope]
    public let rejectedCount: Int
    public let nextCursor: String?

    public init(
        transport: SynapseTransportKind,
        envelopes: [SynapseEnvelope],
        rejectedCount: Int,
        nextCursor: String?
    ) {
        self.transport = transport
        self.envelopes = envelopes
        self.rejectedCount = rejectedCount
        self.nextCursor = nextCursor
    }
}

public struct TransportHealthStatus: Codable, Sendable, Equatable {
    public let transport: SynapseTransportKind
    public let healthy: Bool
    public let statusLabel: String
    public let detail: String
    public let latencyMs: Double

    public init(
        transport: SynapseTransportKind,
        healthy: Bool,
        statusLabel: String,
        detail: String,
        latencyMs: Double
    ) {
        self.transport = transport
        self.healthy = healthy
        self.statusLabel = statusLabel
        self.detail = detail
        self.latencyMs = latencyMs
    }
}

public struct FederatedQueryRequest: Codable, Sendable, Equatable {
    public let queryId: String
    public let query: String
    public let channel: String
    public let maxResults: Int
    public let budgetTokens: Int
    public let requesterPubkeyHex: String
    public let signatureHex: String

    enum CodingKeys: String, CodingKey {
        case query, channel
        case queryId = "query_id"
        case maxResults = "max_results"
        case budgetTokens = "budget_tokens"
        case requesterPubkeyHex = "requester_pubkey_hex"
        case signatureHex = "signature_hex"
    }

    public init(
        queryId: String = "q_\(UUID().uuidString.prefix(8).lowercased())",
        query: String,
        channel: String,
        maxResults: Int = 8,
        budgetTokens: Int = 600,
        requesterPubkeyHex: String = "",
        signatureHex: String = ""
    ) {
        self.queryId = queryId
        self.query = query
        self.channel = channel
        self.maxResults = maxResults
        self.budgetTokens = budgetTokens
        self.requesterPubkeyHex = requesterPubkeyHex
        self.signatureHex = signatureHex
    }

    public func signed(with identity: NodeIdentity) throws -> FederatedQueryRequest {
        let canonical = Data("\(queryId)|\(query)|\(channel)|\(maxResults)|\(budgetTokens)|\(identity.publicKeyHex)".utf8)
        let sig = try NodeIdentity.sign(canonical, with: identity.signingKey)
        return FederatedQueryRequest(
            queryId: queryId,
            query: query,
            channel: channel,
            maxResults: maxResults,
            budgetTokens: budgetTokens,
            requesterPubkeyHex: identity.publicKeyHex,
            signatureHex: sig
        )
    }
}

public struct FederatedAnswerCard: Sendable, Equatable {
    public let envelope: SynapseEnvelope
    public let embedding: QuantizedEmbedding
    public let verifiedByPeerId: String

    public init(envelope: SynapseEnvelope, embedding: QuantizedEmbedding, verifiedByPeerId: String) {
        self.envelope = envelope
        self.embedding = embedding
        self.verifiedByPeerId = verifiedByPeerId
    }
}

public protocol SynapseTransportProtocol: Sendable {
    var kind: SynapseTransportKind { get }
    func publish(_ envelope: SynapseEnvelope) async throws -> TransportPublishResult
    func pull(since cursor: String?) async throws -> TransportPullResult
    func healthCheck() async -> TransportHealthStatus
    func askMesh(query: FederatedQueryRequest) async throws -> [SynapseEnvelope]
}

// MARK: - Safe Subprocess Runner (Zero Shell Interpolation + Hard Timeout)

public struct SubprocessOutput: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: Data
    public let stderr: Data
    public var stdoutString: String { String(data: stdout, encoding: .utf8) ?? "" }
    public var stderrString: String { String(data: stderr, encoding: .utf8) ?? "" }
}

public enum SubprocessRunner {
    public static func locateExecutable(_ names: [String], extraPaths: [String] = []) -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var searchDirs = extraPaths
        searchDirs.append(contentsOf: [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "\(home)/.local/bin",
            "\(home)/.local/share/mise/shims",
            "\(home)/.magnitude/bin",
        ])
        for name in names {
            if name.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: name) {
                return URL(fileURLWithPath: name)
            }
            for dir in searchDirs {
                let candidate = "\(dir)/\(name)"
                if FileManager.default.isExecutableFile(atPath: candidate) {
                    return URL(fileURLWithPath: candidate)
                }
            }
        }
        return nil
    }

    public static func run(
        executable: URL,
        arguments: [String],
        currentDirectory: URL? = nil,
        stdinData: Data? = nil,
        timeoutSeconds: TimeInterval = 15.0
    ) throws -> SubprocessOutput {
        let proc = Process()
        proc.executableURL = executable
        proc.arguments = arguments
        if let cwd = currentDirectory {
            proc.currentDirectoryURL = cwd
        }
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        let inPipe = Pipe()
        if stdinData != nil {
            proc.standardInput = inPipe
        }

        let sem = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in sem.signal() }

        try proc.run()

        if let data = stdinData {
            inPipe.fileHandleForWriting.write(data)
            try? inPipe.fileHandleForWriting.close()
        }

        let outData = NSLockBox<Data>(Data())
        let errData = NSLockBox<Data>(Data())
        let readGroup = DispatchGroup()
        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            outData.set(outPipe.fileHandleForReading.readDataToEndOfFile())
            readGroup.leave()
        }
        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errData.set(errPipe.fileHandleForReading.readDataToEndOfFile())
            readGroup.leave()
        }

        if sem.wait(timeout: .now() + timeoutSeconds) == .timedOut {
            proc.terminate()
            throw TransportError.commandTimedOut(tool: executable.lastPathComponent)
        }
        readGroup.wait()

        return SubprocessOutput(
            exitCode: proc.terminationStatus,
            stdout: outData.get(),
            stderr: errData.get()
        )
    }
}

private final class NSLockBox<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T

    init(_ initial: T) { self.value = initial }
    func get() -> T { lock.lock(); defer { lock.unlock() }; return value }
    func set(_ newValue: T) { lock.lock(); value = newValue; lock.unlock() }
}

private func validateOutboundEnvelope(_ envelope: SynapseEnvelope) throws {
    guard envelope.ring >= 1 && envelope.ring <= 3 else {
        throw TransportError.ringViolation(envelope.ring)
    }
    guard envelope.vectorBytesOmitted else {
        throw TransportError.vectorBytesPresent
    }
}

// MARK: - 1. Git-Native Synapse Transport (Real Git Plumbing on `refs/ferro/memories`)

public struct GitRefSynapseTransport: SynapseTransportProtocol {
    public let kind: SynapseTransportKind = .gitRef
    public let repoURL: URL
    public let refName: String
    public let remoteName: String
    public let trustedAuthorKeys: [Curve25519.Signing.PublicKey]
    public let gitExecutable: URL

    public init(
        repoURL: URL,
        refName: String = "refs/ferro/memories",
        remoteName: String = "origin",
        trustedAuthorKeys: [Curve25519.Signing.PublicKey] = [],
        gitExecutable: URL? = nil
    ) {
        self.repoURL = repoURL
        self.refName = refName
        self.remoteName = remoteName
        self.trustedAuthorKeys = trustedAuthorKeys
        self.gitExecutable = gitExecutable ?? SubprocessRunner.locateExecutable(["git"]) ?? URL(fileURLWithPath: "/usr/bin/git")
    }

    private func git(_ args: [String], stdin: Data? = nil, allowFailure: Bool = false) throws -> SubprocessOutput {
        let out = try SubprocessRunner.run(
            executable: gitExecutable,
            arguments: args,
            currentDirectory: repoURL,
            stdinData: stdin,
            timeoutSeconds: 15.0
        )
        if out.exitCode != 0 && !allowFailure {
            throw TransportError.commandFailed(
                tool: "git \(args.first ?? "")",
                exitCode: out.exitCode,
                stderr: out.stderrString.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        return out
    }

    private func resolveRefCommit(_ ref: String) -> String? {
        guard let out = try? git(["rev-parse", "--verify", "--quiet", ref], allowFailure: true),
              out.exitCode == 0 else { return nil }
        let sha = out.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines)
        return sha.isEmpty ? nil : sha
    }

    private func hasRemote() -> Bool {
        guard let out = try? git(["remote"], allowFailure: true), out.exitCode == 0 else { return false }
        return out.stdoutString.split(separator: "\n").map(String.init).contains(remoteName)
    }

    public func publish(_ envelope: SynapseEnvelope) async throws -> TransportPublishResult {
        try validateOutboundEnvelope(envelope)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        let payloadData = try encoder.encode(envelope)

        // 1. Write envelope blob object into Git ODB
        let blobOut = try git(["hash-object", "-w", "--stdin"], stdin: payloadData)
        let blobOid = blobOut.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !blobOid.isEmpty else {
            throw TransportError.invalidPayload("git hash-object returned empty OID")
        }

        // 2. Preserve existing tree entries and upsert `<safeHash>.json`
        let safeName = envelope.envelopeHash
            .replacingOccurrences(of: "blake3:", with: "")
            .replacingOccurrences(of: "/", with: "_")
            .prefix(32)
        let entryName = "\(safeName).json"
        var treeEntries: [String: String] = [:]

        let existingCommit = resolveRefCommit(refName)
        if let parentSha = existingCommit {
            let lsOut = try git(["ls-tree", parentSha], allowFailure: true)
            if lsOut.exitCode == 0 {
                for line in lsOut.stdoutString.split(separator: "\n") {
                    let parts = line.split(separator: "\t", maxSplits: 1)
                    if parts.count == 2 {
                        treeEntries[String(parts[1])] = String(line)
                    }
                }
            }
        }
        treeEntries[entryName] = "100644 blob \(blobOid)\t\(entryName)"

        let mktreeInput = treeEntries.keys.sorted().compactMap { treeEntries[$0] }.joined(separator: "\n") + "\n"
        let treeOut = try git(["mktree"], stdin: Data(mktreeInput.utf8))
        let treeOid = treeOut.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines)

        // 3. Create orphan or chained commit on ref
        var commitArgs = ["commit-tree", treeOid]
        if let parentSha = existingCommit {
            commitArgs.append(contentsOf: ["-p", parentSha])
        }
        commitArgs.append(contentsOf: ["-m", "synapse: \(envelope.atomId) (\(envelope.causalEdge.rawValue))"])
        let commitOut = try git(commitArgs)
        let newCommit = commitOut.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines)

        // 4. Atomically update refs/ferro/memories
        if let parentSha = existingCommit {
            _ = try git(["update-ref", refName, newCommit, parentSha])
        } else {
            _ = try git(["update-ref", refName, newCommit])
        }

        // 5. Push to remote when configured
        var remoteSynced = false
        var detail = "Committed \(newCommit.prefix(10)) to \(refName) (local)"
        if hasRemote() {
            if let pushOut = try? git(["push", remoteName, "\(refName):\(refName)"], allowFailure: true),
               pushOut.exitCode == 0 {
                remoteSynced = true
                detail = "Pushed \(newCommit.prefix(10)) to \(remoteName)/\(refName)"
            } else {
                detail = "Committed locally (\(newCommit.prefix(10))); remote push deferred"
            }
        }

        return TransportPublishResult(
            transport: .gitRef,
            envelopeHash: envelope.envelopeHash,
            remoteSynced: remoteSynced,
            reference: "\(refName)@\(newCommit.prefix(12))",
            detail: detail
        )
    }

    public func pull(since cursor: String?) async throws -> TransportPullResult {
        var targetRef = refName
        if hasRemote() {
            let fetchRef = "refs/remotes/\(remoteName)/ferro-memories"
            if let fetchOut = try? git(["fetch", remoteName, "\(refName):\(fetchRef)"], allowFailure: true),
               fetchOut.exitCode == 0 {
                targetRef = fetchRef
            }
        }

        guard let commitSha = resolveRefCommit(targetRef) else {
            return TransportPullResult(transport: .gitRef, envelopes: [], rejectedCount: 0, nextCursor: nil)
        }
        if let cursor, cursor == commitSha {
            return TransportPullResult(transport: .gitRef, envelopes: [], rejectedCount: 0, nextCursor: commitSha)
        }

        let lsOut = try git(["ls-tree", "-r", targetRef], allowFailure: true)
        guard lsOut.exitCode == 0 else {
            return TransportPullResult(transport: .gitRef, envelopes: [], rejectedCount: 0, nextCursor: commitSha)
        }

        let decoder = JSONDecoder()
        var accepted: [SynapseEnvelope] = []
        var rejected = 0

        for line in lsOut.stdoutString.split(separator: "\n") {
            let halves = line.split(separator: "\t", maxSplits: 1)
            guard halves.count == 2, halves[1].hasSuffix(".json") else { continue }
            let meta = halves[0].split(separator: " ")
            guard meta.count >= 3 else { continue }
            let oid = String(meta[2])
            guard let catOut = try? git(["cat-file", "-p", oid], allowFailure: true),
                  catOut.exitCode == 0,
                  let env = try? decoder.decode(SynapseEnvelope.self, from: catOut.stdout) else {
                rejected += 1
                continue
            }

            let valid: Bool
            if trustedAuthorKeys.isEmpty {
                valid = SynapseAirlock.verifyEnvelope(env)
            } else {
                valid = trustedAuthorKeys.contains { SynapseAirlock.verifyEnvelope(env, publicKey: $0) }
            }
            if valid {
                accepted.append(env)
            } else {
                rejected += 1
            }
        }

        return TransportPullResult(
            transport: .gitRef,
            envelopes: accepted,
            rejectedCount: rejected,
            nextCursor: commitSha
        )
    }

    public func healthCheck() async -> TransportHealthStatus {
        let t0 = DispatchTime.now().uptimeNanoseconds
        let insideRepo = (try? git(["rev-parse", "--is-inside-work-tree"], allowFailure: true))?.exitCode == 0
        let commit = resolveRefCommit(refName)
        let remote = hasRemote()
        let ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
        guard insideRepo else {
            return TransportHealthStatus(
                transport: .gitRef,
                healthy: false,
                statusLabel: "No Repo",
                detail: "Target path is not a Git repository",
                latencyMs: ms
            )
        }
        let detail = commit.map { "Ref \(refName) @ \($0.prefix(8)) · remote=\(remote ? remoteName : "local")" }
            ?? "Ready (ref \(refName) not yet initialized)"
        return TransportHealthStatus(
            transport: .gitRef,
            healthy: true,
            statusLabel: commit != nil ? "Active" : "Ready",
            detail: detail,
            latencyMs: ms
        )
    }

    public func askMesh(query: FederatedQueryRequest) async throws -> [SynapseEnvelope] {
        let pulled = try await pull(since: nil)
        let terms = Set(query.query.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        let matched = pulled.envelopes.filter { env in
            guard terms.isEmpty else {
                let hay = "\(env.title) \(env.payloadJson)".lowercased()
                return terms.contains { hay.contains($0) }
            }
            return true
        }
        return Array(matched.prefix(query.maxResults))
    }
}

// MARK: - 2. NATS / agent-bus Blind E2EE Relay Transport

public struct NatsAgentBusTransport: SynapseTransportProtocol {
    public let kind: SynapseTransportKind = .natsAgentBus
    public let channel: String
    public let roomName: String
    public let channelKey: SymmetricKey
    public let executableURL: URL?
    public let trustedAuthorKeys: [Curve25519.Signing.PublicKey]

    public init(
        channel: String,
        channelKey: SymmetricKey,
        executableURL: URL? = nil,
        trustedAuthorKeys: [Curve25519.Signing.PublicKey] = []
    ) {
        self.channel = channel
        let safe = channel
            .lowercased()
            .map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "-" }
        self.roomName = "ferro-synapse-\(String(safe))"
        self.channelKey = channelKey
        self.executableURL = executableURL ?? SubprocessRunner.locateExecutable(["agent-bus"])
        self.trustedAuthorKeys = trustedAuthorKeys
    }

    public func joinRoom() throws {
        guard let bin = executableURL else { throw TransportError.toolMissing("agent-bus") }
        _ = try SubprocessRunner.run(executable: bin, arguments: ["room", "join", roomName], timeoutSeconds: 5.0)
    }

    public func publish(_ envelope: SynapseEnvelope) async throws -> TransportPublishResult {
        try validateOutboundEnvelope(envelope)
        guard let bin = executableURL else { throw TransportError.toolMissing("agent-bus") }

        let sealed = try SynapseAEAD.sealForChannel(
            plaintext: Data(envelope.payloadJson.utf8),
            channelKey: channelKey,
            channel: channel
        )
        let blindEnvelope = SynapseEnvelope(
            schemaVersion: envelope.schemaVersion,
            contractId: envelope.contractId,
            atomId: envelope.atomId,
            atomHash: envelope.atomHash,
            envelopeHash: envelope.envelopeHash,
            title: "[E2EE Blind Relay]",
            ring: envelope.ring,
            channel: envelope.channel,
            validAsOfCommit: envelope.validAsOfCommit,
            generalizedPath: "",
            airlockMode: envelope.airlockMode,
            approved: envelope.approved,
            vectorBytesOmitted: true,
            authorPubkey: envelope.authorPubkey,
            parentHashes: envelope.parentHashes,
            causalEdge: envelope.causalEdge,
            signatureHex: envelope.signatureHex,
            payloadJson: "",
            sealedPayload: sealed,
            createdAt: envelope.createdAt
        )
        let data = try JSONEncoder().encode(blindEnvelope)
        guard let wireB64 = String(data: data, encoding: .utf8) else {
            throw TransportError.invalidPayload("Failed to encode blind relay envelope")
        }

        let out = try SubprocessRunner.run(
            executable: bin,
            arguments: ["--json", "send", "--room", roomName, wireB64],
            timeoutSeconds: 6.0
        )
        guard out.exitCode == 0 else {
            throw TransportError.commandFailed(tool: "agent-bus", exitCode: out.exitCode, stderr: out.stderrString)
        }
        return TransportPublishResult(
            transport: .natsAgentBus,
            envelopeHash: envelope.envelopeHash,
            remoteSynced: true,
            reference: "room:\(roomName)",
            detail: "Sent AEAD-sealed envelope (zero plaintext) to \(roomName)"
        )
    }

    public func pull(since cursor: String?) async throws -> TransportPullResult {
        guard let bin = executableURL else { throw TransportError.toolMissing("agent-bus") }
        let out = try SubprocessRunner.run(
            executable: bin,
            arguments: ["--json", "inbox", "--room", roomName],
            timeoutSeconds: 5.0
        )
        guard out.exitCode == 0 else {
            throw TransportError.commandFailed(tool: "agent-bus", exitCode: out.exitCode, stderr: out.stderrString)
        }

        let (accepted, rejected) = Self.decodeBlindInbox(
            data: out.stdout,
            channelKey: channelKey,
            channel: channel,
            trustedAuthorKeys: trustedAuthorKeys
        )
        return TransportPullResult(
            transport: .natsAgentBus,
            envelopes: accepted,
            rejectedCount: rejected,
            nextCursor: cursor
        )
    }

    /// Exposed for deterministic unit testing of blind relay unwrapping.
    public static func decodeBlindInbox(
        data: Data,
        channelKey: SymmetricKey,
        channel: String,
        trustedAuthorKeys: [Curve25519.Signing.PublicKey]
    ) -> (accepted: [SynapseEnvelope], rejected: Int) {
        let decoder = JSONDecoder()
        var accepted: [SynapseEnvelope] = []
        var rejected = 0

        let rawStrings: [String]
        if let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] {
            rawStrings = arr.compactMap { ($0["body"] as? String) ?? ($0["text"] as? String) }
        } else if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let msgs = obj["messages"] as? [[String: Any]] {
            rawStrings = msgs.compactMap { ($0["body"] as? String) ?? ($0["text"] as? String) }
        } else {
            rawStrings = []
        }

        for body in rawStrings {
            guard let envData = body.data(using: .utf8),
                  let blind = try? decoder.decode(SynapseEnvelope.self, from: envData),
                  let sealed = blind.sealedPayload,
                  let plain = try? SynapseAEAD.openForChannel(sealed: sealed, channelKey: channelKey, channel: channel),
                  let plainJson = String(data: plain, encoding: .utf8) else {
                rejected += 1
                continue
            }
            let wireObj = (try? JSONSerialization.jsonObject(with: plain)) as? [String: Any]
            let restoredTitle = (wireObj?["title"] as? String) ?? blind.atomId
            let restoredPath = (wireObj?["cited_path"] as? String) ?? blind.generalizedPath
            let restored = SynapseEnvelope(
                schemaVersion: blind.schemaVersion,
                contractId: blind.contractId,
                atomId: blind.atomId,
                atomHash: blind.atomHash,
                envelopeHash: blind.envelopeHash,
                title: restoredTitle,
                ring: blind.ring,
                channel: blind.channel,
                validAsOfCommit: blind.validAsOfCommit,
                generalizedPath: restoredPath,
                airlockMode: blind.airlockMode,
                approved: blind.approved,
                vectorBytesOmitted: true,
                authorPubkey: blind.authorPubkey,
                parentHashes: blind.parentHashes,
                causalEdge: blind.causalEdge,
                signatureHex: blind.signatureHex,
                payloadJson: plainJson,
                sealedPayload: nil,
                createdAt: blind.createdAt
            )
            let ok = trustedAuthorKeys.isEmpty
                ? SynapseAirlock.verifyEnvelope(restored)
                : trustedAuthorKeys.contains { SynapseAirlock.verifyEnvelope(restored, publicKey: $0) }
            if ok {
                accepted.append(restored)
            } else {
                rejected += 1
            }
        }
        return (accepted, rejected)
    }

    public func healthCheck() async -> TransportHealthStatus {
        let t0 = DispatchTime.now().uptimeNanoseconds
        guard let bin = executableURL else {
            return TransportHealthStatus(
                transport: .natsAgentBus,
                healthy: false,
                statusLabel: "Missing CLI",
                detail: "Install agent-bus CLI to enable blind NATS relay",
                latencyMs: 0
            )
        }
        let out = try? SubprocessRunner.run(executable: bin, arguments: ["--json", "status"], timeoutSeconds: 2.5)
        let ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
        if let out, out.exitCode == 0 {
            return TransportHealthStatus(
                transport: .natsAgentBus,
                healthy: true,
                statusLabel: "Connected",
                detail: "agent-bus ready · room \(roomName)",
                latencyMs: ms
            )
        }
        return TransportHealthStatus(
            transport: .natsAgentBus,
            healthy: false,
            statusLabel: "Offline",
            detail: "agent-bus installed at \(bin.path) (service offline or timed out)",
            latencyMs: ms
        )
    }

    public func askMesh(query: FederatedQueryRequest) async throws -> [SynapseEnvelope] {
        let pulled = try await pull(since: nil)
        return Array(pulled.envelopes.prefix(query.maxResults))
    }
}

// MARK: - 3. Direct P2P / Tailscale Transport (`Network.framework` Bonjour + AEAD Framing)

public final class DirectP2PTransport: SynapseTransportProtocol, @unchecked Sendable {
    public static let bonjourServiceType = "_ferromemories._tcp"

    public let kind: SynapseTransportKind = .directP2P
    private let identity: NodeIdentity
    private let lock = NSLock()
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var receivedEnvelopes: [SynapseEnvelope] = []
    private var peers: [TrustedPeer]
    private let queue = DispatchQueue(label: "ai.helms.ferromemories.p2p", qos: .userInitiated)

    public init(identity: NodeIdentity, peers: [TrustedPeer] = []) {
        self.identity = identity
        self.peers = peers
    }

    public var listeningPort: UInt16? {
        lock.lock()
        defer { lock.unlock() }
        return listener?.port?.rawValue
    }

    public func addPeer(_ peer: TrustedPeer) {
        lock.lock()
        peers.removeAll { $0.id == peer.id }
        peers.append(peer)
        lock.unlock()
    }

    public func startListener(port: NWEndpoint.Port = .any) throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let l = try NWListener(using: params, on: port)
        l.service = NWListener.Service(
            name: "ferro-\(identity.shortFingerprint.prefix(8))",
            type: Self.bonjourServiceType
        )
        l.newConnectionHandler = { [weak self] conn in
            self?.handleIncoming(conn)
        }
        l.start(queue: queue)
        lock.lock()
        self.listener = l
        lock.unlock()
    }

    public func stopListener() {
        lock.lock()
        let l = listener
        listener = nil
        lock.unlock()
        l?.cancel()
    }

    public func startBrowser(onDiscovered: @escaping @Sendable (String) -> Void) {
        let params = NWParameters.tcp
        let descriptor = NWBrowser.Descriptor.bonjour(type: Self.bonjourServiceType, domain: nil)
        let b = NWBrowser(for: descriptor, using: params)
        b.browseResultsChangedHandler = { results, _ in
            for r in results {
                onDiscovered(String(describing: r.endpoint))
            }
        }
        b.start(queue: queue)
        lock.lock()
        self.browser = b
        lock.unlock()
    }

    public func stopBrowser() {
        lock.lock()
        let b = browser
        browser = nil
        lock.unlock()
        b?.cancel()
    }

    /// Encodes a 4-byte big-endian length prefix + JSON body frame.
    public static func encodeFrame(_ data: Data) -> Data {
        var len = UInt32(data.count).bigEndian
        var frame = Data(bytes: &len, count: 4)
        frame.append(data)
        return frame
    }

    private func handleIncoming(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] lenData, _, _, error in
            guard let self, error == nil, let lenData, lenData.count == 4 else {
                conn.cancel()
                return
            }
            let length = lenData.withUnsafeBytes { $0.load(as: UInt32.self).bigEndian }
            guard length > 0 && length <= 1_048_576 else {
                conn.cancel()
                return
            }
            conn.receive(minimumIncompleteLength: Int(length), maximumLength: Int(length)) { [weak self] body, _, _, err in
                defer { conn.cancel() }
                guard let self, err == nil, let body,
                      let sealedEnv = try? JSONDecoder().decode(SynapseEnvelope.self, from: body) else { return }
                let authorizedKeys = self.lock.withLock { self.peers.compactMap { try? $0.signingPublicKey() } }
                if let opened = try? SynapseAirlock.openSealedEnvelope(sealedEnv, recipientAgreementKey: self.identity.agreementKey),
                   authorizedKeys.isEmpty || authorizedKeys.contains(where: { SynapseAirlock.verifyEnvelope(opened, publicKey: $0) }) {
                    self.lock.lock()
                    self.receivedEnvelopes.append(opened)
                    self.lock.unlock()
                }
            }
        }
    }

    private func sendSealed(_ frameData: Data, toHost host: String, port: UInt16) async throws {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw TransportError.networkFailure("Invalid port \(port)")
        }
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: nwPort)
        let conn = NWConnection(to: endpoint, using: .tcp)
        defer { conn.cancel() }

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let resumed = NSLockBox(false)
            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    conn.send(content: Self.encodeFrame(frameData), completion: .contentProcessed { err in
                        if !resumed.get() {
                            resumed.set(true)
                            if let err { cont.resume(throwing: err) } else { cont.resume() }
                        }
                    })
                case .failed(let err):
                    if !resumed.get() {
                        resumed.set(true)
                        cont.resume(throwing: err)
                    }
                default:
                    break
                }
            }
            conn.start(queue: self.queue)
        }
    }

    public func publish(_ envelope: SynapseEnvelope) async throws -> TransportPublishResult {
        try validateOutboundEnvelope(envelope)
        let activePeers = lock.withLock { peers.filter { $0.endpoint != nil } }
        var sentCount = 0
        for peer in activePeers {
            guard let ep = peer.endpoint else { continue }
            let parts = ep.split(separator: ":")
            guard parts.count == 2, let port = UInt16(parts[1]),
                  let peerAgree = try? peer.agreementPublicKey() else { continue }
            let sealed = try SynapseAirlock.sealEnvelopeForPeer(
                envelope,
                recipientAgreementPublicKey: peerAgree,
                recipientFingerprint: peer.shortFingerprint
            )
            let data = try JSONEncoder().encode(sealed)
            if (try? await sendSealed(data, toHost: String(parts[0]), port: port)) != nil {
                sentCount += 1
            }
        }
        return TransportPublishResult(
            transport: .directP2P,
            envelopeHash: envelope.envelopeHash,
            remoteSynced: sentCount > 0,
            reference: "p2p:\(sentCount)-peers",
            detail: sentCount > 0
                ? "Delivered X25519/ChaChaPoly frame to \(sentCount) peer(s)"
                : "No reachable LAN/Tailscale peer endpoints configured"
        )
    }

    public func pull(since cursor: String?) async throws -> TransportPullResult {
        let envs = lock.withLock { receivedEnvelopes }
        return TransportPullResult(
            transport: .directP2P,
            envelopes: envs,
            rejectedCount: 0,
            nextCursor: cursor
        )
    }

    public func healthCheck() async -> TransportHealthStatus {
        let (listening, portVal, peerCount) = lock.withLock { (listener != nil, listener?.port?.rawValue, peers.count) }
        return TransportHealthStatus(
            transport: .directP2P,
            healthy: listening || peerCount > 0,
            statusLabel: listening ? "Listening" : "\(peerCount) peers",
            detail: listening
                ? "Bonjour \(Self.bonjourServiceType) on port \(portVal ?? 0) · \(peerCount) trusted peer(s)"
                : "Idle · \(peerCount) trusted peer(s) registered",
            latencyMs: 0.2
        )
    }

    public func askMesh(query: FederatedQueryRequest) async throws -> [SynapseEnvelope] {
        let pulled = try await pull(since: nil)
        return Array(pulled.envelopes.prefix(query.maxResults))
    }
}

// MARK: - 4. BYO E2EE Cloud Sync Transport (Local/iCloud Folder, WebDAV, S3/R2 SigV4)

public struct MerkleSyncPack: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let channel: String
    public let merkleRootBlake3: String
    public let envelopeCount: Int
    public let sealedPayload: SealedPayload
    public let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case channel
        case schemaVersion = "schema_version"
        case merkleRootBlake3 = "merkle_root_blake3"
        case envelopeCount = "envelope_count"
        case sealedPayload = "sealed_payload"
        case createdAt = "created_at"
    }
}

public enum CloudSyncBackend: Sendable {
    case localFolder(URL)
    case webDAV(baseURL: URL, username: String, passwordAccount: String)
    case s3Compatible(
        endpoint: URL,
        bucket: String,
        region: String,
        accessKeyAccount: String,
        secretKeyAccount: String,
        prefix: String
    )
}

/// Real AWS Signature Version 4 (HMAC-SHA256) request signer for S3 / Cloudflare R2.
public enum AWSV4Signer {
    public static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func hmacSHA256(key: SymmetricKey, data: String) -> Data {
        let mac = HMAC<SHA256>.authenticationCode(for: Data(data.utf8), using: key)
        return Data(mac)
    }

    public static func sign(
        request: inout URLRequest,
        body: Data,
        accessKey: String,
        secretKey: String,
        region: String,
        service: String = "s3",
        date: Date = Date()
    ) {
        let amzFmt = DateFormatter()
        amzFmt.locale = Locale(identifier: "en_US_POSIX")
        amzFmt.timeZone = TimeZone(secondsFromGMT: 0)
        amzFmt.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let amzDate = amzFmt.string(from: date)
        let dateStamp = String(amzDate.prefix(8))

        let payloadHash = sha256Hex(body)
        let host = request.url?.host ?? ""
        let path = request.url?.path.isEmpty == false ? request.url!.path : "/"
        let query = request.url?.query ?? ""

        request.setValue(host, forHTTPHeaderField: "Host")
        request.setValue(amzDate, forHTTPHeaderField: "x-amz-date")
        request.setValue(payloadHash, forHTTPHeaderField: "x-amz-content-sha256")

        let canonicalHeaders = "host:\(host)\nx-amz-content-sha256:\(payloadHash)\nx-amz-date:\(amzDate)\n"
        let signedHeaders = "host;x-amz-content-sha256;x-amz-date"
        let method = request.httpMethod ?? "GET"
        let canonicalRequest = [method, path, query, canonicalHeaders, signedHeaders, payloadHash].joined(separator: "\n")

        let scope = "\(dateStamp)/\(region)/\(service)/aws4_request"
        let stringToSign = ["AWS4-HMAC-SHA256", amzDate, scope, sha256Hex(Data(canonicalRequest.utf8))].joined(separator: "\n")

        let kDate = hmacSHA256(key: SymmetricKey(data: Data("AWS4\(secretKey)".utf8)), data: dateStamp)
        let kRegion = hmacSHA256(key: SymmetricKey(data: kDate), data: region)
        let kService = hmacSHA256(key: SymmetricKey(data: kRegion), data: service)
        let kSigning = hmacSHA256(key: SymmetricKey(data: kService), data: "aws4_request")
        let signature = hmacSHA256(key: SymmetricKey(data: kSigning), data: stringToSign)
            .map { String(format: "%02x", $0) }.joined()

        let auth = "AWS4-HMAC-SHA256 Credential=\(accessKey)/\(scope), SignedHeaders=\(signedHeaders), Signature=\(signature)"
        request.setValue(auth, forHTTPHeaderField: "Authorization")
    }
}

public struct ByoCloudSyncTransport: SynapseTransportProtocol {
    public let kind: SynapseTransportKind = .byoCloud
    public let backend: CloudSyncBackend
    public let channel: String
    public let channelKey: SymmetricKey
    private let secretStore: SecretStoreProtocol
    private let session: URLSession
    private let trustedAuthorKeys: [Curve25519.Signing.PublicKey]

    public init(
        backend: CloudSyncBackend,
        channel: String,
        channelKey: SymmetricKey,
        secretStore: SecretStoreProtocol = KeychainSecretStore(),
        session: URLSession = .shared,
        trustedAuthorKeys: [Curve25519.Signing.PublicKey] = []
    ) {
        self.backend = backend
        self.channel = channel
        self.channelKey = channelKey
        self.secretStore = secretStore
        self.session = session
        self.trustedAuthorKeys = trustedAuthorKeys
    }

    private var packFilename: String {
        let safe = channel.lowercased().map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "-" }
        return "ferro-pack-\(String(safe)).json"
    }

    public static func computeMerkleRoot(hashes: [String]) -> String {
        guard !hashes.isEmpty else { return Blake3Hasher.taggedDigest("") }
        var level = hashes.sorted().map { Blake3Hasher.hash(Data($0.utf8)) }
        while level.count > 1 {
            var next: [Data] = []
            var i = 0
            while i < level.count {
                let left = level[i]
                let right = (i + 1 < level.count) ? level[i + 1] : left
                var combined = Data()
                combined.append(left)
                combined.append(right)
                next.append(Blake3Hasher.hash(combined))
                i += 2
            }
            level = next
        }
        return "blake3:\(SynapseHex.encode(level[0]))"
    }

    public func publish(_ envelope: SynapseEnvelope) async throws -> TransportPublishResult {
        try validateOutboundEnvelope(envelope)
        var existing = (try? await pull(since: nil))?.envelopes ?? []
        existing.removeAll { $0.envelopeHash == envelope.envelopeHash }
        existing.append(envelope)

        let root = Self.computeMerkleRoot(hashes: existing.map(\.envelopeHash))
        let plainData = try JSONEncoder().encode(existing)
        let sealed = try SynapseAEAD.sealForChannel(plaintext: plainData, channelKey: channelKey, channel: channel)
        let pack = MerkleSyncPack(
            schemaVersion: 1,
            channel: channel,
            merkleRootBlake3: root,
            envelopeCount: existing.count,
            sealedPayload: sealed,
            createdAt: Date()
        )
        let packData = try JSONEncoder().encode(pack)

        switch backend {
        case .localFolder(let dirURL):
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            let dest = dirURL.appendingPathComponent(packFilename)
            try packData.write(to: dest, options: .atomic)
            return TransportPublishResult(
                transport: .byoCloud,
                envelopeHash: envelope.envelopeHash,
                remoteSynced: true,
                reference: dest.path,
                detail: "Encrypted Merkle pack written (\(existing.count) envelope(s), root \(root.prefix(16)))"
            )

        case .webDAV(let baseURL, let username, let passwordAccount):
            guard let pass = secretStore.getSecret(account: passwordAccount) else {
                throw TransportError.missingCredential(passwordAccount)
            }
            var req = URLRequest(url: baseURL.appendingPathComponent(packFilename))
            req.httpMethod = "PUT"
            let basic = Data("\(username):\(pass)".utf8).base64EncodedString()
            req.setValue("Basic \(basic)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = packData
            let (_, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
                throw TransportError.networkFailure("WebDAV PUT failed with HTTP \(code)")
            }
            return TransportPublishResult(
                transport: .byoCloud,
                envelopeHash: envelope.envelopeHash,
                remoteSynced: true,
                reference: req.url?.absoluteString ?? packFilename,
                detail: "Uploaded encrypted Merkle pack via WebDAV (\(http.statusCode))"
            )

        case .s3Compatible(let endpoint, let bucket, let region, let accessAcct, let secretAcct, let prefix):
            guard let ak = secretStore.getSecret(account: accessAcct) else {
                throw TransportError.missingCredential(accessAcct)
            }
            guard let sk = secretStore.getSecret(account: secretAcct) else {
                throw TransportError.missingCredential(secretAcct)
            }
            let keyPath = prefix.isEmpty ? "\(bucket)/\(packFilename)" : "\(bucket)/\(prefix)/\(packFilename)"
            var req = URLRequest(url: endpoint.appendingPathComponent(keyPath))
            req.httpMethod = "PUT"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = packData
            AWSV4Signer.sign(request: &req, body: packData, accessKey: ak, secretKey: sk, region: region)
            let (_, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
                throw TransportError.networkFailure("S3/R2 PUT failed with HTTP \(code)")
            }
            return TransportPublishResult(
                transport: .byoCloud,
                envelopeHash: envelope.envelopeHash,
                remoteSynced: true,
                reference: "s3://\(keyPath)",
                detail: "Uploaded encrypted Merkle pack with SigV4 (\(http.statusCode))"
            )
        }
    }

    public func pull(since cursor: String?) async throws -> TransportPullResult {
        let packData: Data?
        switch backend {
        case .localFolder(let dirURL):
            let src = dirURL.appendingPathComponent(packFilename)
            packData = FileManager.default.fileExists(atPath: src.path) ? try Data(contentsOf: src) : nil

        case .webDAV(let baseURL, let username, let passwordAccount):
            guard let pass = secretStore.getSecret(account: passwordAccount) else {
                throw TransportError.missingCredential(passwordAccount)
            }
            var req = URLRequest(url: baseURL.appendingPathComponent(packFilename))
            req.httpMethod = "GET"
            let basic = Data("\(username):\(pass)".utf8).base64EncodedString()
            req.setValue("Basic \(basic)", forHTTPHeaderField: "Authorization")
            let (data, resp) = try await session.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode == 404 {
                packData = nil
            } else if let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                packData = data
            } else {
                let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
                throw TransportError.networkFailure("WebDAV GET failed with HTTP \(code)")
            }

        case .s3Compatible(let endpoint, let bucket, let region, let accessAcct, let secretAcct, let prefix):
            guard let ak = secretStore.getSecret(account: accessAcct) else {
                throw TransportError.missingCredential(accessAcct)
            }
            guard let sk = secretStore.getSecret(account: secretAcct) else {
                throw TransportError.missingCredential(secretAcct)
            }
            let keyPath = prefix.isEmpty ? "\(bucket)/\(packFilename)" : "\(bucket)/\(prefix)/\(packFilename)"
            var req = URLRequest(url: endpoint.appendingPathComponent(keyPath))
            req.httpMethod = "GET"
            AWSV4Signer.sign(request: &req, body: Data(), accessKey: ak, secretKey: sk, region: region)
            let (data, resp) = try await session.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode == 404 {
                packData = nil
            } else if let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                packData = data
            } else {
                let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
                throw TransportError.networkFailure("S3/R2 GET failed with HTTP \(code)")
            }
        }

        guard let rawPack = packData else {
            return TransportPullResult(transport: .byoCloud, envelopes: [], rejectedCount: 0, nextCursor: cursor)
        }
        let pack = try JSONDecoder().decode(MerkleSyncPack.self, from: rawPack)
        if let cursor, cursor == pack.merkleRootBlake3 {
            return TransportPullResult(transport: .byoCloud, envelopes: [], rejectedCount: 0, nextCursor: pack.merkleRootBlake3)
        }

        let plainData = try SynapseAEAD.openForChannel(sealed: pack.sealedPayload, channelKey: channelKey, channel: channel)
        let envs = try JSONDecoder().decode([SynapseEnvelope].self, from: plainData)
        let recomputed = Self.computeMerkleRoot(hashes: envs.map(\.envelopeHash))
        guard recomputed == pack.merkleRootBlake3 else {
            throw TransportError.merkleMismatch(expected: pack.merkleRootBlake3, actual: recomputed)
        }

        var accepted: [SynapseEnvelope] = []
        var rejected = 0
        for env in envs {
            let valid = trustedAuthorKeys.isEmpty
                ? SynapseAirlock.verifyEnvelope(env)
                : trustedAuthorKeys.contains { SynapseAirlock.verifyEnvelope(env, publicKey: $0) }
            if valid { accepted.append(env) } else { rejected += 1 }
        }
        return TransportPullResult(
            transport: .byoCloud,
            envelopes: accepted,
            rejectedCount: rejected,
            nextCursor: pack.merkleRootBlake3
        )
    }

    public func healthCheck() async -> TransportHealthStatus {
        switch backend {
        case .localFolder(let dirURL):
            let exists = FileManager.default.fileExists(atPath: dirURL.path)
            return TransportHealthStatus(
                transport: .byoCloud,
                healthy: true,
                statusLabel: exists ? "Ready" : "Will Create",
                detail: "E2EE Merkle sync folder: \(dirURL.path)",
                latencyMs: 0.1
            )
        case .webDAV(let baseURL, _, let pwAcct):
            let hasKey = secretStore.getSecret(account: pwAcct) != nil
            return TransportHealthStatus(
                transport: .byoCloud,
                healthy: hasKey,
                statusLabel: hasKey ? "Ready" : "Needs Key",
                detail: "WebDAV \(baseURL.absoluteString)",
                latencyMs: 0.1
            )
        case .s3Compatible(let ep, let bucket, _, let akAcct, let skAcct, _):
            let ok = secretStore.getSecret(account: akAcct) != nil && secretStore.getSecret(account: skAcct) != nil
            return TransportHealthStatus(
                transport: .byoCloud,
                healthy: ok,
                statusLabel: ok ? "Ready" : "Needs Keys",
                detail: "S3/R2 bucket \(bucket) @ \(ep.host ?? ep.absoluteString)",
                latencyMs: 0.1
            )
        }
    }

    public func askMesh(query: FederatedQueryRequest) async throws -> [SynapseEnvelope] {
        let pulled = try await pull(since: nil)
        return Array(pulled.envelopes.prefix(query.maxResults))
    }
}

// MARK: - 5. Federated "Ask the Mesh" Transport

public struct FederatedAskTransport: SynapseTransportProtocol {
    public let kind: SynapseTransportKind = .federatedAsk
    public let identity: NodeIdentity
    public let peers: [TrustedPeer]
    public let embedder: EmbedderProvider
    private let session: URLSession

    public init(
        identity: NodeIdentity,
        peers: [TrustedPeer],
        embedder: EmbedderProvider = Tier0SparseEmbedder(),
        session: URLSession = LocalRuntimeEmbedder.shortTimeoutSession(timeout: 3.0)
    ) {
        self.identity = identity
        self.peers = peers
        self.embedder = embedder
        self.session = session
    }

    public func publish(_ envelope: SynapseEnvelope) async throws -> TransportPublishResult {
        try validateOutboundEnvelope(envelope)
        return TransportPublishResult(
            transport: .federatedAsk,
            envelopeHash: envelope.envelopeHash,
            remoteSynced: false,
            reference: "query-only",
            detail: "FederatedAsk is a live query transport; use Git/NATS/P2P/Cloud to publish."
        )
    }

    public func pull(since cursor: String?) async throws -> TransportPullResult {
        TransportPullResult(transport: .federatedAsk, envelopes: [], rejectedCount: 0, nextCursor: cursor)
    }

    public func healthCheck() async -> TransportHealthStatus {
        let ring2Peers = peers.filter { $0.allowedRings.contains(2) && $0.endpoint != nil }
        return TransportHealthStatus(
            transport: .federatedAsk,
            healthy: !ring2Peers.isEmpty,
            statusLabel: ring2Peers.isEmpty ? "Opt-in" : "\(ring2Peers.count) peer(s)",
            detail: ring2Peers.isEmpty
                ? "Pair a Ring 2 peer with an endpoint to enable Federated Ask"
                : "Ready to query \(ring2Peers.count) authorized Ring 2 peer(s)",
            latencyMs: 0.1
        )
    }

    /// Queries authorized Ring 2 peers, strictly verifies Ed25519 signatures, and re-embeds locally.
    public func askMeshVerified(query: FederatedQueryRequest) async throws -> [FederatedAnswerCard] {
        let signedQuery = try query.signed(with: identity)
        let bodyData = try JSONEncoder().encode(signedQuery)
        let eligiblePeers = peers.filter { $0.allowedRings.contains(2) && $0.endpoint != nil }

        var cards: [FederatedAnswerCard] = []
        for peer in eligiblePeers {
            guard let rawEP = peer.endpoint,
                  let peerURL = URL(string: rawEP.hasPrefix("http") ? rawEP : "https://\(rawEP)")?
                    .appendingPathComponent("ferro/ask"),
                  let peerPubKey = try? peer.signingPublicKey() else { continue }

            var req = URLRequest(url: peerURL)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = bodyData

            guard let (data, resp) = try? await session.data(for: req),
                  let http = resp as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let envelopes = try? JSONDecoder().decode([SynapseEnvelope].self, from: data) else {
                continue
            }

            for env in envelopes where env.ring >= 2 && env.vectorBytesOmitted {
                guard SynapseAirlock.verifyEnvelope(env, publicKey: peerPubKey) else { continue }
                let emb = try await embedder.embed(text: "\(env.title) \(env.generalizedPath)")
                cards.append(FederatedAnswerCard(envelope: env, embedding: emb, verifiedByPeerId: peer.id))
            }
        }
        return Array(cards.prefix(query.maxResults))
    }

    public func askMesh(query: FederatedQueryRequest) async throws -> [SynapseEnvelope] {
        try await askMeshVerified(query: query).map(\.envelope)
    }
}
