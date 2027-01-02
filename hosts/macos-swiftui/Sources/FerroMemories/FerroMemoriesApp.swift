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
                .environment(\.uiTheme, style)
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
                            .font(.custom("Syne", size: 13))
                            .foregroundStyle(theme.textPrimary)
                        + Text("MEMORIES")
                            .font(.custom("Syne", size: 13))
                            .foregroundStyle(theme.accent)
                    )
                    .tracking(1.0)
                }
                .padding(.leading, FerroTitlebarMetrics.contentInset)

                Spacer(minLength: 12)

                // Segmented pillar bar. It sits in the row, so it can never cover its neighbours.
                HStack(spacing: 2) {
                    ForEach(AppPillar.allCases.filter { $0.isCoreWorkspacePillar && model.pinnedPillars.contains($0) }) { pillar in
                        let active = model.activePillar == pillar
                        let corner = theme.insideRadius
                        Button { model.selectPillar(pillar) } label: {
                            Text(pillar.label)
                                .font(theme.bodyFont(12, weight: .medium))
                                .foregroundStyle(active ? theme.textPrimary : theme.textSecondary)
                                .padding(.horizontal, 11)
                                .frame(height: 26)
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
                .padding(3)
                .background(RoundedRectangle(cornerRadius: theme.radiusSm).fill(theme.canvas))
                .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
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
                        Image(systemName: "gearshape")
                            .font(.system(size: 13))
                            .foregroundStyle(model.activePillar == .settings ? theme.textPrimary : theme.textSecondary)
                            .frame(width: 28, height: 28)
                            .background(RoundedRectangle(cornerRadius: theme.buttonRadius).fill(model.activePillar == .settings ? theme.elevated : theme.surface))
                            .overlay(RoundedRectangle(cornerRadius: theme.buttonRadius).strokeBorder(model.activePillar == .settings ? theme.borderStrong : theme.borderSubtle, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: theme.buttonRadius))
                    }
                    .buttonStyle(.plain)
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
