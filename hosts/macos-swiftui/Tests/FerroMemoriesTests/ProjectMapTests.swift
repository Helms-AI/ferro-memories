@testable import FerroMemories
import FerroMemoriesKit
import XCTest

final class ProjectMapTests: XCTestCase {
    private func memory(_ title: String, _ paths: [String], repo: String = "acme/shop", _ freshness: FreshnessState = .fresh) -> MemoryAtom {
        MemoryAtom(id: title, kind: .decision, title: title, summary: "S", repoSlug: repo, validAsOfCommit: "aaa", citedPaths: paths, freshness: freshness)
    }

    private let files = ["README.md", "src/cart.ferro", "src/tax.ferro", "src/types.ferro", "docs/a.md", "docs/b.md", "web/app.ts"]

    private func map(_ atoms: [MemoryAtom], files: [String]? = nil, filter: ProjectMap.Filter = .all, selected: String? = nil) -> ProjectMap {
        ProjectMap(atoms: atoms, project: "acme/shop", trackedFiles: files ?? self.files, filter: filter, selectedPath: selected)
    }

    func testEachFileShowsItsOwnMemories() {
        let shown = map([memory("Cents", ["src/cart.ferro"]), memory("Rates", ["src/tax.ferro", "src/cart.ferro"])])
        XCTAssertEqual(shown.folders.map(\.path), ["src"])
        XCTAssertEqual(shown.folders[0].files.map(\.name), ["cart.ferro", "tax.ferro"], "the file with most memories comes first")
        XCTAssertEqual(shown.folders[0].files[0].memories.map(\.title), ["Cents", "Rates"])
        XCTAssertEqual(shown.folders[0].coverage, "2 of 3 files")
        XCTAssertEqual(shown.headline, "Agents know something about 2 of 7 files")
    }

    func testOutdatedMemoriesComeFirstAndAreCounted() {
        let shown = map([memory("Fine", ["src/cart.ferro"]), memory("Fine too", ["src/cart.ferro"]), memory("Old", ["web/app.ts"], .drifted), memory("Gone", ["docs/old.md"], .orphaned)])
        XCTAssertEqual(shown.folders.map(\.path), ["docs", "web", "src"])
        XCTAssertEqual(shown.outdated, "2 files have a memory that needs a look.")
        XCTAssertEqual(shown.folders[0].files[0].needsLook, 1)
        XCTAssertEqual(shown.headline, "Agents know something about 2 of 7 files", "a deleted file is on the map, but it isn't one of the 7")
        XCTAssertEqual(map([memory("Fine", ["src/cart.ferro"])]).outdated, "Every memory is up to date.")
    }

    func testFoldersWithoutMemoriesAreNamedLargestFirst() {
        let shown = map([memory("Cents", ["src/cart.ferro"])])
        XCTAssertEqual(shown.unknown.map(\.path), ["docs", "", "web"])
        XCTAssertEqual(shown.unknown.map(\.fileCount), [2, 1, 1])
        XCTAssertEqual(ProjectMap.folderName(""), "Top folder")
    }

    func testOtherProjectsStayOffTheMap() {
        let shown = map([memory("Cents", ["src/cart.ferro"]), memory("Elsewhere", ["src/cart.ferro"], repo: "acme/pay")])
        XCTAssertEqual(shown.folders.flatMap(\.files).flatMap(\.memories).map(\.title), ["Cents"])
    }

    func testMemoriesWithoutAFileAreNotLost() {
        let shown = map([memory("Use make", []), memory("Cents", ["src/cart.ferro"])])
        XCTAssertEqual(shown.withoutFile.map(\.title), ["Use make"])
    }

    func testTheFilterKeepsOnlyFilesThatNeedALook() {
        let shown = map([memory("Fine", ["src/cart.ferro"]), memory("Old", ["src/tax.ferro"], .drifted), memory("Use make", [])], filter: .needsLook)
        XCTAssertEqual(shown.folders.flatMap(\.files).map(\.name), ["tax.ferro"])
        XCTAssertTrue(shown.unknown.isEmpty && shown.withoutFile.isEmpty)
        XCTAssertEqual(shown.folders[0].coverage, "2 of 3 files", "the filter doesn't change what agents know")
    }

    func testTheSamePathWrittenTwoWaysIsOneFile() {
        let shown = map([memory("A", ["./src/cart.ferro"]), memory("B", ["src/cart.ferro", "src/cart.ferro"])])
        XCTAssertEqual(shown.folders.flatMap(\.files).map(\.path), ["src/cart.ferro"])
        XCTAssertEqual(shown.folders[0].files[0].memories.count, 2)
    }

    func testWithoutAFileListItSaysOnlyWhatItKnows() {
        let shown = map([memory("Cents", ["src/cart.ferro"])], files: [])
        XCTAssertEqual(shown.headline, "Agents know something about 1 file")
        XCTAssertEqual(shown.folders[0].coverage, "1 file")
    }

    func testAnEmptyMapSaysHowItFills() {
        let shown = map([memory("Everywhere", [])], files: [])
        XCTAssertEqual(shown.headline, "Nothing on the map yet")
        XCTAssertEqual(shown.outdated, "A memory appears here when it names a file.")
    }

    func testAnOpenFileClosesWhenItLeavesTheMap() {
        let atoms = [memory("Cents", ["src/cart.ferro"])]
        XCTAssertNil(map(atoms).selected, "nothing is open until the person chooses")
        XCTAssertEqual(map(atoms, selected: "src/cart.ferro").selected?.name, "cart.ferro")
        XCTAssertNil(map(atoms, filter: .needsLook, selected: "src/cart.ferro").selected)
    }

    func testTheProjectWithMostMemoriesOpensWhenNoneIsOpen() {
        let atoms = [memory("A", [], repo: "acme/pay"), memory("B", [], repo: "acme/shop"), memory("C", [], repo: "acme/shop"), memory("D", [], repo: "")]
        XCTAssertEqual(ProjectMap.projects(in: atoms, open: "/"), ["acme/shop", "acme/pay"])
        XCTAssertEqual(ProjectMap.projects(in: atoms, open: "acme/new"), ["acme/new", "acme/shop", "acme/pay"])
    }

    func testADeletedFileSaysSo() {
        let shown = map([memory("Gone", ["docs/old.md"], .orphaned), memory("New", ["docs/new.md"]), memory("Old", ["docs/a.md"], .drifted)])
        let captions = Dictionary(uniqueKeysWithValues: shown.folders[0].files.map { ($0.name, $0.caption) })
        XCTAssertEqual(captions, ["old.md": "Deleted, 1 memory to check", "new.md": "1 memory", "a.md": "1 memory to check"])
    }

    func testFoldersFillTheShorterColumnInReadingOrder() {
        let atoms = (1...6).map { memory("M\($0)", ["big/\($0).ferro"]) } + [memory("A", ["a/x.ferro"]), memory("B", ["b/x.ferro"]), memory("C", ["c/x.ferro"])]
        let shown = map(atoms, files: [])
        XCTAssertEqual(shown.columns(2).map { $0.map(\.path) }, [["big"], ["a", "b", "c"]])
        XCTAssertEqual(shown.columns(1).map { $0.map(\.path) }, [["big", "a", "b", "c"]])
    }
}
