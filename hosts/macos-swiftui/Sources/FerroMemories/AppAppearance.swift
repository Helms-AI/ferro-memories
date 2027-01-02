import Combine
import FerroUIThemeKit
import Foundation
import Observation

/// Keep the preference ID distinct from the visible variant and any temporary fallback.
struct ThemeSelection: Equatable, Sendable {
    static let shared = ThemeSelection(preferenceID: "system")
    let preferenceID: String

    var localPreferences: FerroThemePreferences? {
        guard self != .shared else { return nil }
        // Use Cobalt for the legacy Helms swatch without rewriting the saved ID.
        let id = preferenceID == "helms" ? "cobalt" : preferenceID
        let mode: FerroThemePreferences.Mode = switch id {
        case "ferro-light", "paper", "cobalt-light": .light
        case "high-contrast": .highContrast
        case "ferro", "obsidian", "cobalt": .dark
        default: .system
        }
        return .init(theme: id, mode: mode)
    }
}

/// Why the style file of a theme is not in use.
struct StyleProblem: Equatable, Sendable {
    /// For everyone.
    let sentence: String
    /// For the author of the theme, as the engine says it.
    let detail: String

    init?(_ style: FerroThemeStyle) {
        switch style.status {
        case .none, .applied: return nil
        case .mismatch: sentence = "Its style file belongs to another theme or version, so it isn't used."
        case .invalid: sentence = "Its style file has a mistake, so it isn't used."
        case .contrastFailed: sentence = "Its style file makes something hard to read, so it isn't used."
        }
        detail = style.reason
    }
}

/// The app model owns one reader across windows. Only explicit local choices are saved.
@MainActor
@Observable
final class AppAppearance {
    private(set) var selection: ThemeSelection
    private(set) var style = UiThemeStyle()
    private(set) var lastError: FerroThemeError?
    /// Set if the theme has a style file that is not in use. The theme itself is fine.
    private(set) var styleProblem: StyleProblem?
    private let reader: FerroThemeReader?
    @ObservationIgnored private var updates: AnyCancellable?

    init(selection: ThemeSelection, home: URL? = nil) {
        self.selection = selection
        reader = try? FerroThemeReader(home: home, override: selection.localPreferences)
        guard let reader else {
            lastError = .engineUnavailable
            return
        }
        updates = reader.$snapshot.combineLatest(reader.$lastError).sink { [weak self] snapshot, error in
            self?.style = UiThemeStyle(from: snapshot)
            self?.lastError = error
            self?.styleProblem = snapshot.style.flatMap(StyleProblem.init)
        }
    }

    func select(_ selection: ThemeSelection) {
        guard self.selection != selection else { return }
        self.selection = selection
        reader?.override = selection.localPreferences
    }

    // Resolve each swatch just once, independently of the current system appearance.
    static let presets: [UiThemeStyle] = FerroThemeResolver.builtInIDs.compactMap { id in
        guard let preferences = ThemeSelection(preferenceID: id).localPreferences,
              let snapshot = try? FerroThemeResolver.shared.resolve(
                  preferences: preferences, system: .init(isDark: true)
              ) else { return nil }
        return UiThemeStyle(from: snapshot)
    }
}
