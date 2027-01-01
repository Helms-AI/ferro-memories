import FerroMemoriesKit
import FerroUIThemeKit
import SwiftUI
import XCTest
@testable import FerroMemories

private struct ThemeFiles {
    let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    var preferences: URL { home.appending(path: "appearance.json") }
    var installed: URL { home.appending(path: "themes/ada.midnight.ferro-theme.json") }

    func installMidnight() throws {
        try FileManager.default.createDirectory(at: installed.deletingLastPathComponent(), withIntermediateDirectories: true)
        let url = try XCTUnwrap(Bundle.module.url(
            forResource: "midnight.ferro-theme", withExtension: "json", subdirectory: "Fixtures"
        ))
        try Data(contentsOf: url).write(to: installed, options: .atomic)
        let selection = FerroThemePreferences(theme: "ada.midnight", mode: .dark, density: .compact, motion: .reduced)
        try JSONEncoder().encode(selection).write(to: preferences, options: .atomic)
    }
}

@MainActor
final class ThemePresentationTests: XCTestCase {
    func testAllOfficialPalettesMatchTheInstalledEngine() throws {
        XCTAssertEqual(AppAppearance.presets.map(\.id), FerroThemeResolver.builtInIDs)
        let files = ThemeFiles()
        for id in FerroThemeResolver.builtInIDs {
            let mode: FerroThemePreferences.Mode = switch id {
            case "ferro-light", "paper", "cobalt-light": .light
            case "high-contrast": .highContrast
            default: .dark
            }
            let resolved = try FerroThemeResolver.shared.resolve(
                preferences: .init(theme: id, mode: mode), system: .current
            )
            let appearance = AppAppearance(selection: .init(preferenceID: id), home: files.home)
            let style = appearance.style
            XCTAssertEqual(style.id, resolved.id)
            XCTAssertEqual(style.name, resolved.name)
            XCTAssertEqual(style.isDark, resolved.mode != .light)
            XCTAssertEqual(style.canvas, Color(ferroHex: resolved.tokens.bgCanvas))
            XCTAssertEqual(style.accent, Color(ferroHex: resolved.tokens.accent))
            XCTAssertEqual(style.info, Color(ferroHex: resolved.tokens.info))
            XCTAssertEqual(style.radiusSm, CGFloat(resolved.tokens.radiusSm))
            XCTAssertEqual(style.spaceSm, CGFloat(resolved.tokens.spaceSm))
            XCTAssertEqual(style.displayFont(18), .custom(resolved.tokens.fontDisplay, size: 18))
            XCTAssertEqual(style.monoFont(11), .custom(resolved.tokens.fontMono, size: 11))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: files.home.path))
    }

    func testMidnightThenLocalOverrideAndExplicitReturnToShared() throws {
        let files = ThemeFiles()
        defer { try? FileManager.default.removeItem(at: files.home) }
        try files.installMidnight()
        let original = try Data(contentsOf: files.preferences)
        let source = try Data(contentsOf: files.installed)
        let file = files.home.appending(path: "local.json")
        let store = PreferencesStore(fileURL: file, postsNotifications: false)
        let appearance = AppAppearance(selection: .init(preferenceID: store.current.themeId), home: files.home)
        XCTAssertEqual(appearance.selection, .shared)
        let style = appearance.style
        XCTAssertEqual(style.id, "ada.midnight")
        XCTAssertEqual(style.name, "Midnight")
        XCTAssertNil(style.graphAnimation)
        if !FerroThemeSystem.current.highContrast {
            XCTAssertEqual(style.accent, Color(ferroHex: "#1d4ed8"))
            XCTAssertEqual(style.radiusSm, 6)
        }

        appearance.select(.init(preferenceID: "helms"))
        store.update { $0.themeId = appearance.selection.preferenceID }
        let saved = PreferencesStore(fileURL: file, postsNotifications: false).current
        XCTAssertEqual(saved.themeId, "helms")
        let relaunched = AppAppearance(selection: .init(preferenceID: saved.themeId), home: files.home)
        XCTAssertEqual(relaunched.style.id, FerroThemeSystem.current.highContrast ? "high-contrast" : "cobalt")
        relaunched.select(.shared)
        store.update { $0.themeId = relaunched.selection.preferenceID }
        store.update { $0.trayOnlyMode = true }
        XCTAssertEqual(PreferencesStore(fileURL: file, postsNotifications: false).current.themeId, "system")
        XCTAssertEqual(relaunched.style, style)
        XCTAssertEqual(try Data(contentsOf: files.preferences), original)
        XCTAssertEqual(try Data(contentsOf: files.installed), source)
    }

    func testReaderObservesAtomicChangesAndKeepsLastValidAppearance() async throws {
        let files = ThemeFiles()
        defer { try? FileManager.default.removeItem(at: files.home) }
        try FileManager.default.createDirectory(at: files.home, withIntermediateDirectories: true)
        let appearance = AppAppearance(selection: .shared, home: files.home)
        try files.installMidnight()
        try await waitUntil { appearance.style.id == "ada.midnight" }
        let original = appearance.style
        try Data("{}".utf8).write(to: files.installed, options: .atomic)
        try await waitUntil { appearance.lastError == .invalidTheme }
        XCTAssertEqual(appearance.style, original)
        try files.installMidnight()
        try await waitUntil { appearance.lastError == nil }
        let paper = FerroThemePreferences(theme: "paper", mode: .light)
        try JSONEncoder().encode(paper).write(to: files.preferences, options: .atomic)
        let expected = try FerroThemeResolver.shared.resolve(preferences: paper, system: .current)
        try await waitUntil { appearance.style.id == expected.id }
        XCTAssertEqual(appearance.selection, .shared)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(condition(), "Timed out waiting for appearance change")
    }

    func testMissingAndInvalidPreferencesUseSystemFallbackWithoutRewritingFiles() throws {
        let files = ThemeFiles()
        defer { try? FileManager.default.removeItem(at: files.home) }
        let fallback = try FerroThemeResolver.shared.fallback(system: .current)
        let missing = AppAppearance(selection: .shared, home: files.home)
        XCTAssertNil(missing.lastError)
        XCTAssertEqual(missing.style.id, fallback.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: files.home.path))
        try files.installMidnight()
        let invalid = Data("{}".utf8)
        try invalid.write(to: files.installed, options: .atomic)
        let badTheme = AppAppearance(selection: .shared, home: files.home)
        XCTAssertEqual(badTheme.lastError, .invalidTheme)
        XCTAssertEqual(badTheme.style.id, fallback.id)
        XCTAssertEqual(try Data(contentsOf: files.installed), invalid)
        try invalid.write(to: files.preferences, options: .atomic)
        let badPreferences = AppAppearance(selection: .shared, home: files.home)
        XCTAssertEqual(badPreferences.lastError, .invalidPreferences)
        XCTAssertEqual(badPreferences.style.id, fallback.id)
        XCTAssertEqual(try Data(contentsOf: files.preferences), invalid)
        let unavailable = AppAppearance(selection: .init(preferenceID: "unavailable"), home: files.home)
        XCTAssertEqual(unavailable.selection.preferenceID, "unavailable")
        XCTAssertEqual(unavailable.style.id, fallback.id)
    }
}
