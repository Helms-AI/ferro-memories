import FerroMemoriesKit
import Foundation
import XCTest

/// An agent acts on what it finds, so an unrelated memory is worse than none.
final class SearchRelevanceTests: XCTestCase {
    private var folder: URL!
    private var store: BrainStore!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("fm_search_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = BrainStore(persistenceURL: folder.appendingPathComponent("brain.db"))
        for (kind, title, summary, path) in [
            (AtomKind.decision, "Prices are whole cents", "Store every price as i64 cents. Refunds are negative, and floating point loses cents.", "src/price.ferro"),
            (.gotcha, "The tax table loads once", "Restart the server after you edit the rates. The table is read at startup only.", "src/tax.ferro"),
            (.architecture, "Checkout never calls the bank directly", "Checkout writes an order, and the payment worker picks it up. This keeps retries safe.", "src/checkout.ferro"),
            (.fixPlaybook, "Recompute the plugger.lock digests", "G004 means a provider changed after the lockfile was written. Recompute its SHA-256 digests.", "plugger.lock"),
        ] {
            _ = try store.remember(MemoryAtom(kind: kind, title: title, summary: summary, repoSlug: "acme/shop", citedPaths: [path]))
        }
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private func titles(_ query: String) -> [String] {
        store.search(query: query, context: WorkingContext(repoSlug: "acme/shop"), lens: .allWork, budgetTokens: 1200).hits.map(\.atom.title)
    }

    func testAnUnrelatedQuestionFindsNothing() {
        for question in ["where is the coffee machine", "what is the best way to deploy the app to kubernetes", "the", "how do I do it"] {
            XCTAssertEqual(titles(question), [], question)
        }
    }

    func testAQuestionInPlainWordsFindsItsMemoryFirst() {
        XCTAssertEqual(titles("how are prices stored").first, "Prices are whole cents")
        XCTAssertEqual(titles("why does the tax table not update").first, "The tax table loads once")
        XCTAssertEqual(titles("may checkout call the bank?").first, "Checkout never calls the bank directly")
        XCTAssertEqual(titles("G004").first, "Recompute the plugger.lock digests")
        XCTAssertEqual(titles("src/tax.ferro").first, "The tax table loads once")
    }

    func testSingularAndPluralFindTheSameMemory() {
        XCTAssertEqual(titles("refund").first, "Prices are whole cents")
        XCTAssertEqual(titles("retry").first, "Checkout never calls the bank directly")
        XCTAssertEqual(titles("digest").first, "Recompute the plugger.lock digests")
    }

    func testAnEmptyQuestionStillListsTheProjectsMemories() {
        XCTAssertEqual(titles("").count, 4)
    }
}
