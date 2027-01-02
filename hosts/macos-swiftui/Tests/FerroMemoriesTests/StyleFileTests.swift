@testable import FerroMemories
import FerroUIThemeKit
import SwiftUI
import XCTest

/// The optional style file beside a theme changes the app's own views, and nothing else does.
@MainActor
final class StyleFileTests: XCTestCase {
    private static let theme = """
    {"schema_version":1,"contract_id":"@ferro/theme-schema@1","id":"sample","name":"Sample","version":"1.0.0",
     "variants":[{"mode":"dark","base":"ferro","tokens":{}}]}
    """

    private static func file(_ tokens: String, id: String = "sample") -> Data {
        Data("""
        {"schema_version":1,"contract_id":"@ferro/theme-style@1","id":"\(id)","version":"1.0.0",
         "variants":[{"mode":"dark","tokens":{\(tokens)}}]}
        """.utf8)
    }

    private func snapshot(_ tokens: String?, motion: FerroThemePreferences.Motion = .full) throws -> FerroThemeSnapshot {
        let snapshot = try FerroThemeResolver.shared.resolve(
            preferences: .init(theme: "test.sample", mode: .dark, motion: motion), source: Data(Self.theme.utf8),
            style: tokens.map { Self.file($0) }, system: .init(isDark: true)
        )
        XCTAssertEqual(snapshot.style?.status, tokens == nil ? FerroThemeStyle.Status.none : .applied, snapshot.style?.reason ?? "")
        return snapshot
    }

    private func look(_ tokens: String?, motion: FerroThemePreferences.Motion = .full) throws -> UiThemeStyle {
        UiThemeStyle(from: try snapshot(tokens, motion: motion))
    }

    // MARK: Without a style file

    func testWithoutAStyleFileEveryPartKeepsItsLook() throws {
        for id in FerroThemeResolver.builtInIDs {
            let mode: FerroThemePreferences.Mode = id == "high-contrast" ? .highContrast : id == "paper" || id.hasSuffix("light") ? .light : .dark
            let source = try FerroThemeResolver.shared.resolve(preferences: .init(theme: id, mode: mode), source: nil, style: nil, system: .init(isDark: mode == .dark))
            let look = UiThemeStyle(from: source)
            XCTAssertEqual(look, UiThemeStyle(from: try FerroThemeResolver.shared.resolve(preferences: .init(theme: id, mode: mode), system: .init(isDark: mode == .dark))), id)
            XCTAssertEqual([look.cardRadius, look.panelRadius], [look.radiusSm, look.radiusSm], id)
            XCTAssertEqual([look.borderWidth, look.controlLine, look.strongLine, look.focusWidth], [1, 1, 2, 2], id)
            XCTAssertNil(look.focusReach)
            XCTAssertEqual(look.hoverFill(or: look.surface), look.surface)
            XCTAssertEqual(look.chosenFill(or: look.elevated), look.elevated)
            XCTAssertEqual(look.over(.chosen), look)
            XCTAssertEqual(look.over(.hover), look)
            XCTAssertEqual(look.over(.overlay), look)
            XCTAssertEqual([look.chosenMark, look.chosenTick], [look.accent, look.accent])
            XCTAssertEqual(look.link, look.info)
            XCTAssertEqual(look.overlayBg, look.surface)
            XCTAssertFalse(look.changesButtons, "buttons stay as macOS draws them")
            XCTAssertEqual(look.otherLineSpacing, 0)
            XCTAssertEqual([look.lineSpacing(TextSize.lead), look.lineSpacing(TextSize.reading)], [4, 3])
            for size in TextSize.allCases { XCTAssertEqual(look.points(size), size.rawValue) }
            for size in CodeSize.allCases { XCTAssertEqual(look.points(size), size.rawValue) }
            for size in HeadingSize.allCases {
                XCTAssertEqual(look.points(size), size.rawValue)
                XCTAssertEqual([look.tracking(size), look.lineSpacing(size)], [0, 0])
            }
            XCTAssertEqual(look.iconFont(.chevron), .system(size: 9, weight: .semibold))
            XCTAssertEqual(look.labelFont(.control, weight: .medium), .system(size: 12).weight(.medium))
            XCTAssertEqual(String(look.colored(record: #"{"a":1}"#).characters), #"{"a":1}"#)
            XCTAssertEqual(look.colored(record: #"{"a":1}"#), AttributedString(#"{"a":1}"#))
        }
    }

    /// The engine works out every value, also those that the file leaves out. The app uses only the chosen ones.
    func testAValueThatTheFileLeavesOutChangesNothing() throws {
        let plain = try look(nil)
        let oneCorner = try look(#""radius_md":9"#)
        XCTAssertEqual(oneCorner.cardRadius, 9)
        XCTAssertEqual(oneCorner.panelRadius, 9, "a form is at least as round as a card")
        XCTAssertEqual(oneCorner.borderWidth, plain.borderWidth)
        XCTAssertEqual(oneCorner.points(.body), plain.points(.body))
        XCTAssertEqual(oneCorner.link, plain.link)
        XCTAssertEqual(oneCorner.over(.chosen), oneCorner)
        XCTAssertFalse(oneCorner.changesButtons)
    }

    // MARK: Shapes and lines

    func testCornersFollowTheFileAndNeverCutIntoTheText() throws {
        let round = try look(#""radius_md":18,"radius_lg":26"#)
        XCTAssertEqual([round.cardRadius, round.panelRadius], [18, 26])
        let largest = try look(#""radius_md":48,"radius_lg":48"#)
        // Text starts 10 points from the edges of a card, and 14 from those of a form.
        for (radius, inset) in [(largest.cardRadius, 10.0), (largest.panelRadius, 14.0)] {
            XCTAssertLessThan((radius - inset) * 2.0.squareRoot(), radius, "the corner of the text stays inside the curve")
        }
        XCTAssertEqual([try look(#""radius_md":0,"radius_lg":0"#).cardRadius, try look(#""radius_lg":0"#).panelRadius], [0, 0])
    }

    func testLinesFollowTheFileAndControlsKeepAnOutline() throws {
        let thick = try look(#""border_width_px":4"#), none = try look(#""border_width_px":0"#)
        XCTAssertEqual([thick.borderWidth, thick.strongLine, thick.controlLine], [4, 5, 2])
        XCTAssertEqual([none.borderWidth, none.strongLine, none.controlLine], [0, 1, 1])
    }

    func testTheFocusRingMovesOutButNotIntoTheLabel() throws {
        let ring = try look(#""focus_ring_width_px":3,"focus_ring_offset_px":1"#)
        XCTAssertEqual(ring.focusWidth, 3)
        XCTAssertEqual(ring.focusReach, 4)
        XCTAssertEqual(try look(#""focus_ring_width_px":4,"focus_ring_offset_px":4"#).focusReach, 5)
    }

    // MARK: Text

    func testTextSizesMoveTogether() throws {
        let large = try look(#""body_size_px":15,"caption_size_px":13,"code_size_px":14,"heading_size_px":26"#)
        XCTAssertEqual([large.points(.lead), large.points(.reading), large.points(.body)], [16, 15.5, 15])
        XCTAssertEqual([large.points(.detail), large.points(.caption), large.points(.note)], [13.5, 13, 12.5])
        XCTAssertEqual(large.points(.question), 18, "the search box has a fixed height")
        XCTAssertEqual(large.points(CodeSize.path), 14)
        XCTAssertEqual(large.points(HeadingSize.screen), 26)
        XCTAssertEqual(large.points(HeadingSize.section), 19.5)
    }

    func testWeightsLineHeightsAndTracking() throws {
        let look = try look(#""heading_weight":500,"label_weight":700,"icon_stroke_percent":200,"heading_tracking":"wide","heading_line_height_percent":130,"body_line_height_percent":170"#)
        XCTAssertEqual(look.displayFont(.screen), .custom("Syne", size: 20).weight(.medium))
        XCTAssertEqual(look.labelFont(.control, weight: .medium), .system(size: 12).weight(.bold))
        XCTAssertEqual(look.iconFont(.pin), .system(size: 10, weight: .bold))
        XCTAssertEqual(look.tracking(.screen), 0.8, accuracy: 0.001)
        XCTAssertEqual(look.lineSpacing(HeadingSize.screen), 2, accuracy: 0.001)
        XCTAssertEqual(look.lineSpacing(TextSize.lead), 7, accuracy: 0.001)
        XCTAssertEqual(look.otherLineSpacing, 6, accuracy: 0.001)
        XCTAssertEqual(try self.look(#""heading_tracking":"tight""#).tracking(.screen), -0.4, accuracy: 0.001)
    }

    // MARK: Colours

    func testChosenRowsTakeTheFilesColours() throws {
        let look = try look(##""selected_bg":"#dc2626","selected_fg":"#ffffff""##)
        XCTAssertEqual(look.chosenFill(or: look.elevated), Color(ferroHex: "#dc2626"))
        let chosen = look.over(.chosen)
        XCTAssertEqual(chosen.textPrimary, Color(ferroHex: "#ffffff"))
        XCTAssertEqual(chosen.textSecondary, Color(ferroHex: "#ffffff"), "gray can't be read on red")
        XCTAssertEqual(chosen.warning, Color(ferroHex: "#ffffff"))
        XCTAssertEqual(look.chosenMark, Color(ferroHex: "#dc2626"), "a loud fill needs no other mark")
        XCTAssertEqual(look.chosenTick, Color(ferroHex: "#ffffff"), "the check mark lies on the fill")
        XCTAssertEqual(try self.look(##""selected_bg":"#7a1a1a","selected_fg":"#ffffff""##).chosenMark, Color(ferroHex: "#ffffff"), "a red bar on dark red says nothing")
        XCTAssertNotEqual(look.textSecondary, chosen.textSecondary, "other rows keep their colours")
    }

    func testChosenRowsKeepTheColoursThatCanBeRead() throws {
        let look = try look(##""selected_bg":"#101010","selected_fg":"#ffffff""##)
        XCTAssertEqual(look.over(.chosen).warning, look.warning)
        XCTAssertEqual(look.chosenMark, look.accent)
    }

    func testHoverPressedLinkAndOverlay() throws {
        let look = try look(##""hover_bg":"#202020","pressed_bg":"#5a5a5a","link":"#7dd3fc","overlay_bg":"#181818""##)
        XCTAssertEqual(look.hoverFill(or: .clear), Color(ferroHex: "#202020"))
        XCTAssertEqual(look.pressedFill(or: .clear), Color(ferroHex: "#5a5a5a"))
        XCTAssertEqual(look.link, Color(ferroHex: "#7dd3fc"))
        XCTAssertEqual(look.overlayBg, Color(ferroHex: "#181818"))
        XCTAssertEqual(look.over(.hover).textSecondary, look.textPrimary, "second text can't be read while the row is pressed")
        XCTAssertTrue(look.changesButtons)
    }

    func testASavedRecordTakesTheColoursOfCode() throws {
        let look = try look(##""code_type":"#aaffaa","code_string":"#ffccaa","code_number":"#aaccff","code_keyword":"#ffaaff""##)
        let text = look.colored(record: #"{"name": "v 2", "count": 12, "sent": true}"#)
        var found: [String: Color] = [:]
        for run in text.runs { if let color = run.foregroundColor { found[String(text[run.range].characters)] = color } }
        XCTAssertEqual(found, [
            #""name""#: Color(ferroHex: "#aaffaa"), #""count""#: Color(ferroHex: "#aaffaa"), #""sent""#: Color(ferroHex: "#aaffaa"),
            #""v 2""#: Color(ferroHex: "#ffccaa"), "12": Color(ferroHex: "#aaccff"), "true": Color(ferroHex: "#ffaaff"),
        ])
    }

    // MARK: Motion

    func testMotionTakesTheCurveAndReducedMotionWins() throws {
        let tokens = #""motion_easing":"cubic-bezier(0.34, 1.45, 0.64, 1)","press_scale_percent":96,"disabled_opacity_percent":60"#
        let moving = try look(tokens)
        let seconds = Double(try snapshot(tokens).tokens.durFastMs) / 1000
        XCTAssertEqual(moving.fastMotion, .timingCurve(0.34, 1.45, 0.64, 1, duration: seconds))
        XCTAssertEqual(moving.pressScale, 0.96)
        XCTAssertEqual(moving.disabledOpacity, 0.6)
        let still = try look(tokens, motion: .reduced)
        XCTAssertNil(still.fastMotion)
        XCTAssertNil(still.medMotion)
        XCTAssertNil(still.pressScale)
        XCTAssertEqual(still.disabledOpacity, 0.6)
    }

    func testACurveThatCannotBeReadIsIgnored() {
        XCTAssertNotNil(MotionCurve(css: "cubic-bezier(0, 0, 1, 1)"))
        for text in ["ease", "cubic-bezier(0, 0, 1)", "cubic-bezier(2, 0, 1, 1)", "cubic-bezier(0, nan, 1, 1)", ""] { XCTAssertNil(MotionCurve(css: text), text) }
    }

    // MARK: The file while the app runs

    func testAddingChangingBreakingAndDeletingTheFileUpdatesTheLook() async throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let themes = home.appending(path: "themes"), style = themes.appending(path: "test.sample.ferro-style.json")
        try FileManager.default.createDirectory(at: themes, withIntermediateDirectories: true)
        try Data(Self.theme.utf8).write(to: themes.appending(path: "test.sample.ferro-theme.json"))
        try JSONEncoder().encode(FerroThemePreferences(theme: "test.sample", mode: .dark)).write(to: home.appending(path: "appearance.json"))
        let appearance = AppAppearance(selection: .shared, home: home)
        try XCTSkipIf(FerroThemeSystem.current.highContrast, "macOS asks for high contrast, which this theme lacks")
        let plain = appearance.style
        XCTAssertEqual(plain.id, "test.sample")
        XCTAssertNil(appearance.styleProblem)

        try Self.file(#""radius_md":18"#).write(to: style, options: .atomic)
        try await waitUntil { appearance.style.cardRadius == 18 }
        try Self.file(#""radius_md":7"#).write(to: style, options: .atomic)
        try await waitUntil { appearance.style.cardRadius == 7 }
        XCTAssertNil(appearance.styleProblem)

        for (broken, words) in [
            (Self.file(#""radius_md":7"#, id: "other"), "another theme or version"), (Data("{".utf8), "has a mistake"),
            (Self.file(##""selected_bg":"#ffffff","selected_fg":"#fefefe""##), "hard to read"),
        ] {
            try broken.write(to: style, options: .atomic)
            try await waitUntil { appearance.styleProblem?.sentence.contains(words) == true }
            XCTAssertEqual(appearance.styleProblem?.detail.isEmpty, false)
            XCTAssertNil(appearance.lastError, "the theme itself is fine")
            XCTAssertEqual(appearance.style, plain)
        }
        try FileManager.default.removeItem(at: style)
        try await waitUntil { appearance.styleProblem == nil }
        XCTAssertEqual(appearance.style, plain)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition(), "Timed out waiting for the new look")
    }

    // MARK: One place for sizes and colours

    func testViewsNameNoTextSizeLineWidthOrColour() throws {
        let literals = [#/\.system\(size:/#, #/\.custom\("/#, #/lineWidth: [0-9]/#, #/Color\((?:red|white|hue|\.)/#, #/Color\.(?:red|orange|blue|gray|black)/#, #/lineSpacing\([0-9]/#, #/Font\([0-9.]+[,)]/#]
        for (name, source) in try Self.sources() where name != "DesignSystem.swift" && name != "StyleChoices.swift" {
            for literal in literals {
                for match in source.matches(of: literal) { XCTFail("\(name) has its own \(match.output). Take it from the theme.") }
            }
        }
    }

    nonisolated static func sources() throws -> [(String, String)] {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Sources/FerroMemories")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        XCTAssertFalse(files.isEmpty)
        return try files.map { ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8)) }
    }
}
