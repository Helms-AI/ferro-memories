import CryptoKit
@testable import FerroMemories
import FerroMemoriesKit
import XCTest

final class SharingReviewTests: XCTestCase {
    private let key = Curve25519.Signing.PrivateKey()

    private func memory(_ id: String, _ title: String, _ summary: String = "Store cents.", body: String = "", ring: TrustRing = .ring2Team, freshness: FreshnessState = .fresh) -> MemoryAtom {
        MemoryAtom(id: id, kind: .decision, title: title, summary: summary, body: body, ring: ring, repoSlug: "acme/shop", validAsOfCommit: "aaa", citedPaths: ["src/price.ferro"], freshness: freshness)
    }

    private func copy(_ atom: MemoryAtom, approved: Bool = false) throws -> SynapseEnvelope {
        var copy = try SynapseAirlock.prepareEnvelope(atom: atom, channel: "acme/shop", signingKey: key)
        copy.approved = approved
        return copy
    }

    func testRiskyCopiesComeFirstAndApprovedOnesLast() throws {
        let plain = memory("a", "Plain"), risky = memory("b", "Risky", "Ask ana@acme.test first."), done = memory("c", "Done")
        let review = SharingReview(queue: [try copy(done, approved: true), try copy(plain), try copy(risky)], atoms: [plain, risky, done], selectedID: nil)
        XCTAssertEqual(review.waiting.map(\.title), ["Risky", "Plain"])
        XCTAssertEqual(review.approved.map(\.title), ["Done"])
        XCTAssertEqual(review.selected?.title, "Risky", "the one that needs the most care opens first")
    }

    func testItShowsTheTextThatLeavesNotTheTextThatStays() throws {
        let atom = memory("a", "Build", "Run /Users/ana/shop/build.sh first.", body: "Ana prefers the old script.")
        let shown = try XCTUnwrap(SharingReview(queue: [try copy(atom)], atoms: [atom], selectedID: nil).selected)
        XCTAssertEqual(shown.summary, "Run build.sh first.")
        XCTAssertEqual(shown.file, "src/price.ferro")
        XCTAssertEqual(shown.keptHere, ["Your longer note", "The folder names in its paths"])
        let same = memory("b", "Plain", body: "Store cents.")
        XCTAssertEqual(SharingReview(queue: [try copy(same)], atoms: [same], selectedID: nil).selected?.keptHere, [])
    }

    func testCautionsNameWhatToLookAt() throws {
        func cautions(_ summary: String, ring: TrustRing = .ring2Team, freshness: FreshnessState = .fresh) throws -> [SharingReview.Caution] {
            let atom = memory("a", "Title", summary, ring: ring, freshness: freshness)
            return try XCTUnwrap(SharingReview(queue: [try copy(atom)], atoms: [atom], selectedID: nil).selected).cautions
        }
        XCTAssertEqual(try cautions("Store every price as i64 cents. Limit is 1500."), [])
        XCTAssertEqual(try cautions("Ask ana@acme.test.").map(\.excerpts), [["ana@acme.test"]])
        XCTAssertEqual(try cautions("Post to https://pay.acme.test/v1, never db.internal:5432.").map(\.excerpts), [["https://pay.acme.test/v1", "db.internal:5432"]])
        XCTAssertEqual(try cautions("The server is 10.2.0.14.").map(\.excerpts), [["10.2.0.14"]])
        XCTAssertEqual(try cautions("Account 4400817263 is a test.").map(\.excerpts), [["4400817263"]])
        XCTAssertEqual(try cautions("Edit shop.types and src/main.ferro in v1.2.3."), [], "file names and versions are not servers")
        XCTAssertEqual(try cautions("Store cents.", ring: .ring3Ecosystem).map(\.text), ["Everyone can read it"])
        XCTAssertEqual(try cautions("Store cents.", freshness: .drifted).map(\.text), ["The file it cites has changed"])
    }

    func testACopyWithoutItsMemorySaysSo() throws {
        let review = SharingReview(queue: [try copy(memory("a", "Gone"), approved: true)], atoms: [], selectedID: nil)
        XCTAssertEqual(review.approved, [], "it can't be sent")
        XCTAssertEqual(review.waiting.first?.cautions.map(\.text), ["You no longer have this memory"])
        XCTAssertEqual(review.waiting.first?.canApprove, false)
    }

    func testASentCopyIsNotOfferedAgain() throws {
        let atoms = [memory("a", "First"), memory("b", "Second")]
        let queue = try atoms.map { try copy($0, approved: true) }
        let review = SharingReview(queue: queue, atoms: atoms, sent: [queue[0].envelopeHash], selectedID: nil)
        XCTAssertEqual(review.sent.map(\.title), ["First"])
        XCTAssertEqual(review.approved.map(\.title), ["Second"])
        XCTAssertEqual(SharingReview(queue: [queue[0]], atoms: atoms, sent: [queue[0].envelopeHash], selectedID: nil).headline, "Nothing is waiting to leave this Mac")
    }

    func testHeadlineSaysWhatWillHappen() throws {
        func headline(waiting: Int, approved: Int) throws -> String {
            let atoms = (0..<(waiting + approved)).map { memory("m\($0)", "M\($0)") }
            return SharingReview(queue: try atoms.enumerated().map { try copy($1, approved: $0 >= waiting) }, atoms: atoms, selectedID: nil).headline
        }
        XCTAssertEqual(try headline(waiting: 0, approved: 0), "Nothing is waiting to leave this Mac")
        XCTAssertEqual(try headline(waiting: 1, approved: 0), "1 memory waits for your review")
        XCTAssertEqual(try headline(waiting: 3, approved: 0), "3 memories wait for your review")
        XCTAssertEqual(try headline(waiting: 2, approved: 1), "2 memories wait for your review, 1 is approved")
        XCTAssertEqual(try headline(waiting: 0, approved: 4), "4 approved memories are ready to send")
    }

    func testAFailedSendIsNeverReportedAsSent() {
        func text(_ sent: Int, _ local: Int, _ failed: Int) -> String { SharingOutcome(route: "Git", sent: sent, savedHereOnly: local, failed: failed).text }
        XCTAssertEqual(text(2, 0, 0), "Git: 2 sent")
        XCTAssertEqual(text(0, 2, 0), "Git: 2 saved in this repository, not sent to the server")
        XCTAssertEqual(text(1, 0, 2), "Git: 1 sent, 2 failed")
        XCTAssertEqual(SharingOutcome(route: "Encrypted folder", verb: "saved", sent: 1).text, "Encrypted folder: 1 saved")
        XCTAssertTrue(SharingOutcome(route: "Git", sent: 2, savedHereOnly: 0, failed: 0).succeeded)
        XCTAssertFalse(SharingOutcome(route: "Git", sent: 2, savedHereOnly: 0, failed: 1).succeeded)
        XCTAssertFalse(SharingOutcome(route: "Git", sent: 0, savedHereOnly: 1, failed: 0).succeeded)
    }
}
