import CryptoKit
@testable import FerroMemoriesKit
import Foundation
import XCTest

@MainActor
final class ReferenceExchangeTests: XCTestCase {
    func testLegacyApprovalCannotTravelToAnotherRoom() async throws {
        let atom = MemoryAtom(id: "one", kind: .decision, title: "private", summary: "local",
                              vaultId: "team", ring: .ring2Team)
        var legacy = try SynapseAirlock.prepareEnvelope(atom: atom, channel: "a",
                                                       signingKey: NodeIdentity.ephemeral().signingKey)
        legacy.approved = true
        let relay = NatsAgentBusTransport(channel: "b", channelKey: SymmetricKey(size: .bits256),
                                          executableURL: URL(fileURLWithPath: "/usr/bin/true"))
        do {
            _ = try await relay.publish(legacy)
            XCTFail("Destination B received the approval for A")
        } catch TransportError.peerNotAuthorized { }
    }
}

private final class PrivateRoom: SynapseReferenceAuthority {
    var consent: ReferenceNotice
    var sender: UUID
    var member = true
    var eligible = true
    var sessionKey = SymmetricKey(size: .bits256)
    func pairwiseKey(for route: ReferenceRoute) -> SymmetricKey? { sessionKey }
    var clock: Int64 = 10
    var atom = MemoryAtom(id: "one", kind: .decision, title: "private-canary",
                          summary: "local", vaultId: "team", ring: .ring2Team,
                          validAsOfCommit: "r1")

    init(_ request: ReferenceNotice) {
        consent = request
        sender = request.route.sender
    }

    func permits(_ request: ReferenceNotice, for operation: ReferenceOperation) -> Bool {
        member && (operation != .publish || consent == request)
    }

    func verifies(_ body: Data, from route: ReferenceRoute) -> Bool {
        sender == route.sender && member
    }

    func currentSource(_ request: ReferenceNotice) -> MemoryAtom? { eligible ? atom : nil }
    var now: Int64 { clock }
}

extension ReferenceExchangeTests {
    private func sample() -> ReferenceNotice {
        let route = ReferenceRoute(project: UUID(), sender: UUID(), destination: UUID(),
                                   room: "ferro-synapse-a", recipient: UUID())
        return ReferenceNotice(route: route, operatorID: UUID(), source: UUID(), revision: "r1",
                               expires: 100, sequence: 1, action: .share)
    }

    func testOnlyApprovedReferenceCanLeave() throws {
        let notice = sample()
        let room = PrivateRoom(notice)
        let bus = NatsAgentBusTransport(channel: "a", channelKey: SymmetricKey(size: .bits256))
        let packet = try bus.sealReference(notice, authority: room)
        XCTAssertFalse(String(decoding: packet, as: UTF8.self).contains("private-canary"))
        var changed = notice
        changed.route.recipient = UUID()
        XCTAssertThrowsError(try bus.sealReference(changed, authority: room))
        changed = notice
        changed.route.destination = UUID()
        XCTAssertThrowsError(try bus.sealReference(changed, authority: room))
        room.atom.ring = .ring0Subconscious
        XCTAssertThrowsError(try bus.sealReference(notice, authority: room))
        room.atom.ring = .ring2Team
        room.atom.vaultId = "isolated"
        XCTAssertThrowsError(try bus.sealReference(notice, authority: room))
        room.atom.vaultId = "team"
        room.clock = 100
        XCTAssertThrowsError(try bus.sealReference(notice, authority: room))
    }

    func testPrivateRelayRestartReplayGapAndWithdrawal() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("test.db")
        let bus = NatsAgentBusTransport(channel: "a", channelKey: SymmetricKey(size: .bits256))
        let notice = sample()
        let room = PrivateRoom(notice)
        let first = try bus.sealReference(notice, authority: room)
        let unpaired = PrivateRoom(notice)
        let ephemeral = try SQLiteBrainStore(databaseURL: nil, postsNotifications: false)
        XCTAssertThrowsError(try bus.receiveReference(first, route: notice.route, authority: unpaired, store: ephemeral))
        XCTAssertEqual(try ephemeral.referenceCursor(notice.route), 0)
        var next = notice
        next.sequence = 2
        next.action = .withdraw
        room.consent = next
        let second = try bus.sealReference(next, authority: room)
        var other = notice
        other.route.recipient = UUID()
        room.consent = other
        let third = try bus.sealReference(other, authority: room)
        do {
            let store = try SQLiteBrainStore(databaseURL: path, postsNotifications: false)
            func deliver(_ body: Data) throws -> ReferenceDisposition {
                try bus.receiveReference(body, route: notice.route, authority: room, store: store)
            }
            XCTAssertThrowsError(try deliver(third))
            room.sender = other.route.recipient
            XCTAssertThrowsError(try deliver(first))
            room.sender = notice.route.sender
            XCTAssertEqual(try deliver(second), .gap)
            XCTAssertEqual(try store.referenceCursor(notice.route), 0)
            XCTAssertEqual(try deliver(first), .imported)
            XCTAssertTrue(try store.canResolve(notice, authority: room))
            room.atom.supersededBy = "new"
            XCTAssertFalse(try store.canResolve(notice, authority: room))
            room.atom.supersededBy = nil
            room.member = false
            XCTAssertFalse(try store.canResolve(notice, authority: room))
        }
        let store = try SQLiteBrainStore(databaseURL: path, postsNotifications: false)
        room.member = true
        XCTAssertEqual(try store.referenceCursor(notice.route), 1)
        XCTAssertEqual(try store.reference(at: 1, route: notice.route, authority: room), notice)
        XCTAssertEqual(try bus.receiveReference(first, route: notice.route, authority: room, store: store), .duplicate)
        room.eligible = false
        XCTAssertFalse(try store.canResolve(notice, authority: room))
        XCTAssertEqual(try bus.receiveReference(second, route: notice.route, authority: room, store: store), .withdrawn)
        XCTAssertEqual(try bus.receiveReference(third, route: other.route, authority: room, store: store), .rejected)
        XCTAssertEqual(try store.referenceCursor(other.route), 1)
        XCTAssertEqual(try store.referenceCursor(notice.route), 2)
        XCTAssertNil(try store.reference(at: 1, route: notice.route, authority: room))
        room.eligible = true
        XCTAssertEqual(try bus.receiveReference(first, route: notice.route, authority: room, store: store), .duplicate)
        XCTAssertFalse(try store.canResolve(notice, authority: room))
        var replay = notice
        replay.sequence = 3
        room.consent = replay
        let late = try bus.sealReference(replay, authority: room)
        XCTAssertEqual(try bus.receiveReference(late, route: notice.route, authority: room, store: store), .rejected)
        XCTAssertFalse(try store.canResolve(replay, authority: room))
    }
}
