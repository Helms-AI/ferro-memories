import FerroMemoriesKit
import Foundation
import XCTest

/// A memory that a person wrote must never give way to one that was only read from a session.
final class TrustTests: XCTestCase {
    private func memory(_ id: String, _ trust: TrustTier, recalls: Int = 0, pinned: Bool = false, title: String = "Build the shop with make before every release") -> MemoryAtom {
        MemoryAtom(id: id, kind: .decision, title: title, summary: "Run make build and then publish.", repoSlug: "acme/shop", validAsOfCommit: "aaa", recallCount: recalls, pinned: pinned, trustTier: trust)
    }

    func testOfTwoNearCopiesTheMoreTrustedOneStays() throws {
        let store = BrainStore(persistenceURL: nil)
        _ = try store.remember(memory("written", .selfAuthored))
        _ = try store.remember(memory("seen", .observed, recalls: 3, pinned: true, title: "Build the shop with make before every release now"))
        XCTAssertEqual(MemoryHygieneEngine.mergeNearDuplicates(store: store), 1)
        XCTAssertEqual(store.atoms.map(\.id), ["written"])
        XCTAssertEqual(store.atoms.first?.trustTier, .selfAuthored)
        XCTAssertEqual(store.atoms.first?.pinned, true, "the pin moves to the memory that stays")
    }

    func testOfTwoExactCopiesTheMoreTrustedOneStays() throws {
        for order in [["seen", "written"], ["written", "seen"]] {
            let store = BrainStore(persistenceURL: nil)
            for id in order { _ = try store.remember(memory(id, id == "seen" ? .observed : .selfAuthored)) }
            store.runRemSleep()
            XCTAssertEqual(store.atoms.map(\.id), ["written"], "\(order)")
            XCTAssertEqual(store.listQuarantinedAtoms().map(\.atom.id), ["seen"], "\(order)")
        }
    }

    func testATrustLevelFromANewerVersionIsNotReadAsWrittenByThePerson() throws {
        let trust = try JSONDecoder().decode([TrustTier].self, from: Data(#"["from_the_future","peer"]"#.utf8))
        XCTAssertEqual(trust, [.observed, .singlePeer])
        XCTAssertEqual(TrustTier(stored: "from_the_future"), .observed)
    }
}
