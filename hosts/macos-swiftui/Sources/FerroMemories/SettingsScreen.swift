import FerroMemoriesKit
import SwiftUI

// MARK: - Settings

struct SettingsScreen: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: theme.spaceLg) {
                Text("Settings").heading(.screen).accessibilityAddTraits(.isHeader)
                FerroSegmentedControl(selection: $model.settingsTab, options: SettingsTab.allCases, label: \.rawValue)
                Spacer(minLength: theme.spaceSm)
                Text("Version \(FerroMemoriesConstants.version)").font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, theme.spaceLg)
            .background(theme.surface)
            .overlay(alignment: .bottom) { HairLine() }
            switch model.settingsTab {
            case .general: GeneralSettings(model: model)
            case .log: ActivityLog(shown: LogPresentation(model.liveAuditEvents), clear: model.clearAuditLog)
            }
        }
    }
}

private struct GeneralSettings: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                AppearanceSetting(model: model)
                SettingRow("Start screen", "The tab that opens first.") {
                    FerroDropdown(selection: $model.defaultLanding, options: StartScreen.choices(visible: model.pinnedPillars), label: { $0.label }, minWidth: 170, height: 30)
                        .accessibilityLabel("Start screen")
                }
                VStack(alignment: .leading, spacing: theme.spaceMd) {
                    SettingText("Tabs", "Hide the tabs you don't use. Overview always stays.")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), alignment: .leading)], alignment: .leading, spacing: 10) {
                        ForEach(AppPillar.allCases.filter { $0.isCoreWorkspacePillar && $0 != .overview }) { tab in
                            FerroCheckbox(label: tab.label, checked: model.pinnedPillars.contains(tab)) { model.togglePillarPinned(tab) }
                        }
                    }
                }
                .settingBand()
                SettingRow("Menu bar only", "Hides the Dock icon. Open the window from the menu bar.") {
                    FerroToggleSwitch(isOn: model.trayOnlyMode) { model.trayOnlyMode.toggle() }
                        .accessibilityLabel("Menu bar only").accessibilityValue(model.trayOnlyMode ? "On" : "Off")
                }
                SettingRow("Protection", "Secrets are removed before a memory is saved. Memories for this Mac only are never sent.") {
                    Text("Always on").font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary)
                }
                SettingRow("Commands", "Scripts use the ferro-memories command. Agents get the same actions as tools.") {
                    FerroSecondaryButton("Copy the guide for agents", height: 30) { model.copyHelpLlms() }
                }
            }
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct AppearanceSetting: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel

    var body: some View {
        let appearance = model.appearance
        let shared = appearance.selection == .shared
        VStack(alignment: .leading, spacing: theme.spaceMd) {
            HStack(alignment: .top, spacing: theme.spaceLg) {
                SettingText("Appearance", [description(shared: shared, failed: appearance.lastError != nil), appearance.styleProblem?.sentence].compactMap(\.self).joined(separator: " "))
                    .help(appearance.styleProblem?.detail ?? "")
                Spacer(minLength: theme.spaceSm)
                if !shared { FerroSecondaryButton("Use the same as other Ferro apps", height: 30) { model.selectTheme(.shared) } }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                ForEach(AppAppearance.presets) { preset in
                    let active = appearance.selection.localPreferences?.theme == preset.id
                    let theme = self.theme.over(active ? .chosen : nil)
                    Button { model.selectTheme(.init(preferenceID: preset.id)) } label: {
                        HStack(spacing: theme.spaceSm) {
                            HStack(spacing: 0) { preset.canvas; preset.surface; preset.accent }
                                .frame(width: 42, height: 22)
                                .overlay(Rectangle().strokeBorder(theme.borderStrong, lineWidth: theme.borderWidth))
                            Text(preset.name).font(theme.bodyFont(.body, weight: active ? .semibold : .regular)).foregroundStyle(theme.textPrimary).lineLimit(1).minimumScaleFactor(0.75)
                            Spacer(minLength: 0)
                            if active { Image(systemName: "checkmark").font(theme.iconFont(.active)).foregroundStyle(theme.textPrimary).accessibilityHidden(true) }
                        }
                        .padding(.horizontal, 10).frame(minHeight: 38)
                        .controlFill(.clear, chosen: active)
                        .overlay(RoundedRectangle(cornerRadius: theme.buttonRadius).strokeBorder(active ? theme.chosenMark : theme.borderStrong, lineWidth: active ? theme.strongLine : theme.borderWidth))
                        .clipShape(RoundedRectangle(cornerRadius: theme.buttonRadius))
                        .contentShape(Rectangle())
                    }
                    .pressable(.filled)
                    .accessibilityLabel(preset.name)
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
        }
        .settingBand()
    }

    private func description(shared: Bool, failed: Bool) -> String {
        switch (shared, failed) {
        case (true, false): return "The same as your other Ferro apps: \(theme.name)."
        case (true, true): return "The shared appearance can't be read. This is \(theme.name)."
        case (false, false): return "\(theme.name), only in FerroMemories."
        case (false, true): return "The saved appearance can't be read. This is \(theme.name)."
        }
    }
}

// MARK: - Rows

private struct SettingText: View {
    @Environment(\.uiTheme) private var theme
    let title: String
    let detail: String
    init(_ title: String, _ detail: String) { self.title = title; self.detail = detail }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spaceXs) {
            Text(title).font(theme.bodyFont(.lead, weight: .semibold)).foregroundStyle(theme.textPrimary)
            Text(detail).font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct SettingRow<Control: View>: View {
    @Environment(\.uiTheme) private var theme
    let title: String
    let detail: String
    let control: Control
    init(_ title: String, _ detail: String, @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control()
    }

    var body: some View {
        HStack(alignment: .center, spacing: theme.spaceXl) {
            SettingText(title, detail)
            Spacer(minLength: theme.spaceSm)
            control
        }
        .settingBand()
    }
}

private struct SettingBand: ViewModifier {
    @Environment(\.uiTheme) private var theme

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 20).padding(.vertical, theme.spaceLg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { HairLine(betweenRows: true) }
    }
}

private extension View {
    func settingBand() -> some View { modifier(SettingBand()) }
}

// MARK: - The log

private struct ActivityLog: View {
    @Environment(\.uiTheme) private var theme
    let shown: LogPresentation
    let clear: () -> Void
    @State private var isAsking = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: theme.spaceLg) {
                Text(shown.entries.isEmpty ? "Nothing yet. What this app, your scripts and your agents do appears here." : "What this app, your scripts and your agents did, newest first.")
                    .font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary)
                Spacer(minLength: theme.spaceSm)
                if !shown.entries.isEmpty { FerroSecondaryButton("Clear…") { isAsking = true } }
            }
            .padding(.horizontal, 20).padding(.vertical, theme.spaceMd)
            .overlay(alignment: .bottom) { HairLine() }
            ScrollView {
                LazyVStack(spacing: 0) { ForEach(shown.entries) { row($0) } }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .confirmationDialog("Clear the log?", isPresented: $isAsking) {
            Button("Clear log", role: .destructive, action: clear)
        } message: {
            Text("This deletes every entry for good. Your memories stay.")
        }
    }

    private func row(_ entry: LogPresentation.Entry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spaceLg) {
            Text(entry.time, format: .dateTime.month(.abbreviated).day().hour().minute())
                .font(theme.bodyFont(.detail, weight: .regular)).monospacedDigit().foregroundStyle(theme.textSecondary).frame(width: 130, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.count == 1 ? entry.title : "\(entry.title), \(entry.count) times").font(theme.bodyFont(.reading, weight: .medium)).foregroundStyle(theme.textPrimary)
                if !entry.detail.isEmpty {
                    Text(entry.detail).font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: theme.spaceSm)
            if let failure = entry.failure { Text(failure).font(theme.bodyFont(.detail, weight: .semibold)).foregroundStyle(theme.danger) }
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .accessibilityElement(children: .combine)
        .overlay(alignment: .bottom) { HairLine(betweenRows: true) }
    }
}
