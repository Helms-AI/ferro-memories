@testable import FerroMemoriesKit
import XCTest

final class AppFoldersTests: XCTestCase {
    private let home = URL(fileURLWithPath: "/h", isDirectory: true)

    // Changing these would hide the memories and keys people already have.
    func testTheNormalAppKeepsItsPlaces() {
        XCTAssertEqual(AppFolders.data(home: home, isPreview: false, dataFolder: "FerroMemories").path, "/h/.ferro-memories")
        XCTAssertEqual(BuildIdentity.bundleID, "ai.helms.ferromemories")
        XCTAssertEqual(LaunchAgentHelper.defaultLabel, "ai.helms.ferromemories.watch")
        XCTAssertEqual(FerroMemoriesConstants.dbChangedNotification, "ai.helms.ferromemories.dbchanged")
        XCTAssertEqual(SQLiteBrainStore.defaultDatabaseURL(), AppFolders.data().appendingPathComponent("brain.db"))
    }

    func testAPreviewHasItsOwnData() {
        XCTAssertEqual(
            AppFolders.data(home: home, isPreview: true, dataFolder: "ai.helms.ferromemories.preview.scan").path,
            "/h/Library/Application Support/ai.helms.ferromemories.preview.scan")
    }

    func testAPreviewLeavesAgentSettingsAlone() {
        XCTAssertNoThrow(try HarnessInstaller.refusePreview(isPreview: false))
        XCTAssertThrowsError(try HarnessInstaller.refusePreview(isPreview: true)) {
            XCTAssertEqual($0 as? HarnessInstallerError, .previewBuild)
        }
    }
}
