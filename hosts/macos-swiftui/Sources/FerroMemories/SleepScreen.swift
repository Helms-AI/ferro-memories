import FerroMemoriesKit
import SwiftUI

// MARK: - Activity & Sleep: what happened while nobody watched

struct SleepScreen: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        let shown = SleepPresentation(log: model.sleepLog, events: model.liveIngestEvents, selectedID: model.selectedRemovedId)
        VStack(spacing: 0) {
            SleepBand(model: model, shown: shown)
            HStack(spacing: 0) {
                ActivityList(model: model, shown: shown)
                Rectangle().fill(theme.borderSubtle).frame(width: 1)
                Group {
                    if let removed = shown.selected {
                        RemovedDetail(model: model, removed: removed).id(removed.id)
                    } else {
                        SleepSettings(model: model)
                    }
                }
                .frame(width: 440)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(theme.surface)
            }
        }
        .onAppear { model.refreshFromStore() }
    }
}

private struct SleepBand: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel
    let shown: SleepPresentation

    var body: some View {
        HStack(spacing: 24) {
            CharacterPicture(pose: .asleep).frame(width: 280).frame(minHeight: 168, maxHeight: .infinity).clipped()
            VStack(alignment: .leading, spacing: 8) {
                Text(shown.headline)
                    .font(theme.displayFont(20)).foregroundStyle(theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if let last = shown.lastRun {
                    Text("Last sleep: \(last.formatted(.relative(presentation: .named))). \(shown.lastSleep)")
                        .font(theme.bodyFont(13, weight: .regular)).foregroundStyle(theme.textSecondary)
                } else {
                    Text(shown.lastSleep).font(theme.bodyFont(13, weight: .regular)).foregroundStyle(theme.textSecondary)
                }
                Text("A memory is only removed when its file is gone and nobody used it for \(SleepLog.daysUnused) days.")
                    .font(theme.bodyFont(13, weight: .regular)).foregroundStyle(theme.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            FerroPrimaryButton(title: "Sleep now", height: 32) { model.triggerRemSleep() }.fixedSize()
        }
        .padding(.trailing, 20)
        .fixedSize(horizontal: false, vertical: true)
        .background(theme.surface)
        .overlay(alignment: .bottom) { HairLine() }
    }
}

// MARK: - The list

private struct ActivityList: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel
    let shown: SleepPresentation

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !shown.removed.isEmpty {
                    heading("Removed, and kept for \(SleepLog.daysKept) days")
                    ForEach(shown.removed) { removed in
                        RemovedRow(removed: removed, selected: removed.id == shown.selected?.id) {
                            model.selectedRemovedId = removed.id == shown.selected?.id ? nil : removed.id
                        }
                    }
                }
                HStack(alignment: .lastTextBaseline) {
                    heading("Learned from your agents")
                    Spacer(minLength: 8)
                    FerroSecondaryButton(model.isSyncing ? "Reading…" : "Read sessions now") { model.syncHarnessesNow() }
                        .disabled(model.isSyncing)
                        .padding(.bottom, 6)
                }
                ForEach(shown.learned) { LearnedRow(learned: $0) }
                if let quiet = shown.quiet {
                    note(quiet)
                } else if shown.learned.isEmpty {
                    note("Nothing yet. FerroMemories reads the sessions of your agents on this Mac and keeps what they fixed.")
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(theme.bodyFont(12.5, weight: .semibold)).foregroundStyle(theme.textSecondary)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 14)
            .padding(.bottom, 6)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(theme.bodyFont(12.5, weight: .regular)).foregroundStyle(theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 10)
            .overlay(alignment: .top) { HairLine() }
    }
}

private struct RemovedRow: View {
    @Environment(\.uiTheme) private var theme
    let removed: SleepPresentation.Removed
    let selected: Bool
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(removed.title).font(theme.bodyFont(13, weight: .semibold)).foregroundStyle(theme.textPrimary).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(removed.timeLeft).font(theme.bodyFont(12, weight: .regular)).foregroundStyle(theme.textSecondary).fixedSize()
                }
                Text(removed.atom.summary).font(theme.bodyFont(12.5, weight: .regular)).foregroundStyle(theme.textSecondary).lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? theme.elevated : hovering ? theme.surface : .clear)
            .overlay(alignment: .leading) { if selected { Rectangle().fill(theme.accent).frame(width: 3) } }
            .overlay(alignment: .top) { HairLine() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct LearnedRow: View {
    @Environment(\.uiTheme) private var theme
    let learned: SleepPresentation.Learned

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(learned.text).font(theme.bodyFont(13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                Text(learned.detail).font(theme.bodyFont(12.5, weight: .regular)).foregroundStyle(theme.textSecondary)
            }
            Spacer(minLength: 8)
            Text(learned.at.formatted(.relative(presentation: .named)))
                .font(theme.bodyFont(12, weight: .regular)).foregroundStyle(theme.textSecondary).fixedSize()
        }
        .padding(.vertical, 9)
        .overlay(alignment: .top) { HairLine() }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - The side panel

private struct RemovedDetail: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel
    let removed: SleepPresentation.Removed

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(removed.atom.kind.displayName).font(theme.bodyFont(12.5, weight: .regular)).foregroundStyle(theme.textSecondary)
                    Text(removed.title).font(theme.displayFont(17)).foregroundStyle(theme.textPrimary).accessibilityAddTraits(.isHeader)
                    Text(removed.atom.body).font(theme.bodyFont(14, weight: .regular)).foregroundStyle(theme.textPrimary).lineSpacing(4)
                    ForEach(removed.atom.citedPaths, id: \.self) { path in
                        Text("\(path) is gone").font(theme.monoFont(12)).foregroundStyle(theme.textSecondary)
                    }
                    Text("Last used \(max(removed.atom.createdAt, removed.atom.lastRecalledAt).formatted(date: .long, time: .omitted))")
                        .font(theme.bodyFont(12.5, weight: .regular)).foregroundStyle(theme.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                FerroSecondaryButton("Bring back", highlighted: true, height: 32) { model.bringBack(removed) }
                FerroSecondaryButton("Close", height: 32) { model.selectedRemovedId = nil }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22)
            .frame(height: 56)
            .overlay(alignment: .top) { HairLine() }
        }
    }
}

private struct SleepSettings: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    private var mode: Binding<SleepScheduleMode> {
        Binding(get: { SleepScheduleMode(rawValue: model.sleepSchedule) ?? .idleOnAC }, set: { model.sleepSchedule = $0.rawValue })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    title("When to sleep")
                    FerroDropdown(selection: mode, options: SleepScheduleMode.allCases, label: { $0.title }, height: 32, fullWidth: true)
                    note(mode.wrappedValue.note)
                }
                VStack(alignment: .leading, spacing: 14) {
                    title("What sleep may do")
                    setting("Remove unused memories", "Only when the file is gone and nobody used them for \(SleepLog.daysUnused) days. Pinned memories stay.", isOn: $model.autoPruneEnabled)
                    setting("Offer memories to your team", "They wait under Sharing. Nothing is sent until you approve it.", isOn: $model.stageAirlockEnabled)
                }
                if model.store.redactionsApplied > 0 || !model.store.deadLetters.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        title("Kept out of your memories")
                        if model.store.redactionsApplied > 0 { note("Secrets blanked before saving: \(model.store.redactionsApplied)") }
                        if !model.store.deadLetters.isEmpty { note("Memories refused because they cite a secret file: \(model.store.deadLetters.count)") }
                    }
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(theme.displayFont(15)).foregroundStyle(theme.textPrimary).accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(theme.bodyFont(12.5, weight: .regular)).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
    }

    private func setting(_ name: String, _ explanation: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(theme.bodyFont(13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                note(explanation)
            }
            Spacer(minLength: 0)
            FerroToggleSwitch(isOn: isOn.wrappedValue) { isOn.wrappedValue.toggle() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityHint(explanation)
        .accessibilityValue(isOn.wrappedValue ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { isOn.wrappedValue.toggle() }
    }
}
