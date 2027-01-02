@testable import FerroMemoriesKit
import XCTest

/// What the Assistant says. It quotes memories and never makes up an answer.
final class AssistantAnswerTests: XCTestCase {
    private var folder = URL(fileURLWithPath: "/")
    private var store: BrainStore!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("fm_answer_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = BrainStore(persistenceURL: folder.appendingPathComponent("brain.db"), seedDemoData: false)
    }

    override func tearDownWithError() throws {
        store = nil
        try FileManager.default.removeItem(at: folder)
    }

    private func remember(_ id: String, _ title: String, _ summary: String) throws -> MemoryAtom {
        try store.remember(MemoryAtom(id: id, kind: .decision, title: title, summary: summary, repoSlug: "helms-ai/shop", citedPaths: ["src/\(id).ferro"]))
    }

    private func answer(_ question: String, found: SearchResponse? = nil) -> MemoryDialogueResponse {
        MemoryDialogueEngine.answer(question: question, store: store, found: found)
    }

    func testAQuestionAboutTheProjectIsNeverTakenForOneAboutTheMemories() throws {
        _ = try remember("a", "Remove a user with the admin command", "Run admin remove and then clean the cache.")
        for question in ["how do I remove a user", "how do I clean the cache", "what is the status of a user", "which policy does the admin command follow"] {
            XCTAssertNil(MemoryDialogueEngine.topic(of: question), question)
            XCTAssertEqual(answer(question).headline, "Remove a user with the admin command", question)
        }
    }

    func testTheOfferedQuestionsAreAboutTheMemories() {
        XCTAssertEqual(["What did you learn?", "Any noise to clean?", "How are you tuning?", "Are there duplicate memories?"].map(MemoryDialogueEngine.topic(of:)), [.newest, .noise, .ranking, .noise])
    }

    func testTheAnswerIsTheMemoryInItsOwnWords() throws {
        _ = try remember("a", "Prices are whole cents", "Store every price as i64 cents.")
        let reply = answer("why are prices cents")
        XCTAssertEqual(reply.headline, "Prices are whole cents")
        XCTAssertEqual(reply.body, "Store every price as i64 cents.")
        XCTAssertEqual(reply.citations.map(\.atomId), ["a"])
    }

    func testMemoriesFoundByMeaningAreUsed() throws {
        let price = try remember("a", "Prices are whole cents", "Store every price as i64 cents.")
        XCTAssertEqual(answer("how do we represent money").headline, "I don't know that yet")
        let found = store.search(query: "prices", lens: .auto)
        XCTAssertEqual(answer("how do we represent money", found: found).headline, price.title)
    }

    func testAnOutdatedMemoryComesWithAWarning() {
        XCTAssertEqual(MemoryDialogueEngine.caution(.fresh), nil)
        XCTAssertEqual(MemoryDialogueEngine.caution(.drifted), "Its files have changed since. Check it before you rely on it.")
        XCTAssertEqual(MemoryDialogueEngine.caution(.orphaned), "Its files are gone. Check it before you rely on it.")
    }

    func testNothingFoundSaysWhatToDo() {
        let reply = answer("where is the coffee machine")
        XCTAssertEqual(reply.headline, "I don't know that yet")
        XCTAssertEqual(reply.body, "No memory answers this. Save the answer as a memory, and I can find it next time.")
    }

    func testNoSentenceUsesInternalWords() throws {
        _ = try remember("a", "Prices are whole cents", "Store every price as i64 cents.")
        var texts = MemoryDialogueEngine.buildInitialBriefing(store: store).map { $0.headline + " " + $0.body }
        for question in ["What did you learn?", "Any noise to clean?", "How are you tuning?"] {
            let reply = answer(question)
            texts.append(reply.headline + " " + reply.body)
        }
        texts += MemoryDialogueEngine.narrateLiveDelta(previousAtomIds: [], previousIngestIds: [], previousQuarantineCount: 0, previousPolicyRevision: -1, store: store).map { $0.headline + " " + $0.body }
        for word in ["Policy", "CTR", "salience", "atom", "promoted", "Quarantine", "grounded", "engine", "fail-closed", "(s)", "harness", "signal"] {
            for text in texts { XCTAssertFalse(text.localizedCaseInsensitiveContains(word), "\(word): \(text)") }
        }
    }
}
