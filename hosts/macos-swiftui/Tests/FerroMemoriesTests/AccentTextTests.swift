@testable import FerroMemories
import FerroUIThemeKit
import SwiftUI
import XCTest

/// Small words never use the plain accent. In dark Ferro it is too dark to read at that size.
@MainActor
final class AccentTextTests: XCTestCase {
    func testAccentTextIsReadableInEveryBuiltInTheme() throws {
        for id in FerroThemeResolver.builtInIDs {
            for mode in [FerroThemePreferences.Mode.dark, .light, .highContrast] {
                let snapshot = try FerroThemeResolver.shared.resolve(preferences: .init(theme: id, mode: mode), system: .init(isDark: mode == .dark))
                XCTAssertEqual(UiThemeStyle(from: snapshot).accentText, Color(ferroHex: snapshot.accentText), "\(id) \(mode)")
                for (name, ground) in [("page", snapshot.tokens.bgCanvas), ("panel", snapshot.tokens.bgSurface), ("raised panel", snapshot.tokens.bgElevated)] {
                    XCTAssertGreaterThanOrEqual(Contrast.ratio(snapshot.accentText, ground), 4.5, "accent text on the \(name) in \(id) \(mode)")
                }
            }
        }
    }

    func testDarkFerroUsesCoralForWordsAndKeepsItsRedAccent() throws {
        let style = UiThemeStyle(from: try FerroThemeResolver.shared.resolve(preferences: .init(theme: "ferro", mode: .dark), system: .init(isDark: true)))
        XCTAssertEqual(style.accentText, Color(ferroHex: "#ff978b"))
        XCTAssertEqual(style.accent, Color(ferroHex: "#dc2626"))
        XCTAssertEqual(UiThemeStyle().accentText, Color(nsColor: .linkColor))
    }

    func testNoSmallTextUsesThePlainAccent() throws {
        for (name, source) in try StyleFileTests.sources() {
            for line in Self.smallAccentText(in: source) { XCTFail("\(name):\(line) draws small text in the plain accent. Use theme.accentText.") }
        }
    }

    func testTheCheckTellsSmallTextFromIconsAndTheWordmark() {
        for source in [
            #"Text("Sync").foregroundStyle(theme.accent)"#,
            "Text(\n  label\n)\n.font(theme.bodyFont(.note, weight: .regular))\n.foregroundStyle(busy ? theme.textMuted : theme.accent)",
            "styled[range].foregroundColor = theme.accent",
        ] { XCTAssertEqual(Self.smallAccentText(in: source).count, 1, source) }
        for source in [
            #"Text("Sync").foregroundStyle(theme.accentText)"#, #"Text("Go").foregroundStyle(theme.accentFg).background(theme.accent)"#,
            "Text(name)\nImage(systemName: icon)\n.foregroundStyle(theme.accent)", "Text(\"MEMORIES\")\n.foregroundStyle(theme.accent)",
        ] { XCTAssertEqual(Self.smallAccentText(in: source), [], source) }
    }

    /// Line numbers where a word takes the plain accent. It doesn't follow a colour that a helper returns.
    private static func smallAccentText(in source: String) -> [Int] {
        let usesAccent = #/foreground(?:Style|Color)(?:(?!\)\.)[^\n])*?theme\.accent(?![A-Za-z])/#
        let view = #/(?:^|[^A-Za-z])(?<kind>Text|Label|Link|Button|Image)\(/#
        return source.matches(of: usesAccent).compactMap { match in
            let before = source[..<match.range.lowerBound]
            let line = before.count { $0 == "\n" } + 1
            if match.output.hasPrefix("foregroundColor =") { return line }
            guard let owner = before.matches(of: view).last, owner.output.kind != "Image" else { return nil }
            // The second half of the wordmark keeps the accent.
            return before[owner.output.kind.startIndex...].hasPrefix(#"Text("MEMORIES")"#) ? nil : line
        }
    }
}
