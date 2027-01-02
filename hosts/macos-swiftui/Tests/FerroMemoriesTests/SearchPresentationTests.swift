@testable import FerroMemories
import FerroMemoriesKit
import XCTest

final class SearchPresentationTests: XCTestCase {
    private func hit(_ id: String, _ title: String, _ summary: String, path: String = "src/tax.ferro", freshness: FreshnessState = .fresh) -> SearchHit {
        SearchHit(
            atom: MemoryAtom(id: id, kind: .gotcha, title: title, summary: summary, repoSlug: "acme/shop", citedPaths: [path], freshness: freshness),
            scores: ScoreBreakdown(bm25: 0.5, vector: 0.2, graph: 0, freshness: 1, trust: 1, rrfScore: 0.4), cardTokens: 40
        )
    }

    func testItSeparatesWhatAnAgentGetsFromWhatDoesNotFit() {
        let first = hit("a", "The tax table loads once", "Restart it."), second = hit("b", "Tax is per line", "Round late.")
        let shown = SearchPresentation(question: "tax", given: [first], budget: 50, matches: [first, second], elsewhere: 0, selectedID: nil)
        XCTAssertEqual(shown.given.map(\.id), ["a"])
        XCTAssertEqual(shown.leftOut.map(\.id), ["b"])
        XCTAssertEqual(shown.headline, "An agent that asks this gets 1 memory")
        XCTAssertEqual(shown.note, "40 of 50 tokens used. 1 more matches, but doesn't fit.")
        XCTAssertEqual(shown.selected?.id, "a")
    }

    func testTheChosenResultStaysChosenOnlyWhileItIsFound() {
        let first = hit("a", "Tax", ""), second = hit("b", "Tax", "")
        func selected(_ id: String) -> String? {
            SearchPresentation(question: "tax", given: [first], budget: 600, matches: [first, second], elsewhere: 0, selectedID: id).selected?.id
        }
        XCTAssertEqual(selected("b"), "b")
        XCTAssertEqual(selected("gone"), "a")
    }

    func testItSaysWhichWordsWereFoundWhere() {
        let found = hit("a", "The tax table loads once", "Restart the server after you edit the rates.")
        let shown = SearchPresentation(question: "why is the tax rate old?", given: [found], budget: 600, matches: [found], elsewhere: 0, selectedID: nil)
        XCTAssertEqual(shown.selected?.reasons, ["“tax” is in the title", "“rate” is in the summary", "“tax” is in the file name"])
        XCTAssertEqual(shown.missing, ["old"])
    }

    func testItSaysWhenAMemoryWasFoundByItsMeaning() {
        let found = hit("a", "Prices are whole cents", "Integers only.", path: "")
        let shown = SearchPresentation(question: "how do we store money", given: [found], budget: 600, matches: [], elsewhere: 0, selectedID: nil)
        XCTAssertEqual(shown.selected?.reasons, ["It shares no word with the question. Apple's model on this Mac chose it for its meaning."])
    }

    func testItSaysThatItIsStillLookingForTheMeaning() {
        func note(_ given: [SearchHit]) -> String {
            SearchPresentation(question: "how do we store money", given: given, budget: 600, matches: [], elsewhere: 0, selectedID: nil, isLooking: true).note
        }
        XCTAssertEqual(note([]), "No memory matches this question yet. Looking for the same meaning…")
        XCTAssertEqual(note([hit("a", "Money", "")]), "40 of 600 tokens used. Looking for the same meaning…")
    }

    func testItMarksTheFoundWordsInTheText() {
        func marked(_ question: String, _ text: String) -> [String] { SearchPresentation.marks(question, in: text).map { String(text[$0]) } }
        XCTAssertEqual(marked("refund prices", "Refunds are negative. A price is whole."), ["Refunds", "price"])
        XCTAssertEqual(marked("the", "The tax table"), [])
        XCTAssertEqual(marked("", "The tax table"), [])
    }

    func testNothingFoundSaysWhereElseToLook() {
        let nothing = SearchPresentation(question: "coffee", given: [], budget: 600, matches: [], elsewhere: 2, selectedID: nil)
        XCTAssertEqual(nothing.headline, "An agent that asks this gets nothing")
        XCTAssertEqual(nothing.note, "2 memories outside this lens match.")
        XCTAssertEqual(SearchPresentation(question: "coffee", given: [], budget: 600, matches: [], elsewhere: 0, selectedID: nil).note, "No memory matches this question.")
    }

    func testAnEmptyQuestionInvitesOne() {
        let empty = SearchPresentation(question: "  ", given: [hit("a", "Tax", "")], budget: 600, matches: [], elsewhere: 0, selectedID: nil)
        XCTAssertEqual(empty.headline, "Ask what an agent would ask")
        XCTAssertEqual(empty.missing, [])
    }

    func testTheCommandSurvivesQuotes() {
        XCTAssertEqual(
            SearchPresentation.command(question: "why can't it load", budget: 600, lens: .repoOnly),
            #"ferro-memories search --query 'why can'\''t it load' --lens repo --budget-tokens 600"#
        )
    }
}
