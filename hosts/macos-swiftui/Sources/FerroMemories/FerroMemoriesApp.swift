import AppKit
import FerroMemoriesKit
import SwiftUI

@main
struct FerroMemoriesApp: App {
    @State private var model = FerroMemoriesAppModel()
    @State private var trayHud: TrayBrainHudController?

    init() {
        ThemeFonts.registerBundledFonts()
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("FerroMemories") {
            FerroMemoriesRootShell(model: model)
                .environment(\.uiTheme, model.theme)
                .preferredColorScheme(model.theme.isDark ? .dark : .light)
                .frame(minWidth: 1120, minHeight: 700)
                .onAppear {
                    if trayHud == nil {
                        let hud = TrayBrainHudController(model: model) {
                            NSApp.activate(ignoringOtherApps: true)
                            NSApp.windows.first?.makeKeyAndOrderFront(nil)
                        }
                        trayHud = hud
                        model.onTrayChanged = { [weak hud] in
                            hud?.rebuildMenu()
                        }
                    }
                    NSApp.activate(ignoringOtherApps: true)
                }
                .onDisappear {
                    if !model.trayOnlyMode {
                        model.shutdown()
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1320, height: 820)
    }
}

struct FerroMemoriesRootShell: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel

    var body: some View {
        VStack(spacing: 0) {
            // Bar 1: Frameless Ferro Topbar
            HStack(spacing: 12) {
                Spacer().frame(width: 68)
                HStack(spacing: 8) {
                    if let url = Bundle.module.url(forResource: "ferro-memories-icon-512", withExtension: "png"),
                       let img = NSImage(contentsOf: url) {
                        Image(nsImage: img)
                            .resizable()
                            .frame(width: 24, height: 24)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    HStack(spacing: 0) {
                        Text("FERRO").font(theme.displayFont(13.5)).foregroundStyle(theme.textPrimary)
                        Text("MEMORIES").font(theme.displayFont(13.5)).foregroundStyle(theme.accent)
                    }
                }

                Spacer()

                HStack(spacing: 3) {
                    ForEach(AppPillar.allCases.filter { model.pinnedPillars.contains($0) }) { pillar in
                        Button {
                            model.selectPillar(pillar)
                        } label: {
                            Text(pillar.label)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(model.activePillar == pillar ? theme.textPrimary : theme.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(model.activePillar == pillar ? theme.elevated : Color.clear)
                                .overlay(
                                    RoundedRectangle(cornerRadius: theme.radiusSm)
                                        .strokeBorder(model.activePillar == pillar ? theme.borderStrong : Color.clear, lineWidth: 1)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer()

                FerroStatusDot(label: "Brain Ready", color: theme.success)
            }
            .padding(.horizontal, 16)
            .frame(height: 50)
            .background(theme.surface)
            .overlay(alignment: .bottom) { Rectangle().fill(theme.borderSubtle).frame(height: 1) }

            // Bar 2: Context Lens & Primary Action Bar (Chrome ceiling <= 2 bars)
            HStack(spacing: 10) {
                Menu {
                    ForEach(ContextLens.allCases) { lens in
                        Button(lens.displayName) { model.selectLens(lens) }
                    }
                } label: {
                    Text("Lens: \(model.activeLens.displayName) ▾")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(theme.elevated)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                }
                .menuStyle(.borderlessButton)

                Text("repo: \(model.workingContext.repoSlug) · branch: \(model.workingContext.branch) · embedder: \(model.activeEmbedderId)")
                    .font(theme.monoFont(11.5))
                    .foregroundStyle(theme.textMuted)
                    .lineLimit(1)

                Spacer()

                if !model.statusBanner.isEmpty {
                    Text(model.statusBanner)
                        .font(theme.monoFont(11))
                        .foregroundStyle(theme.success)
                        .lineLimit(1)
                }

                FerroSecondaryButton("Debug Retrieval") { model.selectPillar(.search) }
                FerroPrimaryButton(title: "Run REM Sleep") { model.triggerRemSleep() }
            }
            .padding(.horizontal, 18)
            .frame(height: 44)
            .background(theme.canvas)
            .overlay(alignment: .bottom) { Rectangle().fill(theme.borderSubtle).frame(height: 1) }

            // Active Surface
            Group {
                switch model.activePillar {
                case .overview: BrainOverviewView(model: model)
                case .graph: KnowledgeGraphView(model: model)
                case .search: SearchDebuggerView(model: model)
                case .activitySleep: BrainActivitySleepView(model: model)
                case .synapse: SynapseMeshView(model: model)
                case .vaults: VaultsRoutingView(model: model)
                case .harnesses: HarnessEmbedderView(model: model)
                case .settings: SettingsCliMcpView(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.canvas)
        }
    }
}
