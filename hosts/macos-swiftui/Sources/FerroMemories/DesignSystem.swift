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

func ferroMemoriesIconImage() -> NSImage? {
    if let url = Bundle.module.url(forResource: "ferro-memories-icon-512", withExtension: "png") {
        return NSImage(contentsOf: url)
    }
    return nil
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
    func metricFont(_ size: CGFloat) -> Font { .system(size: size, weight: .bold).monospacedDigit() }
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

// MARK: - Frameless Titlebar Alignment (Traffic Lights Centered at cy = 25pt inside 50pt Topbar)

struct TitlebarChromeConfigurator: NSViewRepresentable {
    let barHeight: CGFloat

    func makeCoordinator() -> Coordinator { Coordinator(barHeight: barHeight) }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            if let window = view.window { context.coordinator.attach(to: window) }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.barHeight = barHeight
        DispatchQueue.main.async {
            if let window = nsView.window { context.coordinator.attach(to: window) }
        }
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.detachObservers()
    }

    @MainActor
    final class Coordinator: NSObject {
        var barHeight: CGFloat
        private weak var window: NSWindow?
        private weak var observedTitlebarContainer: NSView?
        private var observers: [NSObjectProtocol] = []
        private var isUpdating = false

        init(barHeight: CGFloat) {
            self.barHeight = barHeight
            super.init()
        }

        func attach(to window: NSWindow) {
            if self.window !== window {
                detachObservers()
                self.window = window
                window.styleMask.insert(.fullSizeContentView)
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .hidden
                window.isMovableByWindowBackground = false

                let center = NotificationCenter.default
                let names: [Notification.Name] = [
                    NSWindow.didResizeNotification,
                    NSWindow.didEndLiveResizeNotification,
                    NSWindow.didBecomeKeyNotification,
                    NSWindow.didResignKeyNotification,
                    NSWindow.didExitFullScreenNotification,
                ]
                for name in names {
                    let obs = center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                        Task { @MainActor in self?.applyLayout() }
                    }
                    observers.append(obs)
                }
            }

            if let closeButton = window.standardWindowButton(.closeButton),
               let titlebarContainer = closeButton.superview?.superview,
               observedTitlebarContainer !== titlebarContainer {
                observedTitlebarContainer = titlebarContainer
                titlebarContainer.postsFrameChangedNotifications = true
                let obs = NotificationCenter.default.addObserver(
                    forName: NSView.frameDidChangeNotification,
                    object: titlebarContainer,
                    queue: .main
                ) { [weak self] _ in
                    Task { @MainActor in self?.applyLayout() }
                }
                observers.append(obs)
            }
            applyLayout()
        }

        func detachObservers() {
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
            observers.removeAll()
            observedTitlebarContainer = nil
        }

        private func applyLayout() {
            guard !isUpdating, let window else { return }
            guard let closeBtn = window.standardWindowButton(.closeButton),
                  let minBtn = window.standardWindowButton(.miniaturizeButton),
                  let zoomBtn = window.standardWindowButton(.zoomButton),
                  let titlebarView = closeBtn.superview,
                  let titlebarContainer = titlebarView.superview,
                  let parent = titlebarContainer.superview else { return }

            isUpdating = true
            defer { isUpdating = false }

            let targetY = parent.isFlipped ? 0 : (parent.bounds.height - barHeight)
            let desiredContainerFrame = NSRect(x: 0, y: targetY, width: parent.bounds.width, height: barHeight)
            if abs(titlebarContainer.frame.origin.y - desiredContainerFrame.origin.y) > 0.5 ||
                abs(titlebarContainer.frame.size.height - desiredContainerFrame.size.height) > 0.5 ||
                abs(titlebarContainer.frame.size.width - desiredContainerFrame.size.width) > 0.5 {
                titlebarContainer.frame = desiredContainerFrame
            }

            let desiredTitlebarBounds = titlebarContainer.bounds
            if abs(titlebarView.frame.size.width - desiredTitlebarBounds.width) > 0.5 ||
                abs(titlebarView.frame.size.height - desiredTitlebarBounds.height) > 0.5 ||
                abs(titlebarView.frame.origin.x) > 0.5 ||
                abs(titlebarView.frame.origin.y) > 0.5 {
                titlebarView.frame = desiredTitlebarBounds
            }

            for (btn, x) in [(closeBtn, CGFloat(14)), (minBtn, CGFloat(34)), (zoomBtn, CGFloat(54))] {
                let y = round((titlebarView.bounds.height - btn.frame.height) / 2.0)
                if abs(btn.frame.origin.x - x) > 0.5 || abs(btn.frame.origin.y - y) > 0.5 {
                    btn.setFrameOrigin(NSPoint(x: x, y: y))
                }
            }
        }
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
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.accentFg)
                .lineLimit(1)
                .padding(.horizontal, 13)
                .frame(minHeight: height, maxHeight: height)
                .background(disabled ? theme.accent.opacity(0.45) : theme.accent)
                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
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
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, 11)
                .frame(minHeight: height, maxHeight: height)
                .background(theme.elevated)
                .overlay(
                    RoundedRectangle(cornerRadius: theme.radiusSm)
                        .strokeBorder(highlighted ? theme.accent : theme.borderStrong, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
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
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(highlighted ? theme.textPrimary : theme.textSecondary)
                .lineLimit(1)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(highlighted ? theme.elevated : Color.clear)
                .overlay(
                    RoundedRectangle(cornerRadius: theme.radiusSm)
                        .strokeBorder(highlighted ? theme.accent : theme.borderSubtle, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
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
                .font(.system(size: 11.5, weight: .medium))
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

struct FerroCheckbox: View {
    @Environment(\.uiTheme) private var theme
    let label: String
    let checked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(checked ? theme.accent : theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(checked ? theme.accent : theme.borderStrong, lineWidth: 1))
                        .frame(width: 15, height: 15)
                    if checked {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(theme.accentFg)
                    }
                }
                Text(label)
                    .font(.system(size: 12, weight: .medium))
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
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
                if fullWidth { Spacer(minLength: 4) }
                Text("▾")
                    .font(.system(size: 10))
                    .foregroundStyle(theme.textMuted)
            }
            .padding(.horizontal, 10)
            .frame(minWidth: minWidth, maxWidth: fullWidth ? .infinity : nil, minHeight: height, maxHeight: height, alignment: .leading)
            .fixedSize(horizontal: !fullWidth, vertical: false)
            .background(RoundedRectangle(cornerRadius: theme.radiusSm).fill(theme.canvas))
            .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(isOpen ? theme.borderStrong : theme.borderSubtle, lineWidth: 1))
            .contentShape(Rectangle())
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
                        HStack(spacing: 8) {
                            Text(label(option))
                                .font(.system(size: 12, weight: selected ? .semibold : .regular))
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
                        .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? theme.textPrimary : theme.textSecondary)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(RoundedRectangle(cornerRadius: max(2, theme.radiusSm - 1)).fill(active ? theme.elevated : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: theme.radiusSm).fill(theme.canvas))
        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: 1))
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
                RoundedRectangle(cornerRadius: 2)
                    .fill(theme.elevated)
                    .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(theme.borderSubtle, lineWidth: 1))
                    .frame(height: 4)
                RoundedRectangle(cornerRadius: 2)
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

struct FerroSubbar<Leading: View, Trailing: View>: View {
    @Environment(\.uiTheme) private var theme
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            leading()
            Spacer(minLength: 8)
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
                let corner = max(2, theme.radiusSm - 1)
                Button { selection = tab } label: {
                    Text(label(tab))
                        .font(.system(size: 11.5, weight: .medium))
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
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: theme.radiusSm).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: 1))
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
