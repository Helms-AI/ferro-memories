import AppKit
import CoreText
import FerroUIThemeKit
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

/// Themes name their fonts as a web font list, such as `"Syne", -apple-system, sans-serif`.
enum FontList {
    private static let systemNames: Set<String> = ["-apple-system", "blinkmacsystemfont", "system-ui", "sans-serif", "ui-sans-serif"]

    /// The first font in the list that this Mac has. Nil means the system font.
    static func family(in list: String, isInstalled: (String) -> Bool = { NSFont(name: $0, size: 12) != nil || !(NSFontManager.shared.availableMembers(ofFontFamily: $0) ?? []).isEmpty }) -> String? {
        for entry in list.split(separator: ",") {
            let name = entry.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\"'")))
            if systemNames.contains(name.lowercased()) { return nil }
            if !name.isEmpty, isInstalled(name) { return name }
        }
        return nil
    }
}

func ferroMemoriesIconImage() -> NSImage? {
    if let url = Bundle.module.url(forResource: "ferro-memories-icon-512", withExtension: "png") {
        return NSImage(contentsOf: url)
    }
    return nil
}

// MARK: - Resolved SwiftUI appearance

struct UiThemeStyle: Sendable, Equatable, Identifiable {
    let id: String
    let name: String
    let colorScheme: ColorScheme?
    var isDark: Bool { colorScheme == .dark }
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
    let buttonRadius: CGFloat
    let badgeRadius: CGFloat
    let inputRadius: CGFloat
    let spaceXs: CGFloat
    let spaceSm: CGFloat
    let spaceMd: CGFloat
    let spaceLg: CGFloat
    let spaceXl: CGFloat
    let rail: Color
    let borderRow: Color
    let accentSoft: Color
    let warningSoft: Color
    let dangerSoft: Color
    let focusRing: Color
    let terminalBg: Color
    let terminalFg: Color
    private let fontDisplay: String?
    private let fontMono: String?
    private let fontSans: String?
    /// For hovering, choosing and switching. Nil means no animation.
    let fastMotion: Animation?
    /// For parts that open or close. Nil means no animation.
    let medMotion: Animation?

    /// For a part that sits just inside a frame with `radiusSm`.
    var insideRadius: CGFloat { max(0, radiusSm - 1) }
    /// For parts of a few points, such as a tick box. A round theme must not turn them into circles.
    func smallRadius(atMost limit: CGFloat) -> CGFloat { min(limit, radiusSm) }

    // Native colors keep the window usable even if the engine cannot initialize.
    init(from snapshot: FerroThemeSnapshot? = nil) {
        ThemeFonts.registerBundledFonts()
        let tokens = snapshot?.tokens
        func color(_ key: KeyPath<FerroResolvedTokens, String>, _ fallback: Color) -> Color {
            tokens.map { Color(ferroHex: $0[keyPath: key]) } ?? fallback
        }

        id = snapshot?.id ?? "system"
        name = snapshot?.name ?? "macOS"
        colorScheme = snapshot.map { $0.mode == .light ? .light : .dark }
        canvas = color(\.bgCanvas, Color(nsColor: .windowBackgroundColor))
        surface = color(\.bgSurface, Color(nsColor: .controlBackgroundColor))
        elevated = color(\.bgElevated, Color(nsColor: .textBackgroundColor))
        borderSubtle = color(\.borderSubtle, Color(nsColor: .separatorColor))
        borderStrong = color(\.borderStrong, .secondary)
        textPrimary = color(\.textPrimary, .primary)
        textSecondary = color(\.textSecondary, .secondary)
        textMuted = color(\.textMuted, .secondary)
        accent = color(\.accent, .accentColor)
        accentFg = color(\.accentFg, Color(nsColor: .selectedControlTextColor))
        success = color(\.success, .green)
        warning = color(\.warning, .orange)
        danger = color(\.danger, .red)
        info = color(\.info, .blue)
        radiusSm = CGFloat(tokens?.radiusSm ?? 4)
        buttonRadius = CGFloat(tokens?.atomButtonRadiusPx ?? 4)
        badgeRadius = CGFloat(tokens?.atomBadgeRadiusPx ?? 4)
        inputRadius = CGFloat(tokens?.atomInputRadiusPx ?? 4)
        // A theme may ask for 128 points. Twice the default is the most that the smallest window can hold.
        func space(_ key: KeyPath<FerroResolvedTokens, Int>, _ normal: CGFloat) -> CGFloat {
            tokens.map { min(CGFloat($0[keyPath: key]), normal * 2) } ?? normal
        }
        spaceXs = space(\.spaceXs, 4)
        spaceSm = space(\.spaceSm, 8)
        spaceMd = space(\.spaceMd, 12)
        spaceLg = space(\.spaceLg, 16)
        spaceXl = space(\.spaceXl, 24)
        // The engine doesn't compare every text with these backgrounds. One that hides its text gives way.
        func ground(
            _ key: KeyPath<FerroResolvedTokens, String>, under texts: [KeyPath<FerroResolvedTokens, String>], else fallback: Color
        ) -> Color {
            guard let snapshot else { return fallback }
            let least = snapshot.mode == .highContrast ? 7 : 4.5
            let hex = snapshot.tokens[keyPath: key]
            return texts.allSatisfy { Contrast.ratio(snapshot.tokens[keyPath: $0], hex) >= least } ? Color(ferroHex: hex) : fallback
        }
        rail = ground(\.bgRail, under: [\.textPrimary, \.textSecondary, \.warning, \.info], else: surface)
        accentSoft = ground(\.accentSoft, under: [\.textPrimary], else: elevated)
        warningSoft = ground(\.warningSoft, under: [\.textPrimary, \.warning], else: canvas)
        dangerSoft = ground(\.dangerSoft, under: [\.textPrimary], else: surface)
        borderRow = color(\.borderRow, Color(nsColor: .separatorColor))
        focusRing = color(\.focusRing, accent)
        terminalBg = color(\.terminalBg, canvas)
        terminalFg = color(\.terminalFg, textPrimary)
        fontDisplay = FontList.family(in: tokens?.fontDisplay ?? "Syne")
        fontMono = FontList.family(in: tokens?.fontMono ?? "IBM Plex Mono")
        fontSans = tokens.flatMap { FontList.family(in: $0.fontSans) }
        func motion(_ key: KeyPath<FerroResolvedTokens, Int>) -> Animation? {
            guard let snapshot, !snapshot.reducedMotion, snapshot.tokens[keyPath: key] > 0 else { return nil }
            return .easeOut(duration: Double(snapshot.tokens[keyPath: key]) / 1000)
        }
        fastMotion = motion(\.durFastMs)
        medMotion = motion(\.durMedMs)
    }

    func bodyFont(_ size: CGFloat, weight: Font.Weight) -> Font {
        (fontSans.map { Font.custom($0, size: size) } ?? .system(size: size)).weight(weight)
    }

    func displayFont(_ size: CGFloat) -> Font {
        (fontDisplay.map { Font.custom($0, size: size) } ?? .system(size: size)).weight(.bold)
    }
    func monoFont(_ size: CGFloat) -> Font {
        fontMono.map { .custom($0, size: size) } ?? .system(size: size, design: .monospaced)
    }
    func metricFont(_ size: CGFloat) -> Font { .system(size: size, weight: .bold).monospacedDigit() }
}

/// How well text can be read on a background, by the WCAG formula.
enum Contrast {
    static func ratio(_ first: String, _ second: String) -> Double {
        let (a, b) = (luminance(first), luminance(second))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    private static func luminance(_ hex: String) -> Double {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
        let parts = [16, 8, 0].map { (shift: UInt32) -> Double in
            let part = Double((value >> shift) & 0xFF) / 255
            return part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }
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
    static let defaultValue = UiThemeStyle()
}

extension EnvironmentValues {
    var uiTheme: UiThemeStyle {
        get { self[UiThemeKey.self] }
        set { self[UiThemeKey.self] = newValue }
    }
}

// MARK: - Atomic Design UI Primitives (Zero Native OS Control Clash)

struct FerroPrimaryButton: View {
    @Environment(\.uiTheme) private var theme
    let title: String
    var height: CGFloat = 28
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(theme.bodyFont(12, weight: .semibold))
                .foregroundStyle(theme.accentFg)
                .lineLimit(1)
                .padding(.horizontal, 13)
                .frame(minHeight: height, maxHeight: height)
                .background(disabled ? theme.accent.opacity(0.45) : theme.accent)
                .clipShape(RoundedRectangle(cornerRadius: theme.buttonRadius))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

struct FerroSecondaryButton: View {
    @Environment(\.uiTheme) private var theme
    let title: String
    let highlighted: Bool
    var height: CGFloat = 28
    let action: () -> Void

    init(_ title: String, highlighted: Bool = false, height: CGFloat = 28, action: @escaping () -> Void) {
        self.title = title
        self.highlighted = highlighted
        self.height = height
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(theme.bodyFont(12, weight: .medium))
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, 11)
                .frame(minHeight: height, maxHeight: height)
                .background(highlighted ? theme.accentSoft : theme.elevated)
                .overlay(
                    RoundedRectangle(cornerRadius: theme.buttonRadius)
                        .strokeBorder(highlighted ? theme.accent : theme.borderStrong, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: theme.buttonRadius))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct FerroQuietButton: View {
    @Environment(\.uiTheme) private var theme
    let title: String
    var highlighted: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(theme.bodyFont(11.5, weight: .medium))
                .foregroundStyle(highlighted ? theme.textPrimary : theme.textSecondary)
                .lineLimit(1)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(highlighted ? theme.elevated : Color.clear)
                .overlay(
                    RoundedRectangle(cornerRadius: theme.buttonRadius)
                        .strokeBorder(highlighted ? theme.accent : theme.borderSubtle, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: theme.buttonRadius))
                .contentShape(Rectangle())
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
                .font(theme.bodyFont(11.5, weight: .medium))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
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
            .font(theme.monoFont(10.5))
            .foregroundStyle(tint ?? theme.textSecondary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background((tint ?? theme.borderStrong).opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: theme.badgeRadius))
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
            .animation(theme.fastMotion, value: isOn)
        }
        .buttonStyle(.plain)
    }
}

struct FerroCheckbox: View {
    @Environment(\.uiTheme) private var theme
    let label: String
    let checked: Bool
    let action: () -> Void
    private var box: CGFloat { theme.smallRadius(atMost: 3) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: box)
                        .fill(checked ? theme.accent : theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: box).strokeBorder(checked ? theme.accent : theme.borderStrong, lineWidth: 1))
                        .frame(width: 15, height: 15)
                    if checked {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(theme.accentFg)
                    }
                }
                Text(label)
                    .font(theme.bodyFont(12, weight: .medium))
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct FerroDropdown<Option: Hashable>: View {
    @Environment(\.uiTheme) private var theme
    @Binding var selection: Option
    let options: [Option]
    let label: (Option) -> String
    var prefix: String? = nil
    var minWidth: CGFloat? = nil
    var height: CGFloat = 28
    var fullWidth: Bool = false
    @State private var isOpen: Bool = false

    var body: some View {
        Button {
            isOpen.toggle()
        } label: {
            HStack(spacing: 7) {
                Text(displayText)
                    .font(theme.bodyFont(12, weight: .medium))
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
                if fullWidth { Spacer(minLength: 4) }
                if !fullWidth { Spacer(minLength: 0) }
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(theme.textPrimary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 10)
            .frame(minWidth: minWidth, maxWidth: fullWidth ? .infinity : nil, minHeight: height, maxHeight: height, alignment: .leading)
            .fixedSize(horizontal: !fullWidth, vertical: false)
            .background(RoundedRectangle(cornerRadius: theme.inputRadius).fill(theme.canvas))
            .overlay(RoundedRectangle(cornerRadius: theme.inputRadius).strokeBorder(theme.borderStrong, lineWidth: 1))
            .contentShape(Rectangle())
            .clipShape(RoundedRectangle(cornerRadius: theme.inputRadius))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(options, id: \.self) { option in
                    let selected = option == selection
                    Button {
                        selection = option
                        isOpen = false
                    } label: {
                        HStack(spacing: theme.spaceSm) {
                            Text(label(option))
                                .font(theme.bodyFont(12, weight: selected ? .semibold : .regular))
                                .foregroundStyle(selected ? theme.textPrimary : theme.textSecondary)
                                .lineLimit(1)
                            Spacer(minLength: 10)
                            if selected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(theme.accent)
                            }
                        }
                        .padding(.horizontal, 10)
                        .frame(minWidth: max(150, minWidth ?? 150), minHeight: 26, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: theme.radiusSm).fill(selected ? theme.elevated : .clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(6)
            .background(theme.surface)
        }
    }

    private var displayText: String {
        if let prefix, !prefix.isEmpty { return "\(prefix): \(label(selection))" }
        return label(selection)
    }
}

struct FerroSegmentedControl<Option: Hashable>: View {
    @Environment(\.uiTheme) private var theme
    @Binding var selection: Option
    let options: [Option]
    let label: (Option) -> String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { opt in
                let active = opt == selection
                Button {
                    selection = opt
                } label: {
                    Text(label(opt))
                        .font(theme.bodyFont(11.5, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? theme.textPrimary : theme.textSecondary)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(RoundedRectangle(cornerRadius: theme.insideRadius).fill(active ? theme.elevated : .clear))
                        .animation(theme.fastMotion, value: active)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: theme.radiusSm).fill(theme.canvas))
        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
    }
}

struct FerroSlider: View {
    @Environment(\.uiTheme) private var theme
    @Binding var value: Double
    let range: ClosedRange<Double>
    var onCommit: (() -> Void)? = nil

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let span = max(0.0001, range.upperBound - range.lowerBound)
            let frac = min(1, max(0, (value - range.lowerBound) / span))
            let thumbX = width * frac

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: theme.smallRadius(atMost: 2))
                    .fill(theme.elevated)
                    .overlay(RoundedRectangle(cornerRadius: theme.smallRadius(atMost: 2)).strokeBorder(theme.borderSubtle, lineWidth: 1))
                    .frame(height: 4)
                RoundedRectangle(cornerRadius: theme.smallRadius(atMost: 2))
                    .fill(theme.accent)
                    .frame(width: max(0, thumbX), height: 4)
                Circle()
                    .fill(theme.textPrimary)
                    .overlay(Circle().strokeBorder(theme.accent, lineWidth: 2))
                    .frame(width: 12, height: 12)
                    .offset(x: min(width - 6, max(6, thumbX)) - 6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        let nf = min(1, max(0, g.location.x / width))
                        value = (range.lowerBound + nf * span).rounded()
                    }
                    .onEnded { _ in onCommit?() }
            )
        }
        .frame(height: 16)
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
        VStack(alignment: .leading, spacing: theme.spaceSm) {
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: theme.radiusSm)
                .strokeBorder(highlighted ? theme.accent : theme.borderSubtle, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
    }
}

struct FerroSubbar<Leading: View, Trailing: View>: View {
    @Environment(\.uiTheme) private var theme
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: theme.spaceMd) {
            leading()
            Spacer(minLength: theme.spaceSm)
            trailing()
        }
        .padding(.horizontal, 20)
        .frame(height: 44)
        .background(theme.canvas)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.borderSubtle).frame(height: 1) }
    }
}

struct FerroSubbarTabs<T: Hashable & Identifiable>: View {
    @Environment(\.uiTheme) private var theme
    @Binding var selection: T
    let options: [T]
    let label: (T) -> String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { tab in
                let active = selection == tab
                let corner = theme.insideRadius
                Button { selection = tab } label: {
                    Text(label(tab))
                        .font(theme.bodyFont(11.5, weight: .medium))
                        .foregroundStyle(active ? theme.textPrimary : theme.textSecondary)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(RoundedRectangle(cornerRadius: corner).fill(active ? theme.elevated : .clear))
                        .overlay(alignment: .bottom) {
                            if active {
                                Rectangle().fill(theme.accent).frame(height: 2)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: corner))
                        .animation(theme.fastMotion, value: active)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: theme.radiusSm).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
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
                    RoundedRectangle(cornerRadius: theme.smallRadius(atMost: 3)).fill(theme.canvas)
                    RoundedRectangle(cornerRadius: theme.smallRadius(atMost: 3))
                        .fill(color)
                        .frame(width: max(2, geo.size.width * min(1, max(0, value))))
                }
            }
            .frame(height: 6)
            Text(valueText)
                .font(theme.monoFont(11.5))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: 58, alignment: .trailing)
        }
    }
}

struct FerroDotGridCanvas: View {
    @Environment(\.uiTheme) private var theme
    var spacing: CGFloat = 22

    var body: some View {
        Canvas { context, size in
            let dotColor = theme.isDark ? Color.white.opacity(0.055) : Color.black.opacity(0.07)
            let dotSize: CGFloat = 1.5
            var y: CGFloat = spacing * 0.5
            while y < size.height {
                var x: CGFloat = spacing * 0.5
                while x < size.width {
                    context.fill(Path(ellipseIn: CGRect(x: x - 0.75, y: y - 0.75, width: dotSize, height: dotSize)), with: .color(dotColor))
                    x += spacing
                }
                y += spacing
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Shared looks of rows, fields and output

private struct ChosenRow: ViewModifier {
    @Environment(\.uiTheme) private var theme
    let chosen: Bool
    let hovering: Bool

    func body(content: Content) -> some View {
        content
            .background(
                (chosen ? theme.elevated : hovering ? theme.surface : .clear)
                    .animation(theme.fastMotion, value: chosen)
                    .animation(theme.fastMotion, value: hovering)
            )
            .overlay(alignment: .leading) { if chosen { Rectangle().fill(theme.accent).frame(width: 3) } }
    }
}

private struct InputFrame: ViewModifier {
    @Environment(\.uiTheme) private var theme
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .background(RoundedRectangle(cornerRadius: theme.inputRadius).fill(theme.canvas))
            .overlay(
                RoundedRectangle(cornerRadius: theme.inputRadius)
                    .strokeBorder(focused ? theme.focusRing : theme.borderStrong, lineWidth: focused ? 2 : 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: theme.inputRadius))
    }
}

private struct OutputBlock: ViewModifier {
    @Environment(\.uiTheme) private var theme

    func body(content: Content) -> some View {
        content
            .font(theme.monoFont(11.5)).foregroundStyle(theme.terminalFg)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.terminalBg)
            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
    }
}

extension View {
    /// A row in a list. The chosen one has a bar as well as a colour.
    func chosenRow(_ chosen: Bool, hovering: Bool = false) -> some View { modifier(ChosenRow(chosen: chosen, hovering: hovering)) }
    /// The frame around a text field. It shows where you type.
    func inputFrame() -> some View { modifier(InputFrame()) }
    /// Text that a program wrote or will read.
    func outputBlock() -> some View { modifier(OutputBlock()) }
}
