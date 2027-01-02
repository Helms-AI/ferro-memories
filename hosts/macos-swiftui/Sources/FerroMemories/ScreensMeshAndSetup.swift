import FerroMemoriesKit
import SwiftUI

// MARK: - 7. Harness Installer, Rollback, Async Embedder Probes & Keychain BYO Keys

struct HarnessEmbedderView: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        let selectedHarness = model.detectedHarnesses.first(where: { $0.id == model.selectedHarnessId }) ?? model.detectedHarnesses.first

        VStack(spacing: 0) {
            FerroSubbar {
                HStack(spacing: 10) {
                    FerroStatusDot(label: "\(model.detectedHarnesses.count) harnesses detected", color: theme.success)
                    Text("@ferro/harness-discovery@1 · backup-preserving atomic diff install")
                        .font(theme.monoFont(11))
                        .foregroundStyle(theme.textMuted)
                }
            } trailing: {
                HStack(spacing: 8) {
                    FerroSecondaryButton(model.isProbingRuntimes ? "Probing…" : "Rescan & Probe", height: 28) {
                        model.rescanHarnesses()
                    }
                    FerroPrimaryButton(title: "Install Selected Diff", disabled: selectedHarness == nil) {
                        model.installSelectedHarness()
                    }
                }
            }

            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 14) {
                    FerroCard {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Detected AI Coding Harnesses").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Text("Select a harness to preview, install, uninstall, or roll back").font(.system(size: 11.5)).foregroundStyle(theme.textMuted)
                            }
                            Spacer()
                            Text("\(model.detectedHarnesses.filter(\.installed).count) wired").font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                        }

                        if !model.harnessStatusMessage.isEmpty {
                            Text(model.harnessStatusMessage)
                                .font(theme.monoFont(10.5))
                                .foregroundStyle(theme.info)
                        }

                        ScrollView {
                            VStack(spacing: 7) {
                                ForEach(model.detectedHarnesses) { item in
                                    Button {
                                        model.selectedHarnessId = item.id
                                        model.refreshHarnessBackups()
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text("\(item.displayName) · \(item.configDir)")
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .foregroundStyle(theme.textPrimary)
                                                    .lineLimit(1)
                                                Text("vendor: \(item.vendor) · 0 secrets read")
                                                    .font(theme.monoFont(10.5))
                                                    .foregroundStyle(theme.textMuted)
                                            }
                                            Spacer()
                                            FerroStatusDot(label: item.installed ? "Installed" : "Ready", color: item.installed ? theme.success : theme.warning)
                                        }
                                        .padding(9)
                                        .background(theme.elevated)
                                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(item.id == selectedHarness?.id ? theme.accent : theme.borderSubtle, lineWidth: 1))
                                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .frame(maxHeight: 240)
                    }

                    if let sel = selectedHarness {
                        let liveDiff = SmartAutoDetect.diffPreviewFor(
                            harnessId: sel.id,
                            configDir: sel.configDir,
                            includeMcp: model.harnessInstallMcp,
                            includeSkill: model.harnessInstallSkill,
                            includePrimingHook: model.harnessInstallHook
                        )
                        FerroCard {
                            HStack {
                                Text("Config Diff · \(sel.displayName)").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Spacer()
                                HStack(spacing: 12) {
                                    FerroCheckbox(label: "MCP", checked: model.harnessInstallMcp) { model.harnessInstallMcp.toggle() }
                                    FerroCheckbox(label: "SKILL.md", checked: model.harnessInstallSkill) { model.harnessInstallSkill.toggle() }
                                    FerroCheckbox(label: "150-tok Hook", checked: model.harnessInstallHook) { model.harnessInstallHook.toggle() }
                                }
                            }
                            Text(liveDiff)
                                .font(theme.monoFont(11))
                                .foregroundStyle(theme.success)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(theme.canvas)
                                .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                            HStack(spacing: 8) {
                                if sel.installed {
                                    FerroQuietButton(title: "Uninstall") { model.uninstallSelectedHarness() }
                                }
                                if let latestBackup = model.harnessBackups.first {
                                    FerroQuietButton(title: "Rollback (\(latestBackup.lastPathComponent))") {
                                        model.rollbackSelectedHarness(backupURL: latestBackup)
                                    }
                                }
                                Spacer()
                                Text("\(model.harnessBackups.count) backup\(model.harnessBackups.count == 1 ? "" : "s")")
                                    .font(theme.monoFont(10))
                                    .foregroundStyle(theme.textMuted)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)

                // Right: Embedders, CoreML Downloader & Keychain BYO API Key Sheet
                ScrollView {
                    VStack(spacing: 14) {
                        FerroCard {
                            HStack {
                                Text("Smart Auto-Detect @ferro/embedder@1").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Spacer()
                                FerroQuietButton(title: "BYO API Keys") { model.showByoKeySheet.toggle() }
                            }
                            Text("Choose freely between zero-download, Apple Neural Engine, CoreML, local runtimes, or Keychain BYO APIs")
                                .font(.system(size: 11.5)).foregroundStyle(theme.textMuted)

                            ForEach(model.embedders) { opt in
                                Button {
                                    model.selectEmbedder(opt.id)
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("\(opt.tier) · \(opt.displayName)").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                            Text(opt.detail).font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                        }
                                        Spacer()
                                        if opt.recommended {
                                            FerroCategoryTag("Recommended", tint: theme.success)
                                        } else {
                                            FerroCategoryTag(opt.footprint)
                                        }
                                    }
                                    .padding(10)
                                    .background(theme.elevated)
                                    .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(model.activeEmbedderId == opt.id ? theme.accent : theme.borderSubtle, lineWidth: 1))
                                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if model.showByoKeySheet {
                            FerroCard(highlighted: true) {
                                HStack {
                                    Text("Tier 2 BYO API Keys (macOS Keychain Only)").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Spacer()
                                    FerroQuietButton(title: "Close") { model.showByoKeySheet = false }
                                }
                                Text("Keys are stored exclusively in macOS Keychain (`ai.helms.ferromemories`), never logged or written to JSON.")
                                    .font(.system(size: 11)).foregroundStyle(theme.textMuted)
                                HStack(spacing: 8) {
                                    FerroDropdown(
                                        selection: $model.selectedByoVendor,
                                        options: ByoApiVendor.allCases,
                                        label: { $0.displayName },
                                        minWidth: 140,
                                        height: 28
                                    )
                                    SecureField("Enter API key…", text: $model.byoKeyDraft)
                                        .textFieldStyle(.plain)
                                        .font(theme.monoFont(11.5))
                                        .foregroundStyle(theme.textPrimary)
                                        .padding(7)
                                        .background(theme.canvas)
                                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                                    FerroSecondaryButton("Save", highlighted: true, height: 28) { model.saveByoKey() }
                                }
                                HStack(spacing: 10) {
                                    ForEach(ByoApiVendor.allCases) { v in
                                        let set = model.hasByoKey(for: v)
                                        HStack(spacing: 4) {
                                            FerroStatusDot(label: v.displayName, color: set ? theme.success : theme.textMuted)
                                            if set {
                                                FerroQuietButton(title: "Clear") { model.deleteByoKey(for: v) }
                                            }
                                        }
                                    }
                                }
                                if !model.byoKeyStatusMessage.isEmpty {
                                    Text(model.byoKeyStatusMessage)
                                        .font(theme.monoFont(10.5))
                                        .foregroundStyle(theme.success)
                                }
                            }
                        }

                        FerroCard {
                            HStack {
                                Text("CoreML / MLX Model Status").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Spacer()
                                FerroStatusDot(label: "Apple Silicon", color: theme.success)
                            }
                            HStack {
                                FerroDropdown(
                                    selection: Binding(
                                        get: { model.selectedCoreMlModel },
                                        set: { model.updateCoreMlModel($0) }
                                    ),
                                    options: CoreMlMlxEmbedder.catalog.map(\.id),
                                    label: { id in
                                        if let s = CoreMlMlxEmbedder.catalog.first(where: { $0.id == id }) {
                                            return "\(s.id) (\(s.approximateSizeMB) MB)"
                                        }
                                        return id
                                    },
                                    minWidth: 230,
                                    height: 28
                                )
                                Spacer()
                                FerroSecondaryButton(model.isDownloadingModel ? "Downloading…" : "Download & Verify", height: 28) {
                                    model.downloadCoreMlModel()
                                }
                            }
                            Text(model.coreMlStatusText)
                                .font(theme.monoFont(10.5))
                                .foregroundStyle(theme.textSecondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(18)
        }
    }
}

// MARK: - 8. Settings, Appearance, Pinned Pillars, Help & Live Audit Log

private struct AppearanceCard: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel

    var body: some View {
        let appearance = model.appearance
        let shared = appearance.selection == .shared
        FerroCard {
            HStack {
                Text("Appearance")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(theme.textPrimary)
                Spacer()
                if !shared {
                    FerroSecondaryButton("Follow shared appearance") {
                        model.selectTheme(.shared)
                    }
                }
            }
            if appearance.lastError != nil {
                Text(shared
                     ? "Shared appearance unavailable. Showing \(theme.name)."
                     : "Saved theme unavailable. Showing \(theme.name).")
                    .foregroundStyle(theme.warning)
            } else {
                Text(shared ? "Following shared appearance · \(theme.name)" : "FerroMemories only · \(theme.name)")
                    .foregroundStyle(theme.textSecondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 10)], spacing: 10) {
                ForEach(AppAppearance.presets) { preset in
                    let active = appearance.selection.localPreferences?.theme == preset.id
                    Button {
                        model.selectTheme(.init(preferenceID: preset.id))
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 4) {
                                swatch(preset.canvas)
                                swatch(preset.surface)
                                swatch(preset.accent)
                                Spacer()
                                if active {
                                    Image(systemName: "checkmark").foregroundStyle(theme.accent)
                                }
                            }
                            Text(preset.name).font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.textPrimary)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.elevated)
                        .overlay(RoundedRectangle(cornerRadius: theme.buttonRadius)
                            .strokeBorder(active ? theme.accent : theme.borderSubtle, lineWidth: active ? 1.5 : 1))
                        .clipShape(RoundedRectangle(cornerRadius: theme.buttonRadius))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(preset.name)
                    .accessibilityHint("Use this theme in FerroMemories only")
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
        }
    }

    private func swatch(_ color: Color) -> some View {
        Circle().fill(color)
            .overlay(Circle().strokeBorder(theme.borderStrong, lineWidth: 0.7))
            .frame(width: 12, height: 12)
    }
}


struct SettingsCliMcpView: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    private static let clockFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var body: some View {
        VStack(spacing: 0) {
            FerroSubbar {
                HStack(spacing: 10) {
                    FerroSubbarTabs(selection: $model.settingsTab, options: SettingsTab.allCases, label: \.rawValue)
                    FerroStatusDot(label: model.pluginLockstepLabel, color: theme.success)
                }
            } trailing: {
                HStack(spacing: 8) {
                    FerroSecondaryButton("Copy help --llms", height: 28) { model.copyHelpLlms() }
                    FerroPrimaryButton(title: "Verify All 5-Trap Gates") { model.runAll5TrapSelfCheck() }
                }
            }

            Group {
                switch model.settingsTab {
                case .workspace:
                    VStack(spacing: 14) {
                        if !model.gateVerificationSummary.isEmpty {
                            HStack {
                                FerroStatusDot(label: model.gateVerificationSummary, color: theme.success)
                                Spacer()
                                FerroQuietButton(title: "Dismiss") { model.gateVerificationSummary = "" }
                            }
                            .padding(10)
                            .background(theme.success.opacity(0.12))
                            .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.success, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                        }

                        HStack(alignment: .top, spacing: 14) {
                            AppearanceCard(model: model)

                            VStack(alignment: .leading, spacing: 10) {
                                Text("Landing Mode, Pin-able Pillars & Safety").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)

                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Default Landing View").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                        Text("Choose which surface opens on launch").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                    }
                                    Spacer()
                                    FerroDropdown(selection: $model.defaultLanding, options: AppPillar.allCases.filter(\.isCoreWorkspacePillar), label: { $0.label }, minWidth: 150, height: 26)
                                }
                                .padding(9).background(theme.elevated).clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Pin-able Topbar Pillars (Overview & Settings locked)").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.textSecondary)
                                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                                        ForEach(AppPillar.allCases.filter { $0.isCoreWorkspacePillar && $0 != .overview }) { pillar in
                                            FerroCheckbox(label: pillar.label, checked: model.pinnedPillars.contains(pillar)) {
                                                model.togglePillarPinned(pillar)
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                    }
                                }
                                .padding(10).background(theme.elevated).clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Tray-Only / Headless Mode").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                        Text("Runs silently in the menu bar with window hidden").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                    }
                                    Spacer()
                                    FerroToggleSwitch(isOn: model.trayOnlyMode) { model.trayOnlyMode.toggle() }
                                }
                                .padding(9).background(theme.elevated).clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Hard Security Floor & Ring-0 Sovereignty").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                        Text("GuardedPipeline secret redaction & E_RING_VIOLATION cannot be disabled").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                    }
                                    Spacer()
                                    FerroCategoryTag("On · Protected", tint: theme.success)
                                }
                                .padding(9).background(theme.elevated).clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                Spacer(minLength: 0)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .background(theme.surface)
                            .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                case .cliMcp:
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("1:1 CLI == stdio MCP (`ferro-memories`)").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.textPrimary)
                            Text("· \(model.coreAuditOk ? "Core audit verified" : "Core audit warning")")
                                .font(theme.monoFont(11))
                                .foregroundStyle(theme.textMuted)
                            Spacer()
                            FerroSegmentedControl(selection: $model.cliViewTab, options: ["help --llms", "23 Verbs"], label: { $0 })
                        }
                        ScrollView {
                            if model.cliViewTab == "help --llms" {
                                let bytes = model.cachedHelpLlms.utf8.count
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("$ ferro-memories help --llms   (\(bytes) B)")
                                        .font(theme.monoFont(11))
                                        .foregroundStyle(theme.info)
                                    Text(model.cachedHelpLlms)
                                        .font(theme.monoFont(11))
                                        .foregroundStyle(theme.textSecondary)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                Text("memories_status · memories_sync · memories_watch · memories_briefing · memories_search · memories_get · memories_why · memories_fix · memories_remember · memories_supersede · memories_pin · memories_forget · memories_graduate · memories_route_explain · memories_sleep · memories_synapse · memories_tune · memories_hygiene · memories_feedback · memories_tui · memories_mcp · memories_help_json · memories_help_llms")
                                    .font(theme.monoFont(11.5))
                                    .foregroundStyle(theme.textSecondary)
                                    .padding(12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(theme.surface)
                    .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                case .auditLog:
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Live CLI / MCP Policy Audit Log").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.textPrimary)
                            Spacer()
                            Text("\(model.liveAuditEvents.count) events").font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                            if !model.liveAuditEvents.isEmpty {
                                FerroQuietButton(title: "Clear") { model.clearAuditLog() }
                            }
                        }

                        if model.liveAuditEvents.isEmpty {
                            Text("No audit events recorded yet. Actions from the app, CLI, and MCP server will appear here in real time.")
                                .font(.system(size: 12))
                                .foregroundStyle(theme.textMuted)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(theme.elevated)
                                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                            Spacer(minLength: 0)
                        } else {
                            ScrollView {
                                LazyVStack(spacing: 6) {
                                    ForEach(model.liveAuditEvents) { ev in
                                        HStack(spacing: 10) {
                                            Text(Self.clockFmt.string(from: ev.timestamp)).font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted).frame(width: 56, alignment: .leading)
                                            Text(ev.harness).font(.system(size: 11.5, weight: .medium)).foregroundStyle(theme.textPrimary).frame(width: 82, alignment: .leading)
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(ev.command).font(theme.monoFont(11)).foregroundStyle(theme.info).lineLimit(1)
                                                Text(ev.detail.isEmpty ? ev.atomId : ev.detail).font(.system(size: 11)).foregroundStyle(theme.textSecondary).lineLimit(1)
                                            }
                                            Spacer()
                                            FerroStatusDot(label: ev.ok ? "Allowed" : (ev.errorCode.isEmpty ? "Blocked" : ev.errorCode), color: ev.ok ? theme.success : theme.danger)
                                        }
                                        .padding(9)
                                        .background(theme.elevated)
                                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(theme.surface)
                    .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
