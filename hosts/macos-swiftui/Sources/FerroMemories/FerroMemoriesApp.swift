import AppKit
import FerroMemoriesKit
import FerroUIWindow
import SwiftUI

@main
struct FerroMemoriesApp: App {
    @State private var model = FerroMemoriesAppModel()
    @State private var trayHud: TrayBrainHudController?

    init() {
        ThemeFonts.registerBundledFonts()
    }

    var body: some Scene {
        WindowGroup(BuildIdentity.name) {
            let style = model.appearance.style
            FerroMemoriesRootShell(model: model)
                .uiTheme(style)
                .preferredColorScheme(style.colorScheme)
                .tint(style.accent)
                .onChange(of: style.id, initial: true) { model.syncThemeToCore() }
                .frame(minWidth: 1180, minHeight: 720)
                .onAppear {
                    if trayHud == nil {
                        let hud = TrayBrainHudController(
                            model: model,
                            openApp: {
                                NSApp.setActivationPolicy(.regular)
                                NSApp.activate(ignoringOtherApps: true)
                                for win in NSApp.windows where win.canBecomeKey {
                                    win.makeKeyAndOrderFront(nil)
                                }
                            },
                            hideApp: {
                                for win in NSApp.windows where win.canBecomeKey {
                                    win.orderOut(nil)
                                }
                                if model.trayOnlyMode {
                                    NSApp.setActivationPolicy(.accessory)
                                }
                            }
                        )
                        trayHud = hud
                        model.onTrayChanged = { [weak hud] in
                            hud?.rebuildMenu()
                        }
                        model.startLiveServices()
                    }
                    model.applyActivationPolicy(hideWindowWhenAccessory: true)
                }
                .onChange(of: model.trayOnlyMode) { _, _ in
                    model.applyActivationPolicy(hideWindowWhenAccessory: false)
                    trayHud?.rebuildMenu()
                }
                .onDisappear {
                    if !model.trayOnlyMode {
                        model.shutdown()
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1380, height: 840)
    }
}

struct FerroMemoriesRootShell: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        let lensBinding = Binding<ContextLens>(
            get: { model.activeLens },
            set: { model.selectLens($0) }
        )

        VStack(spacing: 0) {
            // Bar 1: Unified Frameless 50pt Ferro Topbar (traffic lights vertically centered at cy = 25pt)
            HStack(spacing: 12) {
                // Brand Lockup cleared past traffic lights
                HStack(spacing: 8) {
                    if let img = ferroMemoriesIconImage() {
                        Image(nsImage: img)
                            .resizable()
                            .frame(width: 22, height: 22)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    (
                        Text("FERRO")
                            .font(.wordmark)
                            .foregroundStyle(theme.textPrimary)
                        + Text("MEMORIES")
                            .font(.wordmark)
                            .foregroundStyle(theme.accent)
                    )
                    .tracking(1.0)
                }
                .padding(.leading, FerroTitlebarMetrics.contentInset)

                Spacer(minLength: 12)

                // Segmented pillar bar. It sits in the row, so it can never cover its neighbours.
                HStack(spacing: 2) {
                    ForEach(AppPillar.allCases.filter { $0.isCoreWorkspacePillar && model.pinnedPillars.contains($0) }) { pillar in
                        Button { model.selectPillar(pillar) } label: {
                            TabLabel(title: pillar.label, active: model.activePillar == pillar, size: .control, padding: 11, height: 26)
                        }
                        .pressable(.row)
                    }
                }
                .tabFrame(theme.canvas, inset: 3)
                .fixedSize()

                Spacer(minLength: 12)

                // Trailing Utility Cluster: Custom FerroDropdown Lens + Live Brain State + Settings Icon
                HStack(spacing: 8) {
                    FerroDropdown(
                        selection: lensBinding,
                        options: [ContextLens.auto, .repoOnly, .allWork, .isolated],
                        label: { $0.displayName },
                        prefix: "Look in",
                        minWidth: 168,
                        height: 28
                    )

                    let statusLabel: String = model.isSyncing
                        ? "Syncing…"
                        : (model.status.airlockPendingCount > 0 ? "\(model.status.airlockPendingCount) to review" : "Ready")
                    let statusColor: Color = model.isSyncing
                        ? theme.info
                        : (model.status.airlockPendingCount > 0 ? theme.warning : theme.success)

                    FerroStatusDot(label: statusLabel, color: statusColor)
                        .padding(.horizontal, 4)

                    Button { model.selectPillar(.settings) } label: {
                        SettingsIcon(active: model.activePillar == .settings)
                    }
                    .pressable(.filled)
                    .accessibilityLabel("Settings")
                }
                .padding(.trailing, 14)
            }
            .frame(height: FerroTitlebarMetrics.barHeight)
            .background(theme.surface)
            .overlay(alignment: .bottom) { Rectangle().fill(theme.borderSubtle).frame(height: 1) }

            // Active Surface Body (each screen owns at most ONE 44pt contextual bar + ONE primary CTA)
            Group {
                switch model.activePillar {
                case .overview: HomeScreen(model: model)
                case .graph: MapScreen(model: model)
                case .search: SearchScreen(model: model)
                case .activitySleep: SleepScreen(model: model)
                case .synapse: SharingScreen(model: model)
                case .vaults: VaultsScreen(model: model)
                case .harnesses: AgentsScreen(model: model)
                case .settings: SettingsScreen(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(theme.canvas)
        }
        .background(FerroTitlebarChrome())
        .ignoresSafeArea(.container, edges: .top)
    }
}

private struct SettingsIcon: View {
    @Environment(\.uiTheme) private var base
    @Environment(\.controlPhase) private var phase
    let active: Bool

    var body: some View {
        let theme = base.over(active ? .chosen : phase == .idle ? nil : .hover)
        Image(systemName: "gearshape")
            .font(theme.iconFont(.settings))
            .foregroundStyle(active ? theme.textPrimary : theme.textSecondary)
            .frame(width: 28, height: 28)
            .controlFill(active ? theme.elevated : theme.surface, chosen: active, radius: theme.buttonRadius)
            .overlay(RoundedRectangle(cornerRadius: theme.buttonRadius).strokeBorder(active ? theme.borderStrong : theme.borderSubtle, lineWidth: theme.borderWidth))
            .clipShape(RoundedRectangle(cornerRadius: theme.buttonRadius))
    }
}
