import AppKit
import CoreText
import SwiftUI

// MARK: - Bundled OFL Font Registration

enum ThemeFonts {
    nonisolated(unsafe) private static var registered = false

    static func registerBundledFonts() {
        guard !registered else { return }
        registered = true
        for name in ["Syne-Bold", "IBMPlexMono-Regular"] {
            if let url = Bundle.module.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }
}

// MARK: - Official @ferro/theme@1 Palettes (6 Swappable Themes)

struct FerroThemeTokensDTO: Decodable, Sendable, Equatable, Identifiable {
    let id: String
    let name: String
    let isDark: Bool
    let bgCanvas: String
    let bgSurface: String
    let bgElevated: String
    let borderSubtle: String
    let borderStrong: String
    let textPrimary: String
    let textSecondary: String
    let textMuted: String
    let accent: String
    let accentFg: String
    let success: String
    let warning: String
    let danger: String

    static let catalog: [FerroThemeTokensDTO] = [
        FerroThemeTokensDTO(id: "ferro", name: "Ferro", isDark: true, bgCanvas: "#0b0d12", bgSurface: "#131720", bgElevated: "#1c212e", borderSubtle: "#272e3f", borderStrong: "#3e4860", textPrimary: "#f1f5f9", textSecondary: "#a1adbf", textMuted: "#7c879b", accent: "#dc2626", accentFg: "#ffffff", success: "#34d399", warning: "#fbbf24", danger: "#f87171"),
        FerroThemeTokensDTO(id: "ferro-light", name: "Ferro Light", isDark: false, bgCanvas: "#f8fafc", bgSurface: "#ffffff", bgElevated: "#f1f5f9", borderSubtle: "#e2e8f0", borderStrong: "#94a3b8", textPrimary: "#0f172a", textSecondary: "#475569", textMuted: "#64748b", accent: "#b91c1c", accentFg: "#ffffff", success: "#15803d", warning: "#b45309", danger: "#b91c1c"),
        FerroThemeTokensDTO(id: "obsidian", name: "Obsidian", isDark: true, bgCanvas: "#0b0f17", bgSurface: "#121826", bgElevated: "#1b2436", borderSubtle: "#243047", borderStrong: "#3b4c6e", textPrimary: "#e6edf3", textSecondary: "#9fb0c8", textMuted: "#7c8ea8", accent: "#38bdf8", accentFg: "#08121f", success: "#34d399", warning: "#fbbf24", danger: "#f87171"),
        FerroThemeTokensDTO(id: "paper", name: "Paper", isDark: false, bgCanvas: "#f8fafc", bgSurface: "#ffffff", bgElevated: "#f1f5f9", borderSubtle: "#e2e8f0", borderStrong: "#94a3b8", textPrimary: "#0f172a", textSecondary: "#475569", textMuted: "#64748b", accent: "#1d4ed8", accentFg: "#ffffff", success: "#15803d", warning: "#b45309", danger: "#b91c1c"),
        FerroThemeTokensDTO(id: "helms", name: "Helms", isDark: true, bgCanvas: "#090d16", bgSurface: "#111827", bgElevated: "#1c2538", borderSubtle: "#263248", borderStrong: "#3f5273", textPrimary: "#f1f5f9", textSecondary: "#a5b4cf", textMuted: "#7b8ba6", accent: "#60a5fa", accentFg: "#07101f", success: "#22c55e", warning: "#f59e0b", danger: "#ef4444"),
        FerroThemeTokensDTO(id: "high-contrast", name: "High Contrast", isDark: true, bgCanvas: "#000000", bgSurface: "#0a0a0a", bgElevated: "#161616", borderSubtle: "#767676", borderStrong: "#ffffff", textPrimary: "#ffffff", textSecondary: "#e5e5e5", textMuted: "#cccccc", accent: "#ffd400", accentFg: "#000000", success: "#4ade80", warning: "#fde047", danger: "#ff6b6b"),
    ]

    static func resolve(_ id: String) -> FerroThemeTokensDTO {
        catalog.first { $0.id == id } ?? catalog[0]
    }
}

struct UiThemeStyle: Sendable, Equatable {
    let id: String
    let name: String
    let isDark: Bool
    let canvas: Color
    let surface: Color
    let elevated: Color
    let borderSubtle: Color
    let borderStrong: Color
    let textPrimary: Color
    let textSecondary: Color
    let textMuted: Color
    let accent: Color
    let accentFg: Color
    let success: Color
    let warning: Color
    let danger: Color
    let info: Color
    let radiusSm: CGFloat
    let radiusMd: CGFloat

    init(from dto: FerroThemeTokensDTO) {
        id = dto.id
        name = dto.name
        isDark = dto.isDark
        canvas = Color(ferroHex: dto.bgCanvas)
        surface = Color(ferroHex: dto.bgSurface)
        elevated = Color(ferroHex: dto.bgElevated)
        borderSubtle = Color(ferroHex: dto.borderSubtle)
        borderStrong = Color(ferroHex: dto.borderStrong)
        textPrimary = Color(ferroHex: dto.textPrimary)
        textSecondary = Color(ferroHex: dto.textSecondary)
        textMuted = Color(ferroHex: dto.textMuted)
        accent = Color(ferroHex: dto.accent)
        accentFg = Color(ferroHex: dto.accentFg)
        success = Color(ferroHex: dto.success)
        warning = Color(ferroHex: dto.warning)
        danger = Color(ferroHex: dto.danger)
        info = Color(ferroHex: dto.isDark ? "#60a5fa" : "#1d4ed8")
        radiusSm = dto.id == "high-contrast" ? 2 : 4
        radiusMd = dto.id == "high-contrast" ? 4 : 8
    }

    func displayFont(_ size: CGFloat) -> Font { .custom("Syne", size: size) }
    func monoFont(_ size: CGFloat) -> Font { .custom("IBM Plex Mono", size: size) }
}

extension Color {
    init(ferroHex hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }
}

private struct UiThemeKey: EnvironmentKey {
    static let defaultValue = UiThemeStyle(from: .resolve("ferro"))
}

extension EnvironmentValues {
    var uiTheme: UiThemeStyle {
        get { self[UiThemeKey.self] }
        set { self[UiThemeKey.self] = newValue }
    }
}

// MARK: - Atomic Design UI Primitives (Anti-AI-Slop Compliant)

struct FerroPrimaryButton: View {
    @Environment(\.uiTheme) private var theme
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(theme.accentFg)
                .padding(.horizontal, 13)
                .padding(.vertical, 6)
                .background(theme.accent)
                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
        }
        .buttonStyle(.plain)
    }
}

struct FerroSecondaryButton: View {
    @Environment(\.uiTheme) private var theme
    let title: String
    let highlighted: Bool
    let action: () -> Void

    init(_ title: String, highlighted: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.highlighted = highlighted
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(theme.textPrimary)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(theme.elevated)
                .overlay(
                    RoundedRectangle(cornerRadius: theme.radiusSm)
                        .strokeBorder(highlighted ? theme.accent : theme.borderStrong, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
        }
        .buttonStyle(.plain)
    }
}

struct FerroQuietButton: View {
    @Environment(\.uiTheme) private var theme
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(theme.textSecondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .overlay(
                    RoundedRectangle(cornerRadius: theme.radiusSm)
                        .strokeBorder(theme.borderSubtle, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}

struct FerroStatusDot: View {
    @Environment(\.uiTheme) private var theme
    let label: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
        }
    }
}

struct FerroCategoryTag: View {
    @Environment(\.uiTheme) private var theme
    let label: String
    let tint: Color?

    init(_ label: String, tint: Color? = nil) {
        self.label = label
        self.tint = tint
    }

    var body: some View {
        Text(label)
            .font(theme.monoFont(11))
            .foregroundStyle(tint ?? theme.textSecondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background((tint ?? theme.borderStrong).opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
    }
}

struct FerroToggleSwitch: View {
    @Environment(\.uiTheme) private var theme
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? theme.accent : theme.elevated)
                    .overlay(Capsule().strokeBorder(isOn ? theme.accent : theme.borderStrong, lineWidth: 1))
                    .frame(width: 32, height: 18)
                Circle()
                    .fill(isOn ? theme.accentFg : theme.textSecondary)
                    .frame(width: 12, height: 12)
                    .padding(.horizontal, 3)
            }
        }
        .buttonStyle(.plain)
    }
}

struct FerroCard<Content: View>: View {
    @Environment(\.uiTheme) private var theme
    let highlighted: Bool
    @ViewBuilder let content: () -> Content

    init(highlighted: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.highlighted = highlighted
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: theme.radiusMd)
                .strokeBorder(highlighted ? theme.accent : theme.borderSubtle, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))
    }
}

struct FerroScoreBar: View {
    @Environment(\.uiTheme) private var theme
    let label: String
    let value: Double
    let valueText: String
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(theme.monoFont(11.5))
                .foregroundStyle(theme.textSecondary)
                .frame(width: 96, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).fill(theme.canvas)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(color)
                        .frame(width: max(2, geo.size.width * min(1, max(0, value))))
                }
            }
            .frame(height: 6)
            Text(valueText)
                .font(theme.monoFont(11.5))
                .foregroundStyle(theme.textSecondary)
                .frame(width: 48, alignment: .trailing)
        }
    }
}
