@testable import FerroMemories
import FerroUIThemeKit
import SwiftUI
import XCTest

/// An installed theme changes shape, spacing, motion and fonts, not only the main colours.
final class ThemeValuesTests: XCTestCase {
    private func snapshot(
        _ tokens: String, mode: FerroThemePreferences.Mode = .dark, base: String = "ferro", motion: FerroThemePreferences.Motion = .full
    ) throws -> FerroThemeSnapshot {
        let source = """
        {"schema_version":1,"contract_id":"@ferro/theme-schema@1","id":"sample","name":"Sample","version":"1.0.0",
         "variants":[{"mode":"\(mode.rawValue)","base":"\(base)","tokens":{\(tokens)}}]}
        """
        return try FerroThemeResolver.shared.resolve(
            preferences: .init(theme: "test.sample", mode: mode, motion: motion), source: Data(source.utf8), system: .init(isDark: mode != .light)
        )
    }

    private func style(_ tokens: String, motion: FerroThemePreferences.Motion = .full) throws -> UiThemeStyle {
        UiThemeStyle(from: try snapshot(tokens, motion: motion))
    }

    func testASquareThemeHasNoRoundCornerAnywhere() throws {
        let square = try style(#""radius_sm":0,"atom_button_radius_px":0,"atom_input_radius_px":0,"atom_badge_radius_px":0"#)
        XCTAssertEqual([square.radiusSm, square.buttonRadius, square.inputRadius, square.badgeRadius], [0, 0, 0, 0])
        XCTAssertEqual(square.insideRadius, 0, "a tab inside its frame")
        XCTAssertEqual(square.smallRadius(atMost: 3), 0, "a tick box")
    }

    func testARoundThemeRoundsFramesAndKeepsSmallPartsInShape() throws {
        let round = try style(#""radius_sm":12,"atom_button_radius_px":16,"atom_input_radius_px":10,"atom_badge_radius_px":6"#)
        XCTAssertEqual([round.radiusSm, round.buttonRadius, round.inputRadius, round.badgeRadius], [12, 16, 10, 6])
        XCTAssertEqual(round.insideRadius, 11, "just inside the frame around it")
        XCTAssertEqual(round.smallRadius(atMost: 3), 3, "a tick box must not become a circle")
    }

    func testSpacingFollowsTheThemeUpToTwiceTheDefault() throws {
        func steps(_ s: UiThemeStyle) -> [CGFloat] { [s.spaceXs, s.spaceSm, s.spaceMd, s.spaceLg, s.spaceXl] }
        XCTAssertEqual(steps(try style("")), [4, 8, 12, 16, 24])
        XCTAssertEqual(steps(try style(#""space_xs":2,"space_sm":6,"space_md":10,"space_lg":20,"space_xl":40"#)), [2, 6, 10, 20, 40])
        XCTAssertEqual(steps(try style(#""space_xs":128,"space_sm":128,"space_md":128,"space_lg":128,"space_xl":128"#)), [8, 16, 24, 32, 48])
    }

    func testMotionTakesTheThemesTimeAndStopsAtZeroOrReducedMotion() throws {
        let times = #""dur_fast_ms":100,"dur_med_ms":300"#
        let moving = try style(times)
        XCTAssertEqual(moving.fastMotion, .easeOut(duration: 0.1))
        XCTAssertEqual(moving.medMotion, .easeOut(duration: 0.3))
        for still in [try style(#""dur_fast_ms":0,"dur_med_ms":0"#), try style(times, motion: .reduced)] {
            XCTAssertNil(still.fastMotion)
            XCTAssertNil(still.medMotion)
        }
    }

    func testFontsComeFromTheTheme() throws {
        let fonts = try style(#""font_sans":"Georgia","font_mono":"Menlo","font_display":"Georgia""#)
        XCTAssertEqual(fonts.bodyFont(.body, weight: .medium), .custom("Georgia", size: 13).weight(.medium))
        XCTAssertEqual(fonts.monoFont(.path), .custom("Menlo", size: 12))
        XCTAssertEqual(fonts.displayFont(.screen), .custom("Georgia", size: 20).weight(.bold))
    }

    func testColoursComeFromTheTheme() throws {
        let source = try snapshot(##""focus_ring":"#00ffaa","border_row":"#123456","bg_rail":"#050505""##)
        let (style, tokens) = (UiThemeStyle(from: source), source.tokens)
        XCTAssertEqual(style.focusRing, Color(ferroHex: "#00ffaa"))
        XCTAssertEqual(style.borderRow, Color(ferroHex: "#123456"))
        XCTAssertEqual(style.rail, Color(ferroHex: "#050505"))
        XCTAssertEqual(style.accentSoft, Color(ferroHex: tokens.accentSoft))
        XCTAssertEqual(style.warningSoft, Color(ferroHex: tokens.warningSoft))
        XCTAssertEqual(style.dangerSoft, Color(ferroHex: tokens.dangerSoft))
        XCTAssertEqual(style.terminalBg, Color(ferroHex: tokens.terminalBg))
        XCTAssertEqual(style.terminalFg, Color(ferroHex: tokens.terminalFg))
    }

    /// The engine accepts any sidebar colour, also one that hides the text on it.
    func testABackgroundThatHidesItsTextGivesWayToAReadableOne() throws {
        let source = try snapshot(##""bg_rail":"#ffffff""##)
        XCTAssertEqual(UiThemeStyle(from: source).rail, Color(ferroHex: source.tokens.bgSurface))
    }

    func testEveryOfficialThemeKeepsItsOwnBackgrounds() throws {
        for id in FerroThemeResolver.builtInIDs {
            let mode: FerroThemePreferences.Mode = id == "high-contrast" ? .highContrast : id == "paper" || id.hasSuffix("light") ? .light : .dark
            let source = try FerroThemeResolver.shared.resolve(preferences: .init(theme: id, mode: mode), system: .init(isDark: mode != .light))
            let style = UiThemeStyle(from: source)
            XCTAssertEqual(style.rail, Color(ferroHex: source.tokens.bgRail), "\(id): side panel")
            XCTAssertEqual(style.accentSoft, Color(ferroHex: source.tokens.accentSoft), "\(id): main choice")
            XCTAssertEqual(style.warningSoft, Color(ferroHex: source.tokens.warningSoft), "\(id): needs a look")
            XCTAssertEqual(style.dangerSoft, Color(ferroHex: source.tokens.dangerSoft), "\(id): forget")
        }
    }

    func testWithoutAThemeTheAppUsesTheDefaultsOfMacOS() {
        let plain = UiThemeStyle()
        XCTAssertEqual([plain.radiusSm, plain.insideRadius, plain.smallRadius(atMost: 3)], [4, 3, 3])
        XCTAssertEqual([plain.spaceXs, plain.spaceSm, plain.spaceMd, plain.spaceLg, plain.spaceXl], [4, 8, 12, 16, 24])
        XCTAssertNil(plain.fastMotion)
        XCTAssertNil(plain.medMotion)
        XCTAssertEqual(plain.rail, plain.surface)
        XCTAssertEqual(plain.focusRing, plain.accent)
        XCTAssertEqual(plain.bodyFont(.body, weight: .regular), .system(size: 13).weight(.regular))
    }
}
