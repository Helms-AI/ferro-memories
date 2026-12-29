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
        case .directP2P: return "Noise IK / mTLS LAN & Tailscale device mesh"
        case .byoCloud: return "Encrypted Merkle packs on S3 / R2 / iCloud / Drive / WebDAV"
        case .federatedAsk: return "Live query over authorized Ring 2 peers returning signed cards"
        }
    }

    public var defaultStatus: String {
        switch self {
        case .gitRef: return "Active"
        case .natsAgentBus: return "Connected"
        case .directP2P: return "2 peers"
        case .byoCloud: return "Ready"
        case .federatedAsk: return "Opt-in"
        }
    }
}

public struct SynapseEnvelope: Codable, Sendable, Equatable, Identifiable {
    public var id: String { atomHash }
    public let schemaVersion: Int
    public let contractId: String
    public let atomId: String
    public let atomHash: String
    public let title: String
    public let ring: Int
    public let channel: String
    public let validAsOfCommit: String
    public let generalizedPath: String
    public let airlockMode: String
    public var approved: Bool
    public let vectorBytesOmitted: Bool
    public let signatureHex: String
    public let payloadJson: String

    enum CodingKeys: String, CodingKey {
        case title, ring, channel, approved
        case schemaVersion = "schema_version"
        case contractId = "contract_id"
        case atomId = "atom_id"
        case atomHash = "atom_hash"
        case validAsOfCommit = "valid_as_of_commit"
        case generalizedPath = "generalized_path"
        case airlockMode = "airlock_mode"
        case vectorBytesOmitted = "vector_bytes_omitted"
        case signatureHex = "signature_hex"
        case payloadJson = "payload_json"
    }
}

/// 3-Gate Outbound Airlock + Ed25519 signing + Ring-0 sovereignty enforcement.
public enum SynapseAirlock {
    public static func prepareEnvelope(
        atom: MemoryAtom,
        channel: String,
        signingKey: Curve25519.Signing.PrivateKey? = nil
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

        let wireDict: [String: Any] = [
            "id": atom.id,
            "kind": atom.kind.rawValue,
            "title": genTitle,
            "summary": genSummary,
            "cited_path": genPath,
            "valid_as_of_commit": atom.validAsOfCommit,
            "vector_bytes_omitted": true,
        ]
        let wireData = (try? JSONSerialization.data(withJSONObject: wireDict, options: [.sortedKeys])) ?? Data("{}".utf8)
        let wireString = String(data: wireData, encoding: .utf8) ?? "{}"

        let key = signingKey ?? Curve25519.Signing.PrivateKey()
        let sig = (try? key.signature(for: wireData)) ?? Data()
        let sigHex = sig.prefix(16).map { String(format: "%02x", $0) }.joined()

        return SynapseEnvelope(
            schemaVersion: 1,
            contractId: FerroMemoriesConstants.synapseContractId,
            atomId: atom.id,
            atomHash: atom.contentHash,
            title: genTitle,
            ring: atom.ring.rawValue,
            channel: channel,
            validAsOfCommit: atom.validAsOfCommit,
            generalizedPath: genPath,
            airlockMode: AirlockMode.dailyReview.rawValue,
            approved: false,
            vectorBytesOmitted: true,
            signatureHex: "ed25519:\(sigHex)",
            payloadJson: wireString
        )
    }
}
