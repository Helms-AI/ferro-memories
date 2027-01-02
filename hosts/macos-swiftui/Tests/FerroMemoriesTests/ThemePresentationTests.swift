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
            XCTAssertEqual(style.displayFont(.title), .custom("Syne", size: 18).weight(.bold), "the first font of the theme's list")
            XCTAssertEqual(style.monoFont(.path), .custom("IBM Plex Mono", size: 12))
            XCTAssertEqual(style.bodyFont(.body, weight: .semibold), .system(size: 13).weight(.semibold))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: files.home.path))
    }

    func testEveryTextOnTheHomeScreenIsReadableInEveryTheme() throws {
        func light(_ hex: String) -> Double {
            let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
            let parts = [16, 8, 0].map { shift -> Double in
                let c = Double((value >> UInt32(shift)) & 0xFF) / 255
                return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
        }
        for id in FerroThemeResolver.builtInIDs {
            let t = try FerroThemeResolver.shared.resolve(preferences: .init(theme: id, mode: .dark), system: .current).tokens
            let pairs: [(String, String, String)] = [
                ("title on a chosen row", t.textPrimary, t.bgElevated), ("summary on the list", t.textSecondary, t.bgCanvas),
                ("summary on a chosen row", t.textSecondary, t.bgElevated), ("facts", t.textSecondary, t.bgSurface),
                ("reason on the list", t.warning, t.bgCanvas), ("reason on a chosen row", t.warning, t.bgElevated),
                ("cited file", t.info, t.bgSurface), ("main button", t.accentFg, t.accent),
            ]
            for (name, text, ground) in pairs {
                let (a, b) = (light(text), light(ground))
                let ratio = (max(a, b) + 0.05) / (min(a, b) + 0.05)
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(id): \(name) is \(String(format: "%.2f", ratio)):1")
            }
        }
    }

    func testAFontListUsesTheFirstFontThisMacHas() {
        let installed: Set<String> = ["Syne", "Menlo"]
        func family(_ list: String) -> String? { FontList.family(in: list, isInstalled: installed.contains) }
        XCTAssertEqual(family("\"Syne\", -apple-system, sans-serif"), "Syne")
        XCTAssertEqual(family("'Missing Sans', Menlo, monospace"), "Menlo")
        XCTAssertEqual(family("Syne"), "Syne")
        XCTAssertNil(family("-apple-system, BlinkMacSystemFont, \"Segoe UI\", Menlo"), "the system font comes first")
        XCTAssertNil(family("Missing Sans"))
        XCTAssertNil(family(""))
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
        XCTAssertNil(style.medMotion)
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
