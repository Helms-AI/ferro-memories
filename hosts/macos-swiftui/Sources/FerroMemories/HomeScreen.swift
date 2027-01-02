import FerroMemoriesKit
import SwiftUI

// MARK: - Home: what the next agent will know, and the memories that need a look

struct HomeScreen: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        let home = HomePresentation(
            atoms: model.visibleOverviewAtoms, cue: model.primingCue, selectedID: model.selectedOverviewAtomId
        )
        VStack(spacing: 0) {
            if !model.atoms.isEmpty {
                FerroSubbar {
                    FerroSubbarTabs(selection: $model.overviewTab, options: OverviewTab.allCases, label: \.rawValue)
                } trailing: { EmptyView() }
            }
            if model.overviewTab == .assistant && !model.atoms.isEmpty {
                AssistantScreen(model: model)
            } else {
                memories(home)
            }
            HomeStatusLine(model: model)
        }
    }

    @ViewBuilder private func memories(_ home: HomePresentation) -> some View {
        if let form = model.homeForm {
            editor(form)
                .padding(20)
                .overlay(alignment: .bottom) { HairLine() }
        } else if !model.atoms.isEmpty {
            BriefingBand(model: model, home: home)
        }
        if model.atoms.isEmpty {
            EmptyHome(model: model)
        } else {
            HStack(spacing: 0) {
                MemoryList(model: model, home: home)
                if let selected = home.selected {
                    Rectangle().fill(theme.borderSubtle).frame(width: 1)
                    MemoryDetail(model: model, atom: selected).frame(width: 400)
                }
            }
        }
    }

    /// Only one form is open at a time. It takes the briefing's place, so the list stays visible.
    @ViewBuilder private func editor(_ form: FerroMemoriesAppModel.HomeForm) -> some View {
        switch form {
        case .remember: RememberAtomPanel(model: model)
        case let .edit(id): EditAtomPanel(model: model, atomId: id)
        case let .replace(id): SupersedeAtomPanel(model: model, oldAtomId: id)
        case let .forget(id): ForgetConfirmBanner(model: model, atomId: id)
        }
    }
}

/// What a menu button looks like, the same on every screen.
struct MenuLabel: View {
    @Environment(\.uiTheme) private var theme
    let title: String

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(theme.labelFont(.control, weight: .medium))
            Image(systemName: "chevron.down").font(theme.iconFont(.chevron)).accessibilityHidden(true)
        }
        .foregroundStyle(theme.textPrimary)
        .padding(.horizontal, 11)
        .frame(height: 28)
        .controlFill(.clear)
        .overlay(RoundedRectangle(cornerRadius: theme.buttonRadius).strokeBorder(theme.borderStrong, lineWidth: theme.borderWidth))
        .clipShape(RoundedRectangle(cornerRadius: theme.buttonRadius))
        .contentShape(Rectangle())
    }
}

struct HairLine: View {
    @Environment(\.uiTheme) private var theme
    var betweenRows = false
    var body: some View { Rectangle().fill(betweenRows ? theme.borderRow : theme.borderSubtle).frame(height: 1) }
}

// MARK: - The briefing

private struct BriefingBand: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel
    let home: HomePresentation

    var body: some View {
        HStack(spacing: theme.spaceXl) {
            CharacterPicture(pose: home.briefing.isEmpty ? .emptyDrawer : .handingOver)
                .frame(width: 280)
                .frame(minHeight: 168, maxHeight: .infinity)
                .clipped()
            VStack(alignment: .leading, spacing: 10) {
                Text(home.headline(project: model.repoDisplayName == "No repo open" ? nil : model.repoDisplayName))
                    .heading(.screen)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if home.briefing.isEmpty {
                    Text("None of your memories fits this project yet.")
                        .font(theme.bodyFont(.body, weight: .regular))
                        .foregroundStyle(theme.textSecondary)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 20), GridItem(.flexible())], alignment: .leading, spacing: theme.spaceXs) {
                        ForEach(Array(home.briefing.enumerated()), id: \.offset) { _, card in
                            BriefingCardRow(card: card) { model.selectedOverviewAtomId = $0 }
                        }
                    }
                }
            }
            .padding(.vertical, theme.spaceLg)
            .frame(maxWidth: .infinity, alignment: .leading)
            if !home.briefing.isEmpty {
                VStack(alignment: .trailing, spacing: 10) {
                    Text("\(model.primingCue.usedTokens) of 150 tokens used")
                        .font(theme.bodyFont(.caption, weight: .regular))
                        .foregroundStyle(theme.textSecondary)
                    FerroSecondaryButton("Copy briefing") { model.copyPrimingCueToClipboard() }
                }
                .fixedSize()
            }
        }
        .padding(.trailing, 20)
        .fixedSize(horizontal: false, vertical: true)
        .background(theme.surface)
        .overlay(alignment: .bottom) { HairLine() }
    }
}

private struct BriefingCardRow: View {
    @Environment(\.uiTheme) private var theme
    let card: HomePresentation.BriefingCard
    let open: (String) -> Void

    var body: some View {
        Button { card.atomID.map(open) } label: {
            HStack(spacing: 10) {
                Rectangle().fill(card.needsLook ? theme.warning : theme.info).frame(width: 2)
                Text(card.title)
                    .font(theme.bodyFont(.body, weight: .medium))
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
                if card.needsLook {
                    Image(systemName: "exclamationmark.triangle").font(theme.iconFont(.notice)).foregroundStyle(theme.warning)
                        .accessibilityLabel("Needs a look")
                }
                Spacer(minLength: 0)
            }
            .frame(height: 28)
            .contentShape(Rectangle())
        }
        .pressable()
        .disabled(card.atomID == nil)
        .help(card.title)
    }
}

/// The Ferro Memories character. The picture only decorates, so VoiceOver skips it.
struct CharacterPicture: View {
    enum Pose: String {
        case handingOver = "memories-briefing"
        case emptyDrawer = "memories-empty"
        case holdingTheDoor = "memories-door"
        case asleep = "memories-asleep"
    }

    @Environment(\.uiTheme) private var theme
    let pose: Pose

    var body: some View {
        if let url = Bundle.module.url(forResource: pose.rawValue, withExtension: "jpg"), let image = NSImage(contentsOf: url) {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill).accessibilityHidden(true)
        } else {
            theme.canvas
        }
    }
}

// MARK: - The list

private struct MemoryList: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel
    let home: HomePresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: theme.spaceSm) {
                Text("Memories").heading(.section).accessibilityAddTraits(.isHeader)
                Spacer(minLength: theme.spaceSm)
                FerroDropdown(
                    selection: $model.overviewKindFilter,
                    options: ["All", "Drifted"] + AtomKind.allCases.map(\.rawValue),
                    label: Self.filterName, prefix: "Show", minWidth: 120
                )
                FerroSecondaryButton("Check against Git") { model.checkGitFreshnessNow() }
                FerroPrimaryButton(title: "Add a memory", disabled: model.homeForm == .remember) { model.homeForm = .remember }
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 10)
            if home.groups.isEmpty {
                Text("Nothing matches this filter. Choose All to see every memory.")
                    .font(theme.bodyFont(.body, weight: .regular))
                    .foregroundStyle(theme.textSecondary)
                    .padding(20)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(home.entries) { entry in
                            switch entry {
                            case let .heading(title, count, needsLook):
                                HStack(spacing: 6) {
                                    Text(title).font(theme.bodyFont(.detail, weight: .semibold))
                                    Text("\(count)").font(theme.bodyFont(.detail, weight: .regular))
                                }
                                .foregroundStyle(needsLook ? theme.warning : theme.textSecondary)
                                .accessibilityElement(children: .combine)
                                .accessibilityAddTraits(.isHeader)
                                .padding(.top, 10)
                                .padding(.bottom, 6)
                            case let .memory(atom):
                                MemoryRow(atom: atom, selected: atom.id == home.selected?.id) { model.selectedOverviewAtomId = atom.id }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private static func filterName(_ raw: String) -> String {
        raw == "Drifted" ? "Needs a look" : AtomKind(rawValue: raw)?.displayName ?? raw
    }
}

private struct MemoryRow: View {
    @Environment(\.uiTheme) private var base
    let atom: MemoryAtom
    let selected: Bool
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        let theme = base.over(selected ? .chosen : hovering ? .hover : nil)
        Button(action: open) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: theme.spaceSm) {
                    Text(atom.title).font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.textPrimary).lineLimit(1)
                    if atom.pinned {
                        Image(systemName: "pin.fill").font(theme.iconFont(.pin)).foregroundStyle(theme.textSecondary).accessibilityLabel("Pinned")
                    }
                    Spacer(minLength: theme.spaceSm)
                    Text(atom.kind.displayName).font(theme.bodyFont(.caption, weight: .regular)).foregroundStyle(theme.textSecondary).fixedSize()
                }
                Text(atom.attentionReason ?? atom.summary)
                    .font(theme.bodyFont(.detail, weight: .regular))
                    .foregroundStyle(atom.attentionReason == nil ? theme.textSecondary : theme.warning)
                    .lineLimit(1)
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

// MARK: - The chosen memory

private struct MemoryDetail: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel
    let atom: MemoryAtom

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(atom.pinned ? "\(atom.kind.displayName), pinned" : atom.kind.displayName)
                        .font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary)
                    Text(atom.title)
                        .heading(.title)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, theme.spaceXs)
                    Text(atom.body.isEmpty ? atom.summary : atom.body)
                        .font(theme.bodyFont(.lead, weight: .regular)).foregroundStyle(theme.textPrimary).lineSpacing(theme.lineSpacing(.lead))
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .padding(.top, 10)
                    if let reason = atom.attentionReason { attention(reason) }
                    facts.padding(.top, 18)
                    if model.graduatePreviewAtomId == atom.id, !model.graduatedPreview.isEmpty { ruleDraft }
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            actions
        }
        .frame(maxHeight: .infinity)
        .background(theme.surface)
    }

    private func attention(_ reason: String) -> some View {
        VStack(alignment: .leading, spacing: theme.spaceXs) {
            Text(reason).font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.warning)
            Text("Agents can still find this memory, but it ranks lower.")
                .font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if atom.canConfirm {
                FerroSecondaryButton("Still correct") { model.confirmStillCorrect(atom) }
                    .padding(.top, 6)
            }
        }
        .padding(theme.spaceMd)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.warningSoft)
        .clipShape(RoundedRectangle(cornerRadius: theme.cardRadius))
        .padding(.top, theme.spaceLg)
    }

    private var facts: some View {
        VStack(spacing: 0) {
            ForEach(atom.citedPaths, id: \.self) { path in
                fact(path == atom.citedPaths.first ? "Cites" : "") {
                    Button { model.openCitedFile(path) } label: {
                        Text(path).font(theme.monoFont(.path)).foregroundStyle(theme.link).lineLimit(1).truncationMode(.middle)
                    }
                    .pressable()
                    .help("Open \(path)")
                }
            }
            fact("Used by agents") { Text(atom.useText) }
            fact("May be shared with") { Text(atom.ring.audience) }
            fact("Vault") { Text(atom.vaultId) }
        }
    }

    private func fact(_ name: String, @ViewBuilder value: () -> some View) -> some View {
        HStack(spacing: theme.spaceLg) {
            Text(name).foregroundStyle(theme.textSecondary).fixedSize()
            Spacer(minLength: theme.spaceSm)
            value().foregroundStyle(theme.textPrimary)
        }
        .font(theme.bodyFont(.body, weight: .regular))
        .frame(minHeight: 36)
        .overlay(alignment: .top) { HairLine(betweenRows: true) }
    }

    private var ruleDraft: some View {
        VStack(alignment: .leading, spacing: theme.spaceSm) {
            Text("Draft rule for this project").font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.textPrimary)
            Text(model.graduatedPreview)
                .textSelection(.enabled)
                .outputBlock()
            FerroSecondaryButton("Save to .rules") { model.writeGraduatedRuleToRepo(atomId: atom.id) }
            if !model.graduateResultSummary.isEmpty {
                Text(model.graduateResultSummary).font(theme.bodyFont(.caption, weight: .regular)).foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 18)
    }

    private var actions: some View {
        HStack(spacing: theme.spaceSm) {
            FerroSecondaryButton("Edit") { model.beginEditAtom(atom) }
            FerroSecondaryButton("Replace") { model.beginSupersedeAtom(atom) }
            FerroSecondaryButton(atom.pinned ? "Unpin" : "Pin") { model.togglePin(atom.id) }
            Spacer(minLength: 0)
            Menu {
                Button("This helped") { model.submitAtomFeedback(atomId: atom.id, rating: "helpful") }
                Button("This is noise, rank it lower") { model.submitAtomFeedback(atomId: atom.id, rating: "noise") }
                Button("This is noise, set it aside") { model.submitAtomFeedback(atomId: atom.id, rating: "noise", quarantine: true) }
                Divider()
                Button("Make it a project rule") { model.graduateAtom(atom.id) }
                Divider()
                Button("Forget this memory…", role: .destructive) { model.homeForm = .forget(atom.id) }
            } label: {
                MenuLabel(title: "More")
            }
            .menuStyle(.button)
            .pressable(.filled)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 22)
        .frame(height: 52)
        .overlay(alignment: .top) { HairLine() }
    }
}

// MARK: - Nothing stored yet, and the status line

private struct EmptyHome: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel

    var body: some View {
        HStack(spacing: 0) {
            CharacterPicture(pose: .emptyDrawer)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .clipped()
            VStack(alignment: .leading, spacing: theme.spaceLg) {
                Text("Your next agent starts without any memories")
                    .heading(.hero)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("FerroMemories reads the agent sessions on this Mac and keeps the decisions, fixes and traps it finds. You can also write one yourself.")
                    .font(theme.bodyFont(.lead, weight: .regular)).foregroundStyle(theme.textSecondary).lineSpacing(theme.lineSpacing(.lead))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: theme.spaceSm) {
                    FerroPrimaryButton(title: model.isSyncing ? "Syncing…" : "Sync sessions", height: 32, disabled: model.isSyncing) { model.syncHarnessesNow() }
                    FerroSecondaryButton("Add a memory", height: 32) { model.homeForm = .remember }
                }
            }
            .padding(40)
            .frame(width: 500, alignment: .leading)
            .frame(maxHeight: .infinity)
            .background(theme.surface)
        }
    }
}

private struct HomeStatusLine: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel

    var body: some View {
        HStack(spacing: theme.spaceLg) {
            Text(model.workingContext.branch.isEmpty ? model.repoDisplayName : "\(model.repoDisplayName), branch \(model.workingContext.branch)")
            Spacer(minLength: theme.spaceSm)
            Text(model.statusBanner)
        }
        .font(theme.bodyFont(.caption, weight: .regular))
        .foregroundStyle(theme.textSecondary)
        .lineLimit(1)
        .padding(.horizontal, 20)
        .frame(height: 28)
        .background(theme.surface)
        .overlay(alignment: .top) { HairLine() }
    }
}
