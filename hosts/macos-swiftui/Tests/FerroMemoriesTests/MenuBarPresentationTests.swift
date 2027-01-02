@testable import FerroMemories
import FerroMemoriesKit
import XCTest

final class MenuBarPresentationTests: XCTestCase {
    private func shown(memories: Int = 21, outdated: Int = 0, toReview: Int = 0, isReading: Bool = false) -> MenuBarPresentation {
        MenuBarPresentation(memories: memories, outdated: outdated, toReview: toReview, isReading: isReading)
    }

    func testTheFirstLineSaysHowManyMemoriesThereAre() {
        XCTAssertEqual(shown().status, "21 memories, all up to date")
        XCTAssertEqual(shown(memories: 1).status, "1 memory, up to date")
        XCTAssertEqual(shown(outdated: 4).status, "21 memories, 4 need a look")
        XCTAssertEqual(shown(outdated: 1).status, "21 memories, 1 needs a look")
        XCTAssertEqual(shown(memories: 0).status, "No memories yet")
    }

    func testReviewNamesTheNumberOnlyWhenThereIsOne() {
        XCTAssertEqual(shown().review, "Review sharing")
        XCTAssertEqual(shown(toReview: 6).review, "Review sharing (6)")
    }

    func testReadingSaysThatItIsRunning() {
        XCTAssertEqual(shown().read, "Read agent sessions now")
        XCTAssertEqual(shown(isReading: true).read, "Reading agent sessions…")
    }

    func testPlacesToLookHavePlainNames() {
        XCTAssertEqual(ContextLens.allCases.map(\.displayName), ["Everything", "This project", "All work", "Isolated vault", "One vault"])
    }
}
