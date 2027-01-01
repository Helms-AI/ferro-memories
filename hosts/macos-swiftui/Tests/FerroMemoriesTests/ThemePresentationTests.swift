import FerroMemoriesKit
import SwiftUI
import XCTest
@testable import FerroMemories

final class ThemePresentationTests: XCTestCase {
    private func midnight() throws -> FerroThemeTokensDTO {
        let url = try XCTUnwrap(Bundle.module.url(
            forResource: "midnight-snapshot", withExtension: "json", subdirectory: "Fixtures"
        ))
        return try JSONDecoder().decode(FerroThemeTokensDTO.self, from: Data(contentsOf: url))
    }

    func testResolvedSnapshotDrivesStyleWithoutCatalogLookup() throws {
        let style = try UiThemeStyle(from: midnight())
        XCTAssertEqual(style.id, "ada.midnight")
        XCTAssertEqual(style.name, "Midnight")
        XCTAssertTrue(style.isDark)
        XCTAssertEqual(style.canvas, Color(ferroHex: "#101112"))
        XCTAssertEqual(style.accent, Color(ferroHex: "#1d4ed8"))
        XCTAssertEqual(style.info, Color(ferroHex: "#41accc"))
        XCTAssertEqual(style.radiusSm, 6)
        XCTAssertEqual(style.spaceSm, 9)
        XCTAssertNil(style.graphAnimation)
        XCTAssertEqual(style.displayFont(18), .custom("Avenir", size: 18))
        XCTAssertEqual(style.monoFont(11), .custom("Menlo", size: 11))
    }

    func testSharedAppearanceCanResumeWithoutReplacingThePreferenceWithTheDisplayedID() throws {
        let shared = try midnight()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("preferences.json")
        let store = PreferencesStore(fileURL: file, postsNotifications: false)
        let initial = ThemeSelection(preferenceID: store.current.themeId)
        XCTAssertNil(initial.overrideID)
        XCTAssertEqual(initial.style(shared: shared).id, "ada.midnight")
        let local = ThemeSelection(preferenceID: "helms")
        XCTAssertEqual(local.overrideID, "helms")
        XCTAssertEqual(local.style(shared: shared).id, "helms")
        store.update { $0.themeId = local.preferenceID }
        XCTAssertEqual(PreferencesStore(fileURL: file, postsNotifications: false).current.themeId, "helms")

        let resumed = ThemeSelection.shared
        store.update { $0.themeId = resumed.preferenceID }
        store.update { $0.trayOnlyMode = true }
        let restored = ThemeSelection(preferenceID: PreferencesStore(fileURL: file, postsNotifications: false).current.themeId)
        XCTAssertEqual(restored, .shared)
        XCTAssertEqual(restored.style(shared: shared).id, shared.id)
        XCTAssertEqual(restored.style(shared: .resolve("paper")).id, "paper")
    }

    func testUnavailableOverrideDoesNotBecomeSharedOrLoseItsID() {
        let missing = ThemeSelection(preferenceID: "unavailable")
        XCTAssertEqual(missing.preferenceID, "unavailable")
        XCTAssertNotNil(missing.overrideID)
        XCTAssertEqual(missing.style(shared: .resolve("paper")).id, "ferro")
    }
}
