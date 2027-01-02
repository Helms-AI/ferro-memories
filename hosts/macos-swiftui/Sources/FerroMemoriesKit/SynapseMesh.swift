import CryptoKit
import Foundation

// MARK: - Collective Brain Synapse Protocol (@ferro/synapse-transport@1)

public enum SynapseTransportKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case gitRef = "git-ref"
    case natsAgentBus = "nats-agent-bus"
    case directP2P = "direct-p2p"
    case byoCloud = "byo-e2ee-cloud"
    case federatedAsk = "federated-ask"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gitRef: return "1. Git-Native Synapse"
        case .natsAgentBus: return "2. NATS / agent-bus Relay"
        case .directP2P: return "3. Direct P2P / Tailscale"
        case .byoCloud: return "4. BYO E2EE Cloud Sync"
        case .federatedAsk: return "5. Federated \"Ask the Mesh\""
        }
    }

    public var detail: String {
        switch self {
        case .gitRef: return "Orphan ref refs/ferro/memories (zero infra, inherits repo auth)"
        case .natsAgentBus: return "Blind E2EE real-time push over NATS JetStream / agent-bus"
        case .directP2P: return "X25519 + ChaCha20-Poly1305 LAN (Bonjour) & Tailscale mesh"
        case .byoCloud: return "Encrypted Merkle packs on S3 / R2 / iCloud / Drive / WebDAV"
        case .federatedAsk: return "Live query over authorized Ring 2 peers returning signed cards"
        }
    }

    public var defaultStatus: String {
        switch self {
        case .gitRef: return "Ready"
        case .natsAgentBus: return "Ready"
        case .directP2P: return "LAN"
        case .byoCloud: return "Configure"
        case .federatedAsk: return "Opt-in"
        }
    }
}

public enum CausalEdgeKind: String, Codable, Sendable, CaseIterable {
    case corroborates = "corroborates"
    case supersedes = "supersedes"
    case disputes = "disputes"
    case derivedFrom = "derived_from"
}

public struct SynapseEnvelope: Codable, Sendable, Equatable, Identifiable {
    public var id: String { atomHash }
    public let schemaVersion: Int
    public let contractId: String
    public let atomId: String
    public let atomHash: String
    public let envelopeHash: String
    public let title: String
    public let ring: Int
    public let channel: String
    public let validAsOfCommit: String
    public let generalizedPath: String
    public let airlockMode: String
    public var approved: Bool
    public let vectorBytesOmitted: Bool
    public let authorPubkey: String
    public let parentHashes: [String]
    public let causalEdge: CausalEdgeKind
    public let signatureHex: String
    public let payloadJson: String
    public let sealedPayload: SealedPayload?
    public let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case title, ring, channel, approved
        case schemaVersion = "schema_version"
        case contractId = "contract_id"
        case atomId = "atom_id"
        case atomHash = "atom_hash"
        case envelopeHash = "envelope_hash"
        case validAsOfCommit = "valid_as_of_commit"
        case generalizedPath = "generalized_path"
        case airlockMode = "airlock_mode"
        case vectorBytesOmitted = "vector_bytes_omitted"
        case authorPubkey = "author_pubkey"
        case parentHashes = "parent_hashes"
        case causalEdge = "causal_edge"
        case signatureHex = "signature_hex"
        case payloadJson = "payload_json"
        case sealedPayload = "sealed_payload"
        case createdAt = "created_at"
    }

    public init(
        schemaVersion: Int = 1,
        contractId: String = FerroMemoriesConstants.synapseContractId,
        atomId: String,
        atomHash: String,
        envelopeHash: String = "",
        title: String,
        ring: Int,
        channel: String,
        validAsOfCommit: String,
        generalizedPath: String,
        airlockMode: String,
        approved: Bool,
        vectorBytesOmitted: Bool = true,
        authorPubkey: String = "",
        parentHashes: [String] = [],
        causalEdge: CausalEdgeKind = .corroborates,
        signatureHex: String,
        payloadJson: String,
        sealedPayload: SealedPayload? = nil,
        createdAt: Date = Date()
    ) {
        self.schemaVersion = schemaVersion
        self.contractId = contractId
        self.atomId = atomId
        self.atomHash = atomHash
        self.envelopeHash = envelopeHash.isEmpty
            ? SynapseAirlock.computeEnvelopeHash(
                atomHash: atomHash,
                channel: channel,
                ring: ring,
                authorPubkey: authorPubkey,
                parentHashes: parentHashes,
                causalEdge: causalEdge,
                payloadJson: payloadJson
            )
            : envelopeHash
        self.title = title
        self.ring = ring
        self.channel = channel
        self.validAsOfCommit = validAsOfCommit
        self.generalizedPath = generalizedPath
        self.airlockMode = airlockMode
        self.approved = approved
        self.vectorBytesOmitted = vectorBytesOmitted
        self.authorPubkey = authorPubkey
        self.parentHashes = parentHashes
        self.causalEdge = causalEdge
        self.signatureHex = signatureHex
        self.payloadJson = payloadJson
        self.sealedPayload = sealedPayload
        self.createdAt = createdAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.contractId = try c.decodeIfPresent(String.self, forKey: .contractId) ?? FerroMemoriesConstants.synapseContractId
        self.atomId = try c.decode(String.self, forKey: .atomId)
        self.atomHash = try c.decode(String.self, forKey: .atomHash)
        self.title = try c.decode(String.self, forKey: .title)
        self.ring = try c.decode(Int.self, forKey: .ring)
        self.channel = try c.decode(String.self, forKey: .channel)
        self.validAsOfCommit = try c.decode(String.self, forKey: .validAsOfCommit)
        self.generalizedPath = try c.decode(String.self, forKey: .generalizedPath)
        self.airlockMode = try c.decode(String.self, forKey: .airlockMode)
        self.approved = try c.decodeIfPresent(Bool.self, forKey: .approved) ?? false
        self.vectorBytesOmitted = try c.decodeIfPresent(Bool.self, forKey: .vectorBytesOmitted) ?? true
        self.authorPubkey = try c.decodeIfPresent(String.self, forKey: .authorPubkey) ?? ""
        self.parentHashes = try c.decodeIfPresent([String].self, forKey: .parentHashes) ?? []
        self.causalEdge = try c.decodeIfPresent(CausalEdgeKind.self, forKey: .causalEdge) ?? .corroborates
        self.signatureHex = try c.decode(String.self, forKey: .signatureHex)
        self.payloadJson = try c.decode(String.self, forKey: .payloadJson)
        self.sealedPayload = try c.decodeIfPresent(SealedPayload.self, forKey: .sealedPayload)
        self.createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date(timeIntervalSince1970: 0)
        self.envelopeHash = try c.decodeIfPresent(String.self, forKey: .envelopeHash) ?? SynapseAirlock.computeEnvelopeHash(
            atomHash: self.atomHash,
            channel: self.channel,
            ring: self.ring,
            authorPubkey: self.authorPubkey,
            parentHashes: self.parentHashes,
            causalEdge: self.causalEdge,
            payloadJson: self.payloadJson
        )
    }

    /// Canonical signed payload bytes (`payload_json` UTF-8) used for Ed25519 signing and verification.
    public var signedPayloadData: Data {
        Data(payloadJson.utf8)
    }
}

/// The words that the people who receive a copy can read.
public struct SharedContent: Sendable, Equatable {
    public let kind: String
    public let title: String
    public let summary: String
    public let citedPath: String
}

public extension SynapseEnvelope {
    /// Read from the signed record itself, so a review shows exactly what is sent. Nil when the record can't be read.
    var content: SharedContent? {
        guard let record = try? JSONDecoder().decode(WirePayloadRecord.self, from: Data(payloadJson.utf8)) else { return nil }
        return SharedContent(kind: record.kind, title: record.title, summary: record.summary, citedPath: record.citedPath)
    }
}

private struct WirePayloadRecord: Codable {
    let id: String
    let kind: String
    let title: String
    let summary: String
    let citedPath: String
    let validAsOfCommit: String
    let ring: Int
    let channel: String
    let parentHashes: [String]
    let causalEdge: String
    let authorPubkey: String
    let vectorBytesOmitted: Bool

    enum CodingKeys: String, CodingKey {
        case id, kind, title, summary, ring, channel
        case citedPath = "cited_path"
        case validAsOfCommit = "valid_as_of_commit"
        case parentHashes = "parent_hashes"
        case causalEdge = "causal_edge"
        case authorPubkey = "author_pubkey"
        case vectorBytesOmitted = "vector_bytes_omitted"
    }
}

/// 3-Gate Outbound Airlock + True BLAKE3 Merkle-DAG + Full 64-byte Ed25519 signing + X25519/ChaChaPoly E2EE.
public enum SynapseAirlock {
    public static func computeEnvelopeHash(
        atomHash: String,
        channel: String,
        ring: Int,
        authorPubkey: String,
        parentHashes: [String],
        causalEdge: CausalEdgeKind,
        payloadJson: String
    ) -> String {
        let parents = parentHashes.sorted().joined(separator: ",")
        let canonical = "\(atomHash)|\(channel)|\(ring)|\(authorPubkey)|\(parents)|\(causalEdge.rawValue)|\(payloadJson)"
        return Blake3Hasher.taggedDigest(canonical)
    }

    public static func computeAtomDigest(atom: MemoryAtom) -> String {
        Blake3Hasher.taggedDigest("\(atom.kind.rawValue)|\(atom.title)|\(atom.summary)|\(atom.validAsOfCommit)")
    }

    public static func prepareEnvelope(
        atom: MemoryAtom,
        channel: String,
        signingKey: Curve25519.Signing.PrivateKey? = nil
    ) throws -> SynapseEnvelope {
        try prepareEnvelope(
            atom: atom,
            channel: channel,
            signingKey: signingKey,
            parentHashes: [],
            causalEdge: .corroborates,
            secretStore: nil
        )
    }

    public static func prepareEnvelope(
        atom: MemoryAtom,
        channel: String,
        signingKey: Curve25519.Signing.PrivateKey? = nil,
        parentHashes: [String],
        causalEdge: CausalEdgeKind = .corroborates,
        secretStore: SecretStoreProtocol? = nil
    ) throws -> SynapseEnvelope {
        // Hard Ring-0 Sovereignty Gate
        guard atom.ring != .ring0Subconscious else {
            throw GuardedPipelineError.ringViolation(atom.id)
        }
        // Hard Isolated-Vault Boundary Gate
        guard !MemoryRouter.isIsolatedVault(atom.vaultId) else {
            throw GuardedPipelineError.isolatedVaultEgress(atom.vaultId)
        }

        // Gate 1: Fail-Closed RedactorChain
        let rTitle = RedactorChain.shared.redact(atom.title).text
        let rSummary = RedactorChain.shared.redact(atom.summary).text
        let rBody = RedactorChain.shared.redact(atom.body).text
        if RedactorChain.shared.containsSecret(rTitle)
            || RedactorChain.shared.containsSecret(rSummary)
            || RedactorChain.shared.containsSecret(rBody) {
            throw GuardedPipelineError.secretBlockedOnWire(atom.id)
        }

        // Gate 2: Path & Username Generalizer
        let rawPath = atom.citedPaths.first ?? ""
        let genPath = RedactorChain.shared.generalizePath(rawPath, repoSlug: atom.repoSlug)
        let genTitle = RedactorChain.shared.generalizeText(rTitle, repoSlug: atom.repoSlug)
        let genSummary = RedactorChain.shared.generalizeText(rSummary, repoSlug: atom.repoSlug)

        // Resolve full persistent Ed25519 key (never truncated)
        let resolvedKey: Curve25519.Signing.PrivateKey
        if let provided = signingKey {
            resolvedKey = provided
        } else if let store = secretStore, let loaded = try? NodeIdentity.loadOrCreate(secretStore: store) {
            resolvedKey = loaded.signingKey
        } else if let loaded = try? NodeIdentity.loadOrCreate() {
            resolvedKey = loaded.signingKey
        } else {
            resolvedKey = Curve25519.Signing.PrivateKey()
        }

        let authorPubHex = SynapseHex.encode(resolvedKey.publicKey.rawRepresentation)
        let wireRecord = WirePayloadRecord(
            id: atom.id,
            kind: atom.kind.rawValue,
            title: genTitle,
            summary: genSummary,
            citedPath: genPath,
            validAsOfCommit: atom.validAsOfCommit,
            ring: atom.ring.rawValue,
            channel: channel,
            parentHashes: parentHashes.sorted(),
            causalEdge: causalEdge.rawValue,
            authorPubkey: authorPubHex,
            vectorBytesOmitted: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let wireData = try encoder.encode(wireRecord)
        let wireString = String(data: wireData, encoding: .utf8) ?? "{}"

        // Gate 3: Full 64-byte Ed25519 signature + true BLAKE3 Merkle-DAG digest
        let sigFull = try NodeIdentity.sign(wireData, with: resolvedKey)
        let atomBlake3 = computeAtomDigest(atom: atom)
        let envHash = computeEnvelopeHash(
            atomHash: atomBlake3,
            channel: channel,
            ring: atom.ring.rawValue,
            authorPubkey: authorPubHex,
            parentHashes: parentHashes.sorted(),
            causalEdge: causalEdge,
            payloadJson: wireString
        )

        return SynapseEnvelope(
            schemaVersion: 1,
            contractId: FerroMemoriesConstants.synapseContractId,
            atomId: atom.id,
            atomHash: atomBlake3,
            envelopeHash: envHash,
            title: genTitle,
            ring: atom.ring.rawValue,
            channel: channel,
            validAsOfCommit: atom.validAsOfCommit,
            generalizedPath: genPath,
            airlockMode: AirlockMode.dailyReview.rawValue,
            approved: false,
            vectorBytesOmitted: true,
            authorPubkey: authorPubHex,
            parentHashes: parentHashes.sorted(),
            causalEdge: causalEdge,
            signatureHex: sigFull,
            payloadJson: wireString,
            sealedPayload: nil,
            createdAt: Date()
        )
    }

    /// Strict fail-closed verification of ring sovereignty, vector omission, BLAKE3 Merkle hash, secret absence, and full 64-byte Ed25519 signature.
    public static func verifyEnvelope(
        _ envelope: SynapseEnvelope,
        publicKey: Curve25519.Signing.PublicKey? = nil
    ) -> Bool {
        guard envelope.ring >= 1 && envelope.ring <= 3 else { return false }
        guard envelope.vectorBytesOmitted else { return false }
        guard !envelope.payloadJson.isEmpty else { return false }
        guard !RedactorChain.shared.containsSecret(envelope.payloadJson) else { return false }
        guard !RedactorChain.shared.containsSecret(envelope.title) else { return false }

        // Check Merkle-DAG envelope hash integrity
        let expectedHash = computeEnvelopeHash(
            atomHash: envelope.atomHash,
            channel: envelope.channel,
            ring: envelope.ring,
            authorPubkey: envelope.authorPubkey,
            parentHashes: envelope.parentHashes,
            causalEdge: envelope.causalEdge,
            payloadJson: envelope.payloadJson
        )
        guard envelope.envelopeHash == expectedHash else { return false }

        // Resolve author public key (explicit parameter must match authorPubkey if present)
        let keyToVerify: Curve25519.Signing.PublicKey
        if let explicit = publicKey {
            if !envelope.authorPubkey.isEmpty && SynapseHex.encode(explicit.rawRepresentation) != envelope.authorPubkey {
                return false
            }
            keyToVerify = explicit
        } else {
            guard !envelope.authorPubkey.isEmpty,
                  let decoded = try? NodeIdentity.signingPublicKey(fromHex: envelope.authorPubkey) else {
                return false
            }
            keyToVerify = decoded
        }

        // Verify signed payload fields match envelope header metadata (prevent header tampering)
        guard let wireData = envelope.payloadJson.data(using: .utf8),
              let wire = try? JSONDecoder().decode(WirePayloadRecord.self, from: wireData) else {
            return false
        }
        guard wire.id == envelope.atomId,
              wire.ring == envelope.ring,
              wire.channel == envelope.channel,
              wire.vectorBytesOmitted == true else {
            return false
        }

        return NodeIdentity.verify(payload: wireData, signatureHex: envelope.signatureHex, publicKey: keyToVerify)
    }

    /// Seals an envelope's wire payload for a specific peer using X25519 + HKDF-SHA256 + ChaCha20-Poly1305.
    public static func sealEnvelopeForPeer(
        _ envelope: SynapseEnvelope,
        recipientAgreementPublicKey: Curve25519.KeyAgreement.PublicKey,
        recipientFingerprint: String = "",
        stripPlaintext: Bool = true
    ) throws -> SynapseEnvelope {
        let sealed = try SynapseAEAD.seal(
            plaintext: Data(envelope.payloadJson.utf8),
            recipientAgreementPublicKey: recipientAgreementPublicKey,
            recipientFingerprint: recipientFingerprint,
            aad: Data(envelope.channel.utf8)
        )
        return SynapseEnvelope(
            schemaVersion: envelope.schemaVersion,
            contractId: envelope.contractId,
            atomId: envelope.atomId,
            atomHash: envelope.atomHash,
            envelopeHash: envelope.envelopeHash,
            title: stripPlaintext ? "[E2EE Sealed]" : envelope.title,
            ring: envelope.ring,
            channel: envelope.channel,
            validAsOfCommit: envelope.validAsOfCommit,
            generalizedPath: stripPlaintext ? "" : envelope.generalizedPath,
            airlockMode: envelope.airlockMode,
            approved: envelope.approved,
            vectorBytesOmitted: true,
            authorPubkey: envelope.authorPubkey,
            parentHashes: envelope.parentHashes,
            causalEdge: envelope.causalEdge,
            signatureHex: envelope.signatureHex,
            payloadJson: stripPlaintext ? "" : envelope.payloadJson,
            sealedPayload: sealed,
            createdAt: envelope.createdAt
        )
    }

    /// Opens a peer-sealed envelope and returns a restored envelope verified with the author's Ed25519 key.
    public static func openSealedEnvelope(
        _ envelope: SynapseEnvelope,
        recipientAgreementKey: Curve25519.KeyAgreement.PrivateKey,
        expectedAuthorKey: Curve25519.Signing.PublicKey? = nil
    ) throws -> SynapseEnvelope {
        guard let sealed = envelope.sealedPayload else {
            throw SynapseCryptoError.aeadOpenFailed("Envelope carries no sealed_payload")
        }
        let plainData = try SynapseAEAD.open(
            sealed: sealed,
            recipientAgreementKey: recipientAgreementKey,
            aad: Data(envelope.channel.utf8)
        )
        guard let plainJson = String(data: plainData, encoding: .utf8),
              let wire = try? JSONDecoder().decode(WirePayloadRecord.self, from: plainData) else {
            throw SynapseCryptoError.aeadOpenFailed("Decrypted payload is not valid wire JSON")
        }
        let restored = SynapseEnvelope(
            schemaVersion: envelope.schemaVersion,
            contractId: envelope.contractId,
            atomId: envelope.atomId,
            atomHash: envelope.atomHash,
            envelopeHash: envelope.envelopeHash,
            title: wire.title,
            ring: envelope.ring,
            channel: envelope.channel,
            validAsOfCommit: wire.validAsOfCommit,
            generalizedPath: wire.citedPath,
            airlockMode: envelope.airlockMode,
            approved: envelope.approved,
            vectorBytesOmitted: true,
            authorPubkey: envelope.authorPubkey,
            parentHashes: envelope.parentHashes,
            causalEdge: envelope.causalEdge,
            signatureHex: envelope.signatureHex,
            payloadJson: plainJson,
            sealedPayload: nil,
            createdAt: envelope.createdAt
        )
        guard verifyEnvelope(restored, publicKey: expectedAuthorKey) else {
            throw SynapseCryptoError.signatureVerificationFailed
        }
        return restored
    }
}
