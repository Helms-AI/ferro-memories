import FerroMemoriesKit
import SwiftUI

// MARK: - Activity & Sleep: what happened while nobody watched

struct SleepScreen: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        let shown = SleepPresentation(
            clock: model.sleepClock, setAside: model.quarantinedAtoms, events: model.liveIngestEvents, selectedID: model.selectedRemovedId
        )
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
                .background(theme.rail)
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
        HStack(spacing: theme.spaceXl) {
            CharacterPicture(pose: .asleep).frame(width: 280).frame(minHeight: 168, maxHeight: .infinity).clipped()
            VStack(alignment: .leading, spacing: theme.spaceSm) {
                Text(shown.headline)
                    .heading(.screen)
                    .accessibilityAddTraits(.isHeader)
                if let last = shown.lastRun {
                    Text("Last sleep: \(last.formatted(.relative(presentation: .named))). \(shown.lastSleep)")
                        .font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary)
                } else {
                    Text(shown.lastSleep).font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary)
                }
                Text("Sleep deletes nothing. What it sets aside stays below until you bring it back or delete it.")
                    .font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, theme.spaceLg)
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
                HStack(alignment: .lastTextBaseline) {
                    heading("Set aside")
                    Spacer(minLength: theme.spaceSm)
                    TidyMenu(model: model).padding(.bottom, 6)
                }
                if shown.removed.isEmpty {
                    note("Nothing. Agents can find all your memories.")
                } else {
                    ForEach(shown.removed) { removed in
                        RemovedRow(removed: removed, selected: removed.id == shown.selected?.id) {
                            model.selectedRemovedId = removed.id == shown.selected?.id ? nil : removed.id
                        }
                    }
                }
                HStack(alignment: .lastTextBaseline) {
                    heading("Learned from your agents")
                    Spacer(minLength: theme.spaceSm)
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
        Text(text).font(theme.bodyFont(.detail, weight: .semibold)).foregroundStyle(theme.textSecondary)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 14)
            .padding(.bottom, 6)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 10)
            .overlay(alignment: .top) { HairLine() }
    }
}

private struct RemovedRow: View {
    @Environment(\.uiTheme) private var base
    let removed: SleepPresentation.Removed
    let selected: Bool
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        let theme = base.over(selected ? .chosen : hovering ? .hover : nil)
        Button(action: open) {
            VStack(alignment: .leading, spacing: 3) {
                Text(removed.title).font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.textPrimary).lineLimit(1)
                Text(removed.reason).font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary).lineLimit(1)
            }
            .padding(.horizontal, theme.spaceMd)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .chosenRow(selected, hovering: hovering)
            .overlay(alignment: .top) { HairLine(betweenRows: true) }
            .contentShape(Rectangle())
        }
        .pressable(.row)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct LearnedRow: View {
    @Environment(\.uiTheme) private var theme
    let learned: SleepPresentation.Learned

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spaceSm) {
            VStack(alignment: .leading, spacing: 3) {
                Text(learned.text).font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.textPrimary)
                Text(learned.detail).font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary)
            }
            Spacer(minLength: theme.spaceSm)
            Text(learned.at.formatted(.relative(presentation: .named)))
                .font(theme.bodyFont(.caption, weight: .regular)).foregroundStyle(theme.textSecondary).fixedSize()
        }
        .padding(.vertical, 9)
        .overlay(alignment: .top) { HairLine(betweenRows: true) }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - The side panel

private struct RemovedDetail: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel
    let removed: SleepPresentation.Removed

    @State private var asksToDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(removed.atom.kind.displayName).font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary)
                    Text(removed.title).heading(.card).accessibilityAddTraits(.isHeader)
                    Text(removed.atom.body).font(theme.bodyFont(.lead, weight: .regular)).foregroundStyle(theme.textPrimary).lineSpacing(theme.lineSpacing(.lead))
                    Text(removed.reason).font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.warning)
                    ForEach(removed.atom.citedPaths, id: \.self) { path in
                        Text(removed.atom.freshness == .orphaned ? "\(path) is gone" : path).font(theme.monoFont(.path)).foregroundStyle(theme.textSecondary)
                    }
                    Text("Last used \(max(removed.atom.createdAt, removed.atom.lastRecalledAt).formatted(date: .long, time: .omitted))")
                        .font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: theme.spaceSm) {
                FerroSecondaryButton("Bring back", highlighted: true, height: 32) { model.bringBack(removed) }
                FerroSecondaryButton("Close", height: 32) { model.selectedRemovedId = nil }
                Spacer(minLength: 0)
                FerroSecondaryButton("Delete for good…", height: 32) { asksToDelete = true }
                    .confirmationDialog("Delete “\(removed.title)” for good?", isPresented: $asksToDelete) {
                        Button("Delete for good", role: .destructive) { model.pruneQuarantinedAtom(id: removed.id) }
                    } message: { Text("You can't bring it back after that.") }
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
                VStack(alignment: .leading, spacing: theme.spaceSm) {
                    title("When to sleep")
                    FerroDropdown(selection: mode, options: SleepScheduleMode.allCases, label: { $0.title }, height: 32, fullWidth: true)
                    note(mode.wrappedValue.note)
                }
                VStack(alignment: .leading, spacing: 14) {
                    title("What sleep may do")
                    setting("Set aside unused memories", "Only when the file is gone and nobody used them for \(MemoryAtom.daysUnused) days. They are set aside, not deleted. Pinned memories stay.", isOn: $model.autoPruneEnabled)
                    setting("Offer memories to your team", "They wait under Sharing. Nothing is sent until you approve it.", isOn: $model.stageAirlockEnabled)
                }
                VStack(alignment: .leading, spacing: 14) {
                    title("How search ranks")
                    setting("Adapt to how you work", "Memories that help you rank higher over time, in small steps.", isOn: adapts)
                    HStack(spacing: theme.spaceSm) {
                        FerroSecondaryButton("Adapt now") { model.runAdaptiveTuneNow() }.disabled(!adapts.wrappedValue)
                        FerroSecondaryButton("Undo last change") { model.rollbackPolicyRevision() }.disabled(model.policyHistory.count < 2)
                    }
                    if let why = model.lastTuningEvaluation?.rationale ?? model.activePolicyRevision?.rationale, !why.isEmpty { note(why) }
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

    private var adapts: Binding<Bool> {
        Binding(get: { !(model.activePolicyRevision?.frozen ?? false) }, set: { if $0 == (model.activePolicyRevision?.frozen ?? false) { model.togglePolicyFrozen() } })
    }

    private func title(_ text: String) -> some View {
        Text(text).heading(.section).accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
    }

    private func setting(_ name: String, _ explanation: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .top, spacing: theme.spaceLg) {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.textPrimary)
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

/// Tidying that a person starts. Everything but the last entry can be undone in the list below it.
private struct TidyMenu: View {
    let model: FerroMemoriesAppModel
    @State private var asksToEmpty = false

    var body: some View {
        let noise = model.hygieneReport.noiseCandidates.count
        let copies = model.hygieneReport.duplicateClusters.count
        Menu {
            Button(noise == 0 ? "No noise found" : "Set aside noise (\(noise))") { model.runHygieneQuarantineNoise() }.disabled(noise == 0)
            Button(copies == 0 ? "No near copies found" : "Merge near copies (\(copies))") { model.runHygieneMergeDuplicates() }.disabled(copies == 0)
            Button("Optimise the database") { model.runStorageMaintenanceNow() }
            Divider()
            Button("Delete all set aside…", role: .destructive) { asksToEmpty = true }.disabled(model.quarantinedAtoms.isEmpty)
        } label: {
            MenuLabel(title: "Tidy")
        }
        .menuStyle(.button)
        .pressable(.filled)
        .menuIndicator(.hidden)
        .fixedSize()
        .confirmationDialog(
            "Delete \(SleepPresentation.count(model.quarantinedAtoms.count, "memory", "memories")) for good?", isPresented: $asksToEmpty
        ) {
            Button("Delete for good", role: .destructive) { model.pruneAllQuarantined() }
        } message: { Text("You can't bring them back after that.") }
    }
}
