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

extension Font {
    /// The app's own name keeps its font in every theme.
    static var wordmark: Font { .custom("Syne", size: 13) }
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
    private var text: TextColors
    var textPrimary: Color { text.primary }
    var textSecondary: Color { text.secondary }
    var textMuted: Color { text.muted }
    /// For icons, fills, borders and the wordmark. Small words use `accentText`.
    let accent: Color
    let accentText: Color
    let accentFg: Color
    let success: Color
    var warning: Color { text.warning }
    let danger: Color
    let info: Color
    /// A name or path that opens something.
    var link: Color { text.link }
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
    /// A list that opens over the page, and a sheet.
    let overlayBg: Color
    private let choices: StyleChoices
    private let grounds: [Ground: TextColors]
    /// Marks the chosen row or tab beside its fill.
    let chosenMark: Color
    /// A check mark on top of the chosen fill.
    let chosenTick: Color
    private let fontDisplay: String?
    private let fontMono: String?
    private let fontSans: String?
    /// For hovering, choosing and switching. Nil means no animation.
    let fastMotion: Animation?
    /// For parts that open or close. Nil means no animation.
    let medMotion: Animation?

    /// Something behind text that may need other text colours than the page.
    enum Ground: Sendable { case hover, chosen, overlay }

    /// The same look, with text that can be read on that background.
    func over(_ ground: Ground?) -> UiThemeStyle {
        guard let ground, let text = grounds[ground] else { return self }
        var copy = self
        copy.text = text
        return copy
    }

    // MARK: Shapes and lines

    /// A tile, a note, or the frame around a saved text.
    var cardRadius: CGFloat { choices.cardRadius ?? radiusSm }
    /// A whole form.
    var panelRadius: CGFloat { choices.panelRadius ?? cardRadius }
    var borderWidth: CGFloat { choices.borderWidth ?? 1 }
    /// The outline of the chosen one.
    var strongLine: CGFloat { borderWidth + 1 }
    /// Only its outline shows that a tick box, a switch or a text field is there.
    var controlLine: CGFloat { min(2, max(1, borderWidth)) }
    /// A hollow mark must not look like a full one, so its line stays thin.
    var hollowLine: CGFloat { 2 }
    var focusWidth: CGFloat { choices.focusWidth ?? 2 }
    /// Nil draws the ring on the field's own outline. Labels sit close, so the ring never reaches further than 5 points.
    var focusReach: CGFloat? { choices.focusOffset.map { min(5, $0 + focusWidth) } }

    // MARK: Hovering, pressing and choosing

    func hoverFill(or usual: Color) -> Color { choices.hoverBg.map { Color(ferroHex: $0) } ?? usual }
    func pressedFill(or usual: Color) -> Color { choices.pressedBg.map { Color(ferroHex: $0) } ?? usual }
    func chosenFill(or usual: Color) -> Color { choices.selectedBg.map { Color(ferroHex: $0) } ?? usual }
    /// False leaves buttons as macOS draws them.
    var changesButtons: Bool { choices.changesButtons }
    /// Nil fades a button as macOS does.
    var disabledOpacity: Double? { choices.disabledOpacity }
    /// Nil if nothing may move.
    let pressScale: CGFloat?
    var codeColors: StyleChoices.CodeColors { choices.code }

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
        accent = color(\.accent, .accentColor)
        accentText = snapshot.map { Color(ferroHex: $0.accentText) } ?? Color(nsColor: .linkColor)
        accentFg = color(\.accentFg, Color(nsColor: .selectedControlTextColor))
        success = color(\.success, .green)
        danger = color(\.danger, .red)
        info = color(\.info, .blue)
        let choices = StyleChoices(snapshot?.style)
        self.choices = choices
        let least = snapshot?.mode == .highContrast ? 7 : 4.5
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
            _ key: KeyPath<FerroResolvedTokens, String>, under texts: [KeyPath<FerroResolvedTokens, String>], link: String? = nil, else fallback: Color
        ) -> Color {
            guard let tokens else { return fallback }
            let hex = tokens[keyPath: key]
            return (texts.map { tokens[keyPath: $0] } + [link].compactMap(\.self)).allSatisfy { Contrast.ratio($0, hex) >= least } ? Color(ferroHex: hex) : fallback
        }
        rail = ground(\.bgRail, under: [\.textPrimary, \.textSecondary, \.warning, \.info], link: choices.link, else: surface)
        accentSoft = ground(\.accentSoft, under: [\.textPrimary], else: elevated)
        warningSoft = ground(\.warningSoft, under: [\.textPrimary, \.warning], else: canvas)
        dangerSoft = ground(\.dangerSoft, under: [\.textPrimary], else: surface)
        borderRow = color(\.borderRow, Color(nsColor: .separatorColor))
        focusRing = color(\.focusRing, accent)
        terminalBg = color(\.terminalBg, canvas)
        terminalFg = color(\.terminalFg, .primary)
        overlayBg = choices.overlayBg.map { Color(ferroHex: $0) } ?? surface
        if let tokens {
            let hexes = TextHexes(tokens, link: choices.link)
            text = hexes.colors
            var grounds: [Ground: TextColors] = [:]
            // The engine compares only the main text with these backgrounds.
            if let hover = choices.hoverBg { grounds[.hover] = hexes.readable(on: [hover, choices.pressedBg ?? hover], least: least, else: tokens.textPrimary) }
            if let overlay = choices.overlayBg { grounds[.overlay] = hexes.readable(on: [overlay], least: least, else: tokens.textPrimary) }
            if let chosen = choices.selectedBg, let words = choices.selectedFg {
                var hexes = hexes
                hexes.primary = words
                grounds[.chosen] = hexes.readable(on: [chosen], least: least, else: words)
                // A fill that stands out by itself needs no second mark.
                let tick = Contrast.ratio(tokens.accent, chosen) >= 3 ? tokens.accent : words
                chosenTick = Color(ferroHex: tick)
                chosenMark = tick != tokens.accent && Contrast.ratio(chosen, tokens.bgCanvas) >= 3 ? Color(ferroHex: chosen) : chosenTick
            } else {
                chosenMark = accent
                chosenTick = accent
            }
            self.grounds = grounds
        } else {
            text = TextColors(primary: .primary, secondary: .secondary, muted: .secondary, warning: .orange, link: .blue)
            grounds = [:]
            chosenMark = accent
            chosenTick = accent
        }
        fontDisplay = FontList.family(in: tokens?.fontDisplay ?? "Syne")
        fontMono = FontList.family(in: tokens?.fontMono ?? "IBM Plex Mono")
        fontSans = tokens.flatMap { FontList.family(in: $0.fontSans) }
        func motion(_ key: KeyPath<FerroResolvedTokens, Int>) -> Animation? {
            guard let snapshot, !snapshot.reducedMotion, snapshot.tokens[keyPath: key] > 0 else { return nil }
            let seconds = Double(snapshot.tokens[keyPath: key]) / 1000
            return choices.curve?.animation(seconds: seconds) ?? .easeOut(duration: seconds)
        }
        pressScale = snapshot?.reducedMotion == false ? choices.pressScale : nil
        fastMotion = motion(\.durFastMs)
        medMotion = motion(\.durMedMs)
    }

    // MARK: Text

    /// The size of this text. A style file moves it as far as it moves the app's body text or captions.
    func points(_ size: TextSize) -> CGFloat {
        switch size {
        case .question: size.rawValue
        case .lead, .reading, .body: size.rawValue + (choices.bodySize ?? TextSize.body.rawValue) - TextSize.body.rawValue
        case .detail, .caption, .note: size.rawValue + (choices.captionSize ?? TextSize.caption.rawValue) - TextSize.caption.rawValue
        }
    }

    func points(_ size: HeadingSize) -> CGFloat {
        size.rawValue * (choices.headingSize ?? HeadingSize.screen.rawValue) / HeadingSize.screen.rawValue
    }

    func points(_ size: CodeSize) -> CGFloat { size.rawValue + (choices.codeSize ?? CodeSize.path.rawValue) - CodeSize.path.rawValue }

    private func sansFont(_ points: CGFloat, weight: Font.Weight) -> Font {
        (fontSans.map { Font.custom($0, size: points) } ?? .system(size: points)).weight(weight)
    }

    func bodyFont(_ size: TextSize, weight: Font.Weight) -> Font { sansFont(points(size), weight: weight) }

    /// The words on a button, a tab or a field.
    func labelFont(_ size: LabelSize, weight: Font.Weight) -> Font { sansFont(size.rawValue, weight: choices.labelWeight ?? weight) }

    func displayFont(_ size: HeadingSize) -> Font {
        (fontDisplay.map { Font.custom($0, size: points(size)) } ?? .system(size: points(size))).weight(choices.headingWeight ?? .bold)
    }

    func monoFont(_ size: CodeSize) -> Font {
        fontMono.map { .custom($0, size: points(size)) } ?? .system(size: points(size), design: .monospaced)
    }

    func iconFont(_ size: IconSize) -> Font { .system(size: size.points, weight: choices.iconWeight ?? size.weight) }

    /// Space between the lines of a longer text. A font already takes about 1.2 times its size for a line.
    func lineSpacing(_ size: TextSize) -> CGFloat { choices.bodyLineHeight.map { max(0, $0 - 1.2) * points(size) } ?? size.lineSpacing }
    /// The same for all other text, which has no extra space without a style file.
    var otherLineSpacing: CGFloat { choices.bodyLineHeight == nil ? 0 : lineSpacing(.caption) }
    func lineSpacing(_ size: HeadingSize) -> CGFloat { max(0, (choices.headingLineHeight ?? 0) - 1.2) * points(size) }
    func tracking(_ size: HeadingSize) -> CGFloat { (choices.headingTracking ?? 0) * points(size) }
}

// MARK: - Text colours on each background

private struct TextColors: Sendable, Equatable {
    let primary: Color
    let secondary: Color
    let muted: Color
    let warning: Color
    let link: Color
}

private struct TextHexes {
    var primary: String
    let secondary: String
    let muted: String
    let warning: String
    let link: String

    init(_ tokens: FerroResolvedTokens, link: String?) {
        primary = tokens.textPrimary
        secondary = tokens.textSecondary
        muted = tokens.textMuted
        warning = tokens.warning
        self.link = link ?? tokens.info
    }

    var colors: TextColors { colors { $0 } }

    /// Each colour that can't be read on one of these backgrounds gives way.
    func readable(on grounds: [String], least: Double, else fallback: String) -> TextColors {
        colors { hex in grounds.allSatisfy { Contrast.ratio(hex, $0) >= least } ? hex : fallback }
    }

    private func colors(_ pick: (String) -> String) -> TextColors {
        func color(_ hex: String) -> Color { Color(ferroHex: pick(hex)) }
        return TextColors(primary: color(primary), secondary: color(secondary), muted: color(muted), warning: color(warning), link: color(link))
    }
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

extension View {
    /// Draws everything inside with this theme.
    func uiTheme(_ theme: UiThemeStyle) -> some View {
        environment(\.uiTheme, theme).lineSpacing(theme.otherLineSpacing)
    }

    func heading(_ size: HeadingSize) -> some View { modifier(Heading(size: size)) }
}

private struct Heading: ViewModifier {
    @Environment(\.uiTheme) private var theme
    let size: HeadingSize

    func body(content: Content) -> some View {
        content
            .font(theme.displayFont(size))
            .tracking(theme.tracking(size))
            .lineSpacing(theme.lineSpacing(size))
            .foregroundStyle(theme.textPrimary)
    }
}

// MARK: - Buttons that react to the pointer

/// What the pointer does to the button around a label.
enum ControlPhase { case idle, hovered, pressed }

private struct ControlPhaseKey: EnvironmentKey {
    static let defaultValue = ControlPhase.idle
}

extension EnvironmentValues {
    var controlPhase: ControlPhase {
        get { self[ControlPhaseKey.self] }
        set { self[ControlPhaseKey.self] = newValue }
    }
}

/// How a button shows that it is pressed.
enum PressLook {
    /// Its background changes, and it may shrink a little.
    case filled
    /// Its background changes. A wide row doesn't shrink.
    case row
    /// It has no background of its own to change, or keeps its accent. It fades.
    case bare
}

private struct Pressable: ViewModifier {
    @Environment(\.uiTheme) private var theme
    let look: PressLook

    @ViewBuilder func body(content: Content) -> some View {
        if theme.changesButtons {
            content.buttonStyle(ReactingStyle(look: look))
        } else {
            content.buttonStyle(.plain)
        }
    }
}

private struct ReactingStyle: ButtonStyle {
    let look: PressLook

    func makeBody(configuration: Configuration) -> some View {
        Reaction(look: look, pressed: configuration.isPressed, label: configuration.label)
    }

    private struct Reaction<Label: View>: View {
        @Environment(\.uiTheme) private var theme
        @Environment(\.isEnabled) private var enabled
        let look: PressLook
        let pressed: Bool
        let label: Label
        @State private var hovering = false

        /// What macOS uses for a disabled button.
        private static var usualOpacity: Double { 0.5 }
        private static var fadedOpacity: Double { 0.8 }

        var body: some View {
            let phase: ControlPhase = !enabled ? .idle : pressed ? .pressed : hovering ? .hovered : .idle
            label
                .environment(\.controlPhase, look == .bare ? .idle : phase)
                .opacity(!enabled ? theme.disabledOpacity ?? Self.usualOpacity : pressed && look == .bare ? Self.fadedOpacity : 1)
                .scaleEffect(pressed && look != .row ? theme.pressScale ?? 1 : 1)
                .animation(theme.fastMotion, value: phase)
                .onHover { hovering = $0 }
        }
    }
}

private struct ControlFill: ViewModifier {
    @Environment(\.uiTheme) private var theme
    @Environment(\.controlPhase) private var phase
    let usual: Color
    let chosen: Bool
    let radius: CGFloat

    func body(content: Content) -> some View {
        content.background(RoundedRectangle(cornerRadius: radius).fill(color))
    }

    private var color: Color {
        if chosen { return theme.chosenFill(or: usual) }
        return switch phase {
        case .idle: usual
        case .hovered: theme.hoverFill(or: usual)
        case .pressed: theme.pressedFill(or: usual)
        }
    }
}

extension View {
    /// A button without the system's frame.
    func pressable(_ look: PressLook = .bare) -> some View { modifier(Pressable(look: look)) }
    /// The background of a button's label. It follows the pointer, unless the button is the chosen one.
    func controlFill(_ usual: Color, chosen: Bool = false, radius: CGFloat = 0) -> some View {
        modifier(ControlFill(usual: usual, chosen: chosen, radius: radius))
    }
}

/// A tab, in any of the app's tab bars. The pointer and the choice may need other text colours.
struct TabLabel: View {
    @Environment(\.uiTheme) private var base
    @Environment(\.controlPhase) private var phase
    let title: String
    let active: Bool
    var size: LabelSize = .tab
    var padding: CGFloat = 10
    var height: CGFloat = 24
    /// Segments show the choice by weight, tabs by a line.
    var underlined = true

    var body: some View {
        let theme = base.over(active ? .chosen : phase == .idle ? nil : .hover)
        let corner = theme.insideRadius
        Text(title)
            .font(theme.labelFont(size, weight: active && !underlined ? .semibold : .medium))
            .foregroundStyle(active ? theme.textPrimary : theme.textSecondary)
            .padding(.horizontal, padding)
            .frame(height: height)
            .controlFill(active ? theme.elevated : .clear, chosen: active, radius: corner)
            .overlay(alignment: .bottom) {
                if active && underlined { Rectangle().fill(theme.chosenMark).frame(height: 2) }
            }
            .clipShape(RoundedRectangle(cornerRadius: corner))
            .animation(theme.fastMotion, value: active)
            .contentShape(Rectangle())
    }
}

/// The frame around a row of tabs.
private struct TabFrame: ViewModifier {
    @Environment(\.uiTheme) private var theme
    let fill: Color
    let inset: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(max(inset, theme.borderWidth))
            .background(RoundedRectangle(cornerRadius: theme.radiusSm).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: theme.borderWidth))
            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
    }
}

extension View {
    func tabFrame(_ fill: Color, inset: CGFloat = 2) -> some View { modifier(TabFrame(fill: fill, inset: inset)) }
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
                .font(theme.labelFont(.control, weight: .semibold))
                .foregroundStyle(theme.accentFg)
                .lineLimit(1)
                .padding(.horizontal, 13)
                .frame(minHeight: height, maxHeight: height)
                .background(disabled && theme.disabledOpacity == nil ? theme.accent.opacity(0.45) : theme.accent)
                .clipShape(RoundedRectangle(cornerRadius: theme.buttonRadius))
                .contentShape(Rectangle())
        }
        .pressable()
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
                .font(theme.labelFont(.control, weight: .medium))
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, 11)
                .frame(minHeight: height, maxHeight: height)
                .controlFill(highlighted ? theme.accentSoft : theme.elevated)
                .overlay(
                    RoundedRectangle(cornerRadius: theme.buttonRadius)
                        .strokeBorder(highlighted ? theme.accent : theme.borderStrong, lineWidth: theme.borderWidth)
                )
                .clipShape(RoundedRectangle(cornerRadius: theme.buttonRadius))
                .contentShape(Rectangle())
        }
        .pressable(highlighted ? .bare : .filled)
    }
}

struct FerroQuietButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { Face(title: title) }.pressable(.filled)
    }

    private struct Face: View {
        @Environment(\.uiTheme) private var base
        @Environment(\.controlPhase) private var phase
        let title: String

        var body: some View {
            let theme = base.over(phase == .idle ? nil : .hover)
            Text(title)
                .font(theme.labelFont(.tab, weight: .medium))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .controlFill(.clear)
                .overlay(RoundedRectangle(cornerRadius: theme.buttonRadius).strokeBorder(theme.borderSubtle, lineWidth: theme.borderWidth))
                .clipShape(RoundedRectangle(cornerRadius: theme.buttonRadius))
                .contentShape(Rectangle())
        }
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
                .font(theme.labelFont(.tab, weight: .medium))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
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
                    .overlay(Capsule().strokeBorder(isOn ? theme.accent : theme.borderStrong, lineWidth: theme.controlLine))
                    .frame(width: 32, height: 18)
                Circle()
                    .fill(isOn ? theme.accentFg : theme.textSecondary)
                    .frame(width: 12, height: 12)
                    .padding(.horizontal, 3)
            }
            .animation(theme.fastMotion, value: isOn)
        }
        .pressable()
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
                        .overlay(RoundedRectangle(cornerRadius: box).strokeBorder(checked ? theme.accent : theme.borderStrong, lineWidth: theme.controlLine))
                        .frame(width: 15, height: 15)
                    if checked {
                        Image(systemName: "checkmark")
                            .font(theme.iconFont(.tick))
                            .foregroundStyle(theme.accentFg)
                    }
                }
                Text(label)
                    .font(theme.labelFont(.control, weight: .medium))
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .pressable()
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
                    .font(theme.labelFont(.control, weight: .medium))
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
                if fullWidth { Spacer(minLength: 4) }
                if !fullWidth { Spacer(minLength: 0) }
                Image(systemName: "chevron.down")
                    .font(theme.iconFont(.chevron))
                    .foregroundStyle(theme.textPrimary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 10)
            .frame(minWidth: minWidth, maxWidth: fullWidth ? .infinity : nil, minHeight: height, maxHeight: height, alignment: .leading)
            .fixedSize(horizontal: !fullWidth, vertical: false)
            .controlFill(theme.canvas, radius: theme.inputRadius)
            .overlay(RoundedRectangle(cornerRadius: theme.inputRadius).strokeBorder(theme.borderStrong, lineWidth: theme.controlLine))
            .contentShape(Rectangle())
            .clipShape(RoundedRectangle(cornerRadius: theme.inputRadius))
        }
        .pressable(.filled)
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            FerroOptionList(selection: $selection, options: options, label: label, minWidth: minWidth) { isOpen = false }
                .uiTheme(theme)
        }
    }

    private var displayText: String {
        if let prefix, !prefix.isEmpty { return "\(prefix): \(label(selection))" }
        return label(selection)
    }
}

/// The list that a dropdown opens. macOS draws the frame around it.
struct FerroOptionList<Option: Hashable>: View {
    @Environment(\.uiTheme) private var theme
    @Binding var selection: Option
    let options: [Option]
    let label: (Option) -> String
    var minWidth: CGFloat? = nil
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(options, id: \.self) { option in
                Button {
                    selection = option
                    close()
                } label: {
                    Row(title: label(option), selected: option == selection, minWidth: max(150, minWidth ?? 150))
                }
                .pressable(.row)
            }
        }
        .padding(6)
        .background(theme.overlayBg)
    }

    private struct Row: View {
        @Environment(\.uiTheme) private var base
        @Environment(\.controlPhase) private var phase
        let title: String
        let selected: Bool
        let minWidth: CGFloat

        var body: some View {
            let theme = base.over(selected ? .chosen : phase == .idle ? .overlay : .hover)
            HStack(spacing: theme.spaceSm) {
                Text(title)
                    .font(theme.bodyFont(.caption, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? theme.textPrimary : theme.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 10)
                if selected {
                    Image(systemName: "checkmark").font(theme.iconFont(.chosen)).foregroundStyle(theme.chosenTick)
                }
            }
            .padding(.horizontal, 10)
            .frame(minWidth: minWidth, minHeight: 26, alignment: .leading)
            .controlFill(selected ? theme.elevated : .clear, chosen: selected, radius: theme.radiusSm)
            .contentShape(Rectangle())
        }
    }
}

struct FerroSegmentedControl<Option: Hashable>: View {
    @Environment(\.uiTheme) private var theme
    @Binding var selection: Option
    let options: [Option]
    let label: (Option) -> String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                Button { selection = option } label: { TabLabel(title: label(option), active: option == selection, underlined: false) }
                    .pressable(.row)
            }
        }
        .tabFrame(theme.canvas)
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
            RoundedRectangle(cornerRadius: theme.panelRadius)
                .strokeBorder(highlighted ? theme.accent : theme.borderSubtle, lineWidth: theme.borderWidth)
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.panelRadius))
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
                Button { selection = tab } label: { TabLabel(title: label(tab), active: selection == tab) }.pressable(.row)
            }
        }
        .tabFrame(theme.surface)
    }
}

// MARK: - Shared looks of rows, fields and output

private struct ChosenRow: ViewModifier {
    @Environment(\.uiTheme) private var theme
    @Environment(\.controlPhase) private var phase
    let chosen: Bool
    let hovering: Bool

    func body(content: Content) -> some View {
        content
            .background(
                fill
                    .animation(theme.fastMotion, value: chosen)
                    .animation(theme.fastMotion, value: hovering)
            )
            .overlay(alignment: .leading) { if chosen { Rectangle().fill(theme.chosenMark).frame(width: 3) } }
    }

    private var fill: Color {
        if chosen { return theme.chosenFill(or: theme.elevated) }
        let resting: Color = hovering ? theme.hoverFill(or: theme.surface) : .clear
        return phase == .pressed ? theme.pressedFill(or: resting) : resting
    }
}

/// What a text field is for.
enum FieldKind {
    case form
    /// A question to the app. Every Ferro app keeps a thin gray outline here, whatever the theme says.
    case prompt
}

private struct InputFrame: ViewModifier {
    @Environment(\.uiTheme) private var theme
    @FocusState private var focused: Bool
    let kind: FieldKind

    func body(content: Content) -> some View {
        let reach = kind == .form ? theme.focusReach : nil
        let ringInside = focused && kind == .form && reach == nil
        content
            .focused($focused)
            .background(RoundedRectangle(cornerRadius: theme.inputRadius).fill(theme.canvas))
            .overlay(
                RoundedRectangle(cornerRadius: theme.inputRadius)
                    .strokeBorder(
                        ringInside ? theme.focusRing : focused && kind == .prompt ? theme.textMuted : theme.borderStrong,
                        lineWidth: kind == .prompt ? 1 : ringInside ? theme.focusWidth : theme.controlLine
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: theme.inputRadius))
            .overlay {
                if focused, let reach {
                    RoundedRectangle(cornerRadius: theme.inputRadius == 0 ? 0 : theme.inputRadius + reach)
                        .strokeBorder(theme.focusRing, lineWidth: theme.focusWidth)
                        .padding(-reach)
                        .allowsHitTesting(false)
                }
            }
    }
}

private struct OutputBlock: ViewModifier {
    @Environment(\.uiTheme) private var theme

    func body(content: Content) -> some View {
        content
            .font(theme.monoFont(.field)).foregroundStyle(theme.terminalFg)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.terminalBg)
            .clipShape(RoundedRectangle(cornerRadius: theme.cardRadius))
    }
}

extension View {
    /// A row in a list. The chosen one has a bar as well as a colour.
    func chosenRow(_ chosen: Bool, hovering: Bool = false) -> some View { modifier(ChosenRow(chosen: chosen, hovering: hovering)) }
    /// The frame around a text field. It shows where you type.
    func inputFrame(_ kind: FieldKind = .form) -> some View { modifier(InputFrame(kind: kind)) }
    /// Text that a program wrote or will read.
    func outputBlock() -> some View { modifier(OutputBlock()) }
}
