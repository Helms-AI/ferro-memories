import FerroMemoriesKit
import XCTest

/// Finding memories by what they mean. Words stay the base: a model only adds and orders.
final class MeaningSearchTests: XCTestCase {
    /// An older Xcode leaves Apple's models out without an error, and the search then works by words only.
    func testTheBuildIncludesApplesModels() {
        #if !canImport(FoundationModels)
        XCTFail("This Xcode has no FoundationModels. Build with Xcode 26 or later.")
        #endif
    }

    private struct Vectors: WordVectorizing {
        func vector(for word: String) -> [Float]? {
            ["money": [1, 0], "cents": [0.9, 0.1], "amount": [0.8, 0.2], "bank": [0.5, 0.5], "printer": [0, 1]][word]
        }
    }

    private final class Picker: MemoryPicking, @unchecked Sendable {
        let titles: [String]
        let fails: Bool
        private(set) var asked: [[String]] = []
        init(_ titles: [String], fails: Bool = false) { self.titles = titles; self.fails = fails }
        func pick(for question: String, from notes: [String]) async throws -> [Int] {
            asked.append(notes)
            if fails { throw CancellationError() }
            return titles.compactMap { title in notes.firstIndex { $0.hasPrefix(title) } } + [999, -1]
        }
    }

    private var folder = URL(fileURLWithPath: "/")
    private var store: BrainStore!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("fm_meaning_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = BrainStore(persistenceURL: folder.appendingPathComponent("brain.db"), seedDemoData: false)
        try remember("a", .decision, "Prices are whole cents", "Store every amount as an integer.")
        try remember("b", .gotcha, "The bank is slow on Mondays", "Raise the timeout.")
        try remember("c", .decision, "Receipts are plain text", "The printer can't show HTML.")
    }

    override func tearDownWithError() throws {
        store = nil
        try FileManager.default.removeItem(at: folder)
    }

    private func remember(_ id: String, _ kind: AtomKind, _ title: String, _ summary: String, vault: String = "helms-ai") throws {
        try store.remember(MemoryAtom(id: id, kind: kind, title: title, summary: summary, vaultId: vault, repoSlug: "acme/shop"))
    }

    private func find(_ question: String, _ picker: Picker, kinds: Set<AtomKind>? = nil, budget: Int = 600) async -> [String] {
        await MeaningSearch(vectors: Vectors(), picker: picker)
            .search(store, query: question, lens: .auto, budgetTokens: budget, kindFilter: kinds).hits.map(\.id)
    }

    func testAMemoryWithoutASharedWordIsFound() async {
        XCTAssertEqual(store.search(query: "how do we represent money").hits.map(\.id), [])
        let found = await find("how do we represent money", Picker(["Prices"]))
        XCTAssertEqual(found, ["a"])
    }

    func testWordMatchesAreKeptAfterThePicks() async {
        let found = await find("why is the bank so slow", Picker(["Prices"]))
        XCTAssertEqual(found, ["a", "b"])
    }

    func testAMemoryWhoseFileIsGoneComesAfterTheOtherPicks() async throws {
        try store.remember(MemoryAtom(id: "gone", kind: .decision, title: "Dates only", summary: "No times.", repoSlug: "acme/shop", freshness: .orphaned))
        let found = await find("how do we represent money", Picker(["Dates", "Prices", "Receipts"]))
        XCTAssertEqual(found, ["a", "c", "gone"])
    }

    func testWithoutAModelTheResultIsTheWordSearch() async {
        let words = store.search(query: "why is the bank so slow").hits.map(\.id)
        let failed = await find("why is the bank so slow", Picker(["Prices"], fails: true))
        XCTAssertEqual(failed, words)
        let none = await find("recipe for banana bread", Picker([]))
        XCTAssertEqual(none, [])
    }

    func testCodeAndShortSearchesDontAskTheModel() async {
        let picker = Picker(["Prices"])
        for query in ["", "bank", "parseOrder", "src/shop/orders.ts is broken"] { _ = await find(query, picker) }
        XCTAssertTrue(picker.asked.isEmpty)
    }

    func testTheModelSeesOnlyWhatTheSearchMayShow() async throws {
        try remember("secret", .decision, "Client money rules", "Only for the client.", vault: "isolated-client")
        let picker = Picker(["Client", "The bank"])
        let found = await find("how do we represent money", picker, kinds: [.decision])
        XCTAssertEqual(found, [])
        XCTAssertEqual(Set(picker.asked.flatMap { $0 }.map { String($0.prefix(6)) }), ["Prices", "Receip"])
    }

    func testTheBudgetHolds() async {
        let found = await find("how do we represent money", Picker(["Prices", "Receipts", "The bank"]), budget: 1)
        XCTAssertEqual(found, [])
    }

    func testRelatedWordsPutAMemoryAmongTheCandidates() async throws {
        for number in 0..<60 { try remember("n\(number)", .decision, "Printer tray \(number)", "Paper.") }
        let picker = Picker(["Prices"])
        let found = await find("how do we represent money", picker)
        XCTAssertEqual(found, ["a"])
        XCTAssertEqual(picker.asked.first?.count, 48)
        XCTAssertTrue(picker.asked.first?.first?.hasPrefix("Prices") == true)
    }
}
