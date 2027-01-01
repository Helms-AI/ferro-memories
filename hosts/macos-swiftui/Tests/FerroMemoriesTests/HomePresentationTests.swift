@testable import FerroMemoriesKit
import XCTest
@testable import FerroMemories

final class HomePresentationTests: XCTestCase {
    private func memory(
        _ id: String, _ kind: AtomKind = .decision, title: String? = nil, freshness: FreshnessState = .fresh,
        files: [String] = ["src/cart.ferro"], changed: Int = 0, replacedBy: String? = nil, recalls: Int = 0
    ) -> MemoryAtom {
        MemoryAtom(
            id: id, kind: kind, title: title ?? id, summary: "Summary", citedPaths: files, recallCount: recalls,
            supersededBy: replacedBy, freshness: freshness, driftedFileCount: changed
        )
    }

    private func cue(_ cards: [String], used: Int = 110) -> PrimingCue {
        PrimingCue(schemaVersion: 1, repoSlug: "shop", budgetTokens: 150, usedTokens: used, cards: cards)
    }

    func testMemoriesThatNeedALookComeFirstAndKeepTheirOrder() {
        let home = HomePresentation(
            atoms: [memory("a"), memory("b", freshness: .drifted, changed: 1), memory("c", freshness: .aged), memory("d", freshness: .orphaned, changed: 1)],
            cue: cue([]), selectedID: nil
        )
        XCTAssertEqual(home.groups.map(\.title), ["Needs a look", "Up to date"])
        XCTAssertEqual(home.groups.map { $0.atoms.map(\.id) }, [["b", "d"], ["a", "c"]])
        XCTAssertEqual(home.selected?.id, "b", "the first row is open when nothing is chosen")
    }

    func testTheListIsOneSequenceSoARowCanMoveBetweenGroups() {
        func entries(_ state: FreshnessState) -> [HomePresentation.Entry] {
            HomePresentation(atoms: [memory("a"), memory("b", freshness: state, changed: 1)], cue: cue([]), selectedID: nil).entries
        }
        XCTAssertEqual(entries(.fresh).map(\.id), ["Up to date", "a", "b"])
        XCTAssertEqual(entries(.drifted).map(\.id), ["Needs a look", "b", "Up to date", "a"])
    }

    func testAnEmptyGroupIsLeftOut() {
        XCTAssertEqual(HomePresentation(atoms: [memory("a")], cue: cue([]), selectedID: nil).groups.map(\.title), ["Up to date"])
        XCTAssertTrue(HomePresentation(atoms: [], cue: cue([]), selectedID: nil).groups.isEmpty)
    }

    func testTheChosenMemoryStaysOpenAndAMissingOneFallsBack() {
        let atoms = [memory("a"), memory("b")]
        XCTAssertEqual(HomePresentation(atoms: atoms, cue: cue([]), selectedID: "b").selected?.id, "b")
        XCTAssertEqual(HomePresentation(atoms: atoms, cue: cue([]), selectedID: "gone").selected?.id, "a")
    }

    func testEveryReasonSaysWhatHappened() {
        XCTAssertNil(memory("a").attentionReason)
        XCTAssertNil(memory("a", freshness: .aged).attentionReason)
        XCTAssertEqual(memory("a", freshness: .drifted, changed: 1).attentionReason, "The file it cites has changed")
        XCTAssertEqual(memory("a", freshness: .drifted, files: ["a", "b", "c"], changed: 1).attentionReason, "1 of the 3 files it cites has changed")
        XCTAssertEqual(memory("a", freshness: .drifted, files: ["a", "b", "c"], changed: 2).attentionReason, "2 of the 3 files it cites have changed")
        XCTAssertEqual(memory("a", freshness: .orphaned, changed: 1).attentionReason, "The file it cites was deleted")
        XCTAssertEqual(memory("a", freshness: .orphaned, files: ["a", "b"], changed: 2).attentionReason, "2 of the 2 files it cites were deleted")
        XCTAssertEqual(memory("a", freshness: .orphaned, changed: 0, replacedBy: "b").attentionReason, "A newer memory replaced it")
    }

    func testTheBriefingLinksEachCardToItsMemory() {
        let home = HomePresentation(
            atoms: [memory("a", title: "Prices are whole cents"), memory("b", .gotcha, title: "Read [docs] first", freshness: .drifted, changed: 1)],
            cue: cue(["[Gotcha · drifted(1)] Read [docs] first", "[Decision · fresh] Prices are whole cents", "[Decision · fresh] From another project"]),
            selectedID: nil
        )
        XCTAssertEqual(home.briefing.map(\.title), ["Read [docs] first", "Prices are whole cents", "From another project"])
        XCTAssertEqual(home.briefing.map(\.atomID), ["b", "a", nil])
        XCTAssertEqual(home.briefing.map(\.needsLook), [true, false, false])
    }

    func testTheHeadlineCountsAndNamesTheProject() {
        func headline(_ cards: Int, project: String? = "shop") -> String {
            HomePresentation(atoms: [], cue: cue(Array(repeating: "[Decision · fresh] x", count: cards)), selectedID: nil).headline(project: project)
        }
        XCTAssertEqual(headline(4), "The next agent in shop starts with these 4 memories")
        XCTAssertEqual(headline(1), "The next agent in shop starts with this memory")
        XCTAssertEqual(headline(0), "The next agent in shop starts without any memories")
        XCTAssertEqual(headline(2, project: nil), "Your next agent starts with these 2 memories")
    }

    func testAnEditedMemoryKeepsItsLongerTextOnlyWhenItHadOne() {
        var short = memory("a"); short.body = short.summary
        XCTAssertEqual(short.edited(summary: "New").body, "New")
        XCTAssertEqual(short.edited(summary: "New").summary, "New")
        var long = memory("b"); long.body = "A longer explanation"
        XCTAssertEqual(long.edited(summary: "New").body, "A longer explanation")
    }

    func testOnlyAChangedFileCanBeConfirmed() {
        XCTAssertTrue(memory("a", freshness: .drifted, changed: 1).canConfirm)
        XCTAssertFalse(memory("a", freshness: .orphaned, changed: 1).canConfirm, "its file is gone, so it needs an edit")
        XCTAssertFalse(memory("a").canConfirm)
    }

    func testKindsAndUseReadAsPlainWords() {
        XCTAssertEqual(AtomKind.allCases.map(\.displayName), ["Decision", "Trap", "Fix", "Architecture", "Preference", "Open question"])
        XCTAssertEqual([0, 1, 2, 7].map { memory("a", recalls: $0).useText }, ["Not yet", "Once", "Twice", "7 times"])
    }
}
