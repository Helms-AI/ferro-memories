import CryptoKit
import Foundation

/// One confidential delivery per recipient. IDs are opaque installation-scoped handles.
public struct ReferenceRoute: Codable, Equatable, Sendable {
    public var project, sender, destination: UUID
    public var room: String
    public var recipient: UUID

    public init(project: UUID, sender: UUID, destination: UUID, room: String, recipient: UUID) {
        self.project = project
        self.sender = sender
        self.destination = destination
        self.room = room
        self.recipient = recipient
    }
}

public enum ReferenceAction: String, Codable, Sendable { case share, withdraw }
public enum ReferenceOperation: Sendable { case publish, receive, resolve }
public enum ReferenceDisposition: String, Sendable { case imported, withdrawn, rejected, gap, duplicate }

public struct ReferenceNotice: Codable, Equatable, Sendable {
    public var route: ReferenceRoute
    public var operatorID, source: UUID
    public var revision: String
    public var expires, sequence: Int64
    public var action: ReferenceAction

    public init(route: ReferenceRoute, operatorID: UUID, source: UUID, revision: String,
                expires: Int64, sequence: Int64, action: ReferenceAction) {
        self.route = route
        self.operatorID = operatorID
        self.source = source
        self.revision = revision
        self.expires = expires
        self.sequence = sequence
        self.action = action
    }

    fileprivate var valid: Bool {
        sequence > 0 && expires > 0 && (1...64).contains(revision.utf8.count)
            && revision.utf8.allSatisfy { (48...57).contains($0) || (97...122).contains($0) }
            && !RedactorChain.shared.containsSecret(revision)
    }

    func eligible<A: SynapseReferenceAuthority>(_ authority: A) -> Bool {
        guard let atom = authority.currentSource(self),
              atom.ring == .ring2Team, atom.freshness == .fresh, atom.supersededBy == nil,
              !atom.vaultId.isEmpty, !MemoryRouter.isIsolatedVault(atom.vaultId),
              !atom.citedPaths.contains(where: MemoryRouter.isHardExcludedPath),
              atom.validAsOfCommit == revision else { return false }
        return ![atom.title, atom.summary, atom.body, atom.errorSig].contains(where: RedactorChain.shared.containsSecret)
    }
}

/// Bound to the authenticated session, never constructed from packet fields.
/// Verify the exact delivery against Agent Bus. Recheck live approvals, membership,
/// audience, vault policy and source ownership for each operation.
public protocol SynapseReferenceAuthority {
    var now: Int64 { get }
    func pairwiseKey(for route: ReferenceRoute) -> SymmetricKey?
    func verifies(_ body: Data, from route: ReferenceRoute) -> Bool
    func permits(_ request: ReferenceNotice, for operation: ReferenceOperation) -> Bool
    func currentSource(_ request: ReferenceNotice) -> MemoryAtom?
}

extension NatsAgentBusTransport {
    private var referenceChannel: String { "ferro-references-v1/" + channel }

    func sealReference<A: SynapseReferenceAuthority>(_ notice: ReferenceNotice, authority: A) throws -> Data {
        guard notice.valid, notice.route.room == roomName, !channel.isEmpty,
              authority.permits(notice, for: .publish), notice.expires > authority.now,
              notice.action == .withdraw || notice.eligible(authority),
              let pairKey = authority.pairwiseKey(for: notice.route) else {
            throw TransportError.peerNotAuthorized("Reference approval is unavailable")
        }
        let sealed = try SynapseAEAD.sealForChannel(plaintext: JSONEncoder().encode(notice),
                                                    channelKey: pairKey, channel: referenceChannel)
        return try JSONEncoder().encode(sealed)
    }

    /// A successful send is only transport acceptance. Never advance the receiver cursor here.
    public func publishReference<A: SynapseReferenceAuthority>(_ notice: ReferenceNotice, authority: A) throws {
        guard let bin = executableURL else { throw TransportError.toolMissing("agent-bus") }
        let body = try sealReference(notice, authority: authority)
        guard authority.permits(notice, for: .publish), notice.expires > authority.now else {
            throw TransportError.peerNotAuthorized("Reference approval changed")
        }
        let result = try SubprocessRunner.run(executable: bin,
            arguments: ["--json", "send", "--room", roomName, String(decoding: body, as: UTF8.self)],
            timeoutSeconds: 6)
        guard result.exitCode == 0 else { throw TransportError.networkFailure("Reference delivery unconfirmed") }
    }

    public func receiveReference<A: SynapseReferenceAuthority>(
        _ body: Data, route: ReferenceRoute, authority: A, store: SQLiteBrainStore
    ) throws -> ReferenceDisposition {
        guard !channel.isEmpty, route.room == roomName, body.count <= 16384,
              authority.verifies(body, from: route),
              let pairKey = authority.pairwiseKey(for: route) else { throw TransportError.peerNotAuthorized("Unverified sender") }
        let sealed = try JSONDecoder().decode(SealedPayload.self, from: body)
        let plaintext = try SynapseAEAD.openForChannel(sealed: sealed, channelKey: pairKey, channel: referenceChannel)
        let notice = try JSONDecoder().decode(ReferenceNotice.self, from: plaintext)
        guard notice.route == route, notice.valid, authority.permits(notice, for: .receive) else {
            throw TransportError.peerNotAuthorized("Reference route not permitted")
        }
        let accepted = notice.action == .withdraw || (notice.expires > authority.now && notice.eligible(authority))
        return try store.recordReference(notice, accepted: accepted)
    }
}
