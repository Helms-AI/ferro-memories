import FerroMemoriesKit
import SwiftUI

// MARK: - 1. Brain Overview (Viewport-Locked Tabbed Workspace — Zero Outer Scroll)

struct BrainOverviewView: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        let st = model.status
        let cue = model.primingCue
        let visibleAtoms = model.visibleOverviewAtoms
        let selectedAtom = visibleAtoms.first(where: { $0.id == model.selectedOverviewAtomId }) ?? visibleAtoms.first
        let repoLabel = model.workingContext.branch.isEmpty
            ? model.repoDisplayName
            : "\(model.repoDisplayName) · \(model.workingContext.branch)"

        VStack(spacing: 0) {
            // Bar 2: Segmented Overview Tabs (Assistant default | Memories | Health & Priming) + Repo + Primary Actions
            FerroSubbar {
                HStack(spacing: 10) {
                    FerroSubbarTabs(selection: $model.overviewTab, options: OverviewTab.allCases, label: \.rawValue)

                    Text(repoLabel)
                        .font(theme.monoFont(11))
                        .foregroundStyle(theme.textMuted)
                        .lineLimit(1)

                    if !model.statusBanner.isEmpty {
                        Text(model.statusBanner)
                            .font(theme.monoFont(11))
                            .foregroundStyle(theme.success)
                            .lineLimit(1)
                    }
                }
            } trailing: {
                HStack(spacing: 8) {
                    FerroSecondaryButton("+ Remember Atom", height: 28) {
                        model.showRememberSheet = true
                    }
                    FerroPrimaryButton(title: "Run REM Sleep") {
                        model.triggerRemSleep()
                    }
                }
            }

            // Viewport-locked tab content — zero outer ScrollView
            Group {
                switch model.overviewTab {
                case .assistant:
                    HStack(alignment: .top, spacing: 14) {
                        IntelligenceConsoleCard(model: model, fillHeight: true)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        LiveHippocampusCard(model: model, maxHeight: .infinity, fillHeight: true)
                            .frame(width: 430)
                            .frame(maxHeight: .infinity)
                    }

                case .memories:
                    OverviewMemoriesTabView(model: model, visibleAtoms: visibleAtoms, selectedAtom: selectedAtom)

                case .health:
                    OverviewHealthPrimingTabView(model: model, status: st, cue: cue)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $model.showRememberSheet) {
            RememberAtomPanel(model: model)
                .padding(16)
                .frame(minWidth: 740)
                .background(theme.canvas)
                .environment(\.uiTheme, theme)
                .preferredColorScheme(theme.isDark ? .dark : .light)
        }
        .sheet(isPresented: Binding(
            get: { model.editingAtomId != nil },
            set: { if !$0 { model.editingAtomId = nil } }
        )) {
            if let editId = model.editingAtomId {
                EditAtomPanel(model: model, atomId: editId)
                    .padding(16)
                    .frame(minWidth: 700)
                    .background(theme.canvas)
                    .environment(\.uiTheme, theme)
                    .preferredColorScheme(theme.isDark ? .dark : .light)
            }
        }
        .sheet(isPresented: Binding(
            get: { model.supersedingAtomId != nil },
            set: { if !$0 { model.supersedingAtomId = nil } }
        )) {
            if let supId = model.supersedingAtomId {
                SupersedeAtomPanel(model: model, oldAtomId: supId)
                    .padding(16)
                    .frame(minWidth: 720)
                    .background(theme.canvas)
                    .environment(\.uiTheme, theme)
                    .preferredColorScheme(theme.isDark ? .dark : .light)
            }
        }
        .sheet(isPresented: Binding(
            get: { model.pendingForgetAtomId != nil },
            set: { if !$0 { model.pendingForgetAtomId = nil } }
        )) {
            if let forgetId = model.pendingForgetAtomId {
                ForgetConfirmBanner(model: model, atomId: forgetId)
                    .padding(16)
                    .frame(minWidth: 520)
                    .background(theme.canvas)
                    .environment(\.uiTheme, theme)
                    .preferredColorScheme(theme.isDark ? .dark : .light)
            }
        }
    }
}

// MARK: - Overview Tab 2: Memories (Viewport-Fit Paginated List + Full Detail Inspector)

private struct OverviewMemoriesTabView: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel
    let visibleAtoms: [MemoryAtom]
    let selectedAtom: MemoryAtom?

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            // Left: Viewport-fit paginated atom list (zero mid-card slicing)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Neocortex High-Signal Atoms")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(theme.textPrimary)
                        Text("Click any atom to inspect, rate, edit, supersede, or graduate to Rulebook")
                            .font(.system(size: 11.5))
                            .foregroundStyle(theme.textMuted)
                    }
                    Spacer()
                    FerroDropdown(
                        selection: $model.overviewKindFilter,
                        options: ["All", "FixPlaybook", "Decision", "Gotcha", "Architecture", "Preference", "OpenThread", "Drifted"],
                        label: { $0 },
                        prefix: "Filter",
                        minWidth: 126,
                        height: 26
                    )
                    Text("\(visibleAtoms.count) shown")
                        .font(theme.monoFont(11))
                        .foregroundStyle(theme.textMuted)
                }

                if visibleAtoms.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            Image(systemName: "tray")
                                .font(.system(size: 20, weight: .light))
                                .foregroundStyle(theme.textMuted)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.atoms.isEmpty ? "No memories stored yet" : "No atoms match this filter")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(theme.textPrimary)
                                Text(model.atoms.isEmpty
                                     ? "Sync your local AI harness sessions or record a verified fix, decision, or gotcha."
                                     : "Try switching the filter to All or changing the Context Lens.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(theme.textSecondary)
                            }
                        }
                        if model.atoms.isEmpty {
                            HStack(spacing: 8) {
                                FerroSecondaryButton(model.isSyncing ? "Syncing…" : "Sync Harness Sessions", highlighted: true, height: 28) {
                                    model.syncHarnessesNow()
                                }
                                FerroQuietButton(title: "+ Remember Atom") {
                                    model.showRememberSheet = true
                                }
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(theme.elevated)
                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                } else {
                    GeometryReader { geo in
                        let rowStride: CGFloat = 104
                        let pageSize = max(3, Int((geo.size.height - 34) / rowStride))
                        let totalPages = max(1, (visibleAtoms.count + pageSize - 1) / pageSize)
                        let clampedPage = min(max(0, model.memoriesPage), totalPages - 1)
                        let start = clampedPage * pageSize
                        let end = min(visibleAtoms.count, start + pageSize)
                        let pageItems = Array(visibleAtoms[start..<end])

                        VStack(spacing: 8) {
                            ForEach(pageItems) { atom in
                                let isSelected = atom.id == selectedAtom?.id
                                Button {
                                    model.selectedOverviewAtomId = atom.id
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack(spacing: 8) {
                                            Text(atom.title)
                                                .font(.system(size: 12.5, weight: .semibold))
                                                .foregroundStyle(theme.textPrimary)
                                                .lineLimit(1)
                                            Spacer()
                                            FerroCategoryTag(atom.kind.rawValue)
                                            FerroStatusDot(
                                                label: atom.freshnessText,
                                                color: atom.freshness == .fresh ? theme.success : (atom.freshness == .drifted ? theme.warning : (atom.freshness == .aged ? theme.info : theme.danger))
                                            )
                                        }
                                        Text(atom.summary)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(theme.textSecondary)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        HStack {
                                            let sha = atom.validAsOfCommit.isEmpty ? "unanchored" : String(atom.validAsOfCommit.prefix(7))
                                            Text("vault:\(atom.vaultId) · \(sha) · recalls \(atom.recallCount) · w=\(String(format: "%.2f", atom.synapticWeight))")
                                                .font(theme.monoFont(10.5))
                                                .foregroundStyle(theme.textMuted)
                                                .lineLimit(1)
                                            Spacer()
                                            FerroQuietButton(title: atom.pinned ? "Pinned" : "Pin", highlighted: atom.pinned) {
                                                model.togglePin(atom.id)
                                            }
                                            FerroQuietButton(title: "Edit") {
                                                model.beginEditAtom(atom)
                                            }
                                            FerroQuietButton(title: "Graduate") {
                                                model.graduateAtom(atom.id)
                                            }
                                        }
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(theme.elevated)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: theme.radiusSm)
                                            .strokeBorder(isSelected ? theme.accent : theme.borderSubtle, lineWidth: 1)
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }

                            Spacer(minLength: 0)

                            if totalPages > 1 {
                                HStack(spacing: 8) {
                                    Text("Showing \(start + 1)–\(end) of \(visibleAtoms.count)")
                                        .font(theme.monoFont(10.5))
                                        .foregroundStyle(theme.textMuted)
                                    Spacer()
                                    if totalPages > 2 {
                                        FerroQuietButton(title: "<<") { model.memoriesPage = 0 }
                                            .disabled(clampedPage == 0)
                                    }
                                    FerroQuietButton(title: "<") { model.memoriesPage = max(0, clampedPage - 1) }
                                        .disabled(clampedPage == 0)
                                    Text("\(clampedPage + 1) / \(totalPages)")
                                        .font(theme.monoFont(11))
                                        .foregroundStyle(theme.textSecondary)
                                    FerroQuietButton(title: ">") { model.memoriesPage = min(totalPages - 1, clampedPage + 1) }
                                        .disabled(clampedPage >= totalPages - 1)
                                    if totalPages > 2 {
                                        FerroQuietButton(title: ">>") { model.memoriesPage = totalPages - 1 }
                                            .disabled(clampedPage >= totalPages - 1)
                                    }
                                }
                                .frame(height: 26)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(theme.surface)
            .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))

            // Right: Full Selected Atom Detail Inspector (internal ScrollView only for long bodies)
            VStack(alignment: .leading, spacing: 10) {
                if let detail = selectedAtom {
                    HStack {
                        Text("Selected Atom Detail")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(theme.textPrimary)
                        Spacer()
                        Text(detail.contentHash)
                            .font(theme.monoFont(10.5))
                            .foregroundStyle(theme.textMuted)
                    }
                    HStack(spacing: 6) {
                        FerroCategoryTag(detail.kind.rawValue)
                        FerroStatusDot(
                            label: detail.freshnessText,
                            color: detail.freshness == .fresh ? theme.success : (detail.freshness == .drifted ? theme.warning : (detail.freshness == .aged ? theme.info : theme.danger))
                        )
                        Spacer()
                        let salPct = Int(((model.store.salience(for: detail.id)?.salience ?? detail.synapticWeight) * 100.0).rounded())
                        Text("Ring \(detail.ring.rawValue) · Salience \(salPct)%")
                            .font(theme.monoFont(10.5))
                            .foregroundStyle(theme.textSecondary)
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(detail.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(theme.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(detail.body)
                                .font(.system(size: 12))
                                .foregroundStyle(theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if !detail.citedPaths.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("CITED FILES").font(theme.monoFont(10)).foregroundStyle(theme.textMuted)
                                    ForEach(detail.citedPaths, id: \.self) { path in
                                        HStack {
                                            Text(path).font(theme.monoFont(10.5)).foregroundStyle(theme.info).lineLimit(1).truncationMode(.middle)
                                            Spacer()
                                            FerroQuietButton(title: "Open File") {
                                                model.openCitedFile(path)
                                            }
                                        }
                                    }
                                }
                            }
                            if !model.graduatedPreview.isEmpty, let gid = model.graduatePreviewAtomId, gid == detail.id {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text("Canonical .rules/ Draft:").font(theme.monoFont(10.5)).foregroundStyle(theme.success)
                                        Spacer()
                                        FerroQuietButton(title: "Write to .rules/") {
                                            model.writeGraduatedRuleToRepo(atomId: gid)
                                        }
                                    }
                                    Text(model.graduatedPreview)
                                        .font(theme.monoFont(10))
                                        .foregroundStyle(theme.textSecondary)
                                        .padding(8)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(theme.canvas)
                                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                    if !model.graduateResultSummary.isEmpty {
                                        Text(model.graduateResultSummary)
                                            .font(theme.monoFont(10.5))
                                            .foregroundStyle(theme.info)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Divider().overlay(theme.borderSubtle)
                    HStack(spacing: 6) {
                        FerroQuietButton(title: "Helpful") {
                            model.submitAtomFeedback(atomId: detail.id, rating: "helpful")
                        }
                        FerroQuietButton(title: "Noise") {
                            model.submitAtomFeedback(atomId: detail.id, rating: "noise", quarantine: true)
                        }
                        Spacer()
                        FerroQuietButton(title: "Edit") { model.beginEditAtom(detail) }
                        FerroQuietButton(title: "Supersede") { model.beginSupersedeAtom(detail) }
                        FerroQuietButton(title: "Forget") { model.pendingForgetAtomId = detail.id }
                    }
                } else {
                    Text("Select a memory atom to inspect details, cited files, freshness, and curation controls.")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textMuted)
                    Spacer()
                }
            }
            .padding(14)
            .frame(width: 450)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .background(theme.surface)
            .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Overview Tab 3: Health & Priming (4 Cognitive Strata + Git Freshness + Priming Cue)

private struct OverviewHealthPrimingTabView: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel
    let status: BrainStatusSnapshot
    let cue: PrimingCue

    var body: some View {
        VStack(spacing: 14) {
            // 4 Cognitive Strata Health Deck (100% live counts, zero fake floors)
            HStack(spacing: 12) {
                FerroCard {
                    HStack {
                        Text("1 · WORKING MEMORY").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                        Spacer()
                        FerroStatusDot(label: cue.cards.isEmpty ? "Idle" : "Live", color: cue.cards.isEmpty ? theme.textMuted : theme.success)
                    }
                    Text("\(cue.usedTokens) / 150 tok").font(theme.metricFont(20)).foregroundStyle(theme.textPrimary)
                    let ctxLine = model.workingContext.activeFile.isEmpty
                        ? model.repoDisplayName
                        : "active: \(model.workingContext.activeFile)"
                    Text(ctxLine)
                        .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary).lineLimit(1)
                }
                FerroCard {
                    HStack {
                        Text("2 · HIPPOCAMPUS").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                        Spacer()
                        FerroCategoryTag("Ring 0")
                    }
                    Text("\(status.episodesCount) turns").font(theme.metricFont(20)).foregroundStyle(theme.textPrimary)
                    let latText = model.averageIngestLatencyMs.map { "\(Int($0.rounded())) ms avg" } ?? "no sync yet"
                    Text("\(latText) · \(model.noiseStrippedTotal) noise lines folded")
                        .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary).lineLimit(1)
                }
                FerroCard {
                    HStack {
                        Text("3 · NEOCORTEX GRAPH").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                        Spacer()
                        FerroCategoryTag("\(status.freshCount) fresh", tint: status.freshCount > 0 ? theme.success : nil)
                    }
                    Text("\(status.atomsCount) atoms").font(theme.metricFont(20)).foregroundStyle(theme.textPrimary)
                    Text("git-anchored · \(model.atoms.filter(\.pinned).count) pinned · decay-protected")
                        .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary).lineLimit(1)
                }
                FerroCard {
                    HStack {
                        Text("4 · INTELLIGENCE & HYGIENE").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                        Spacer()
                        let frozen = model.activePolicyRevision?.frozen ?? model.store.activeTuningPolicy().frozen
                        FerroStatusDot(
                            label: frozen ? "Frozen" : "Auto-Tune",
                            color: frozen ? theme.warning : theme.success
                        )
                    }
                    let revNum = model.activePolicyRevision?.revision ?? 0
                    Text("Rev #\(revNum) · \(model.quarantinedAtoms.count) quarantined").font(theme.metricFont(20)).foregroundStyle(theme.textPrimary)
                    Text("\(status.redactionsApplied) secrets redacted · 0 leaked")
                        .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary).lineLimit(1)
                }
            }

            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Git Freshness & Drift Monitor").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                        Spacer()
                        FerroQuietButton(title: "Check Git Freshness") { model.checkGitFreshnessNow() }
                    }
                    let denom = Double(max(1, status.atomsCount))
                    FerroScoreBar(label: "fresh", value: Double(status.freshCount) / denom, valueText: "\(status.freshCount)", color: theme.success)
                    FerroScoreBar(label: "aged (>30d)", value: Double(status.agedCount) / denom, valueText: "\(status.agedCount)", color: theme.info)
                    FerroScoreBar(label: "drifted", value: Double(status.driftedCount) / denom, valueText: "\(status.driftedCount)", color: theme.warning)
                    FerroScoreBar(label: "orphaned", value: Double(status.orphanedCount) / denom, valueText: "\(status.orphanedCount)", color: theme.danger)

                    Divider().overlay(theme.borderSubtle)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("ACTIVE REPOSITORY CONTEXT").font(theme.monoFont(10)).foregroundStyle(theme.textMuted)
                        Text("repo: \(model.repoDisplayName)").font(theme.monoFont(11)).foregroundStyle(theme.textSecondary)
                        Text("branch: \(model.workingContext.branch.isEmpty ? "detached" : model.workingContext.branch)").font(theme.monoFont(11)).foregroundStyle(theme.textSecondary)
                        Text("policy: Rev #\(model.activePolicyRevision?.revision ?? 0) · \(model.hygieneReport.healthyCount) healthy · \(model.quarantinedAtoms.count) quarantined").font(theme.monoFont(11)).foregroundStyle(theme.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(theme.surface)
                .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("1-Hop Priming Cue (SessionStart)").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                        Spacer()
                        FerroQuietButton(title: "Copy") { model.copyPrimingCueToClipboard() }
                    }
                    FerroScoreBar(label: "Token Cap", value: Double(cue.usedTokens) / 150.0, valueText: "\(cue.usedTokens)/150", color: cue.usedTokens <= 150 ? theme.success : theme.danger)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("[ferro-memories priming · repo=\(cue.repoSlug)]")
                                .font(theme.monoFont(10.5)).foregroundStyle(theme.info)
                            if cue.cards.isEmpty {
                                Text("No high-signal atoms matched current context yet.")
                                    .font(theme.monoFont(10.5))
                                    .foregroundStyle(theme.textMuted)
                            } else {
                                ForEach(Array(cue.cards.enumerated()), id: \.offset) { idx, card in
                                    Text("\(idx + 1). \(card)")
                                        .font(theme.monoFont(10.5))
                                        .foregroundStyle(theme.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.canvas)
                    .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(theme.surface)
                .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - Streaming Assistant Learning & Chat Console

private struct IntelligenceConsoleCard: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel
    var fillHeight: Bool = false

    private static let clockFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private static let quickPrompts = [
        "What did you learn?",
        "Any noise to clean?",
        "How are you tuning?",
    ]

    var body: some View {
        let isFrozen = model.activePolicyRevision?.frozen ?? model.store.activeTuningPolicy().frozen
        let revNum = model.activePolicyRevision?.revision ?? 0

        let content = VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Assistant")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.textPrimary)
                    Text("Thoughts, actions & interactive memory dialogue")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.textMuted)
                }
                Spacer()
                FerroStatusDot(
                    label: isFrozen ? "Frozen" : "Rev #\(revNum)",
                    color: isFrozen ? theme.warning : theme.success
                )
                FerroQuietButton(title: "Tune") { model.runAdaptiveTuneNow() }
                FerroQuietButton(title: "Reset") { model.clearConsoleMessages() }
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(model.consoleMessages) { msg in
                            ConsoleMessageBubble(msg: msg, model: model, clockFmt: Self.clockFmt)
                                .id(msg.id)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, minHeight: fillHeight ? 0 : 410, maxHeight: fillHeight ? .infinity : 410)
                .background(theme.canvas)
                .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                .onChange(of: model.consoleAutoScrollTick) { _, _ in
                    if let lastId = model.consoleMessages.last?.id {
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo(lastId, anchor: .bottom)
                        }
                    }
                }
            }

            if model.consoleInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                HStack(spacing: 6) {
                    ForEach(Self.quickPrompts, id: \.self) { prompt in
                        FerroQuietButton(title: prompt) {
                            model.sendConsoleMessage(prompt)
                        }
                    }
                    Spacer()
                }
            }

            // Docked non-occluding chat composer
            HStack(spacing: 8) {
                TextField("Ask the Assistant about memories…", text: $model.consoleInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(theme.canvas)
                    .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                    .onSubmit {
                        model.sendConsoleMessage()
                    }
                FerroSecondaryButton(model.isConsoleStreaming ? "Thinking…" : "Ask", highlighted: true, height: 32) {
                    model.sendConsoleMessage()
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .topLeading)
        .background(theme.surface)
        .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))

        content
    }
}

private struct ConsoleMessageBubble: View {
    @Environment(\.uiTheme) private var theme
    let msg: IntelligenceConsoleMessage
    @Bindable var model: FerroMemoriesAppModel
    let clockFmt: DateFormatter

    var body: some View {
        switch msg.role {
        case .user:
            HStack {
                Spacer(minLength: 48)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(msg.body)
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.textPrimary)
                    Text("You · \(clockFmt.string(from: msg.timestamp))")
                        .font(theme.monoFont(9.5))
                        .foregroundStyle(theme.textMuted)
                }
                .padding(10)
                .background(theme.accent.opacity(0.16))
                .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.accent.opacity(0.35), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
            }

        case .learning, .engine:
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(msg.headline.isEmpty ? "Assistant" : msg.headline)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.textPrimary)
                    Spacer()
                    if !msg.intentTag.isEmpty {
                        FerroCategoryTag(msg.intentTag, tint: msg.role == .learning ? theme.success : theme.info)
                    }
                    Text(clockFmt.string(from: msg.timestamp))
                        .font(theme.monoFont(9.5))
                        .foregroundStyle(theme.textMuted)
                }
                if msg.body.isEmpty && msg.isStreaming {
                    Text("Searching memories…")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textMuted)
                } else {
                    Text(msg.body)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !msg.citations.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(msg.citations) { cite in
                            Button {
                                model.selectCitedMemory(cite.atomId)
                            } label: {
                                HStack(spacing: 6) {
                                    Text(cite.title)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(theme.info)
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(cite.kind.rawValue) · \(cite.saliencePct)%")
                                        .font(theme.monoFont(10))
                                        .foregroundStyle(theme.textMuted)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(theme.canvas)
                                .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if let action = msg.suggestedAction {
                    let label = action == "quarantine_noise" ? "Quarantine Noise Now"
                        : (action == "run_tune" ? "Run Self-Tune" : "Optimize DB")
                    HStack {
                        FerroQuietButton(title: label) {
                            model.executeConsoleSuggestedAction(action)
                        }
                        Spacer()
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.elevated)
            .overlay(
                HStack(spacing: 0) {
                    if msg.role == .learning {
                        Rectangle().fill(theme.success).frame(width: 2.5)
                    }
                    Spacer()
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
        }
    }
}

// MARK: - Reusable Filtered Live Hippocampus Card (Default: Important Only)

private struct LiveHippocampusCard: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel
    let maxHeight: CGFloat
    var fillHeight: Bool = false

    private static let clockFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var body: some View {
        let filtered = model.filteredHippocampusResult
        let filterBinding = Binding<String>(
            get: { model.hippocampusFilter.rawValue },
            set: { raw in
                if let mode = HippocampusFilterMode(rawValue: raw) {
                    model.hippocampusFilter = mode
                }
            }
        )

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Live Hippocampus")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(theme.textPrimary)
                    let subtitle = filtered.hiddenNoiseCount > 0
                        ? "\(filtered.items.count) shown · \(filtered.hiddenNoiseCount) noise hidden"
                        : "\(filtered.items.count) item\(filtered.items.count == 1 ? "" : "s") · Ring 0 local"
                    Text(subtitle)
                        .font(theme.monoFont(10.5))
                        .foregroundStyle(theme.textMuted)
                        .lineLimit(1)
                }
                Spacer()
                FerroDropdown(
                    selection: filterBinding,
                    options: HippocampusFilterMode.allCases.map(\.rawValue),
                    label: { $0 },
                    minWidth: 132,
                    height: 25
                )
            }

            if filtered.items.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.hippocampusFilter == .importantOnly
                         ? "No important non-noise memories yet"
                         : "No items match this filter")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.textPrimary)
                    Text(model.hippocampusFilter == .importantOnly
                         ? "Raw logs and noisy tool wrappers are hidden by default. Switch filter to Noise Folded or All Events to inspect them."
                         : "Leave FerroMemories watching while coding across your harnesses.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.textSecondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .topLeading)
                .background(theme.elevated)
                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
            } else {
                ScrollView {
                    LazyVStack(spacing: 7) {
                        ForEach(filtered.items) { item in
                            Button {
                                if let aid = item.atomId {
                                    model.selectCitedMemory(aid)
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(item.headline)
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(theme.textPrimary)
                                            .lineLimit(1)
                                        Spacer()
                                        FerroCategoryTag(item.tag, tint: item.isNoise ? theme.warning : theme.success)
                                    }
                                    Text(item.detail)
                                        .font(.system(size: 11))
                                        .foregroundStyle(theme.textSecondary)
                                        .lineLimit(2)
                                        .truncationMode(.middle)
                                        .multilineTextAlignment(.leading)
                                    HStack {
                                        Text("\(Self.clockFmt.string(from: item.timestamp)) · \(item.harnessId)")
                                            .font(theme.monoFont(10))
                                            .foregroundStyle(theme.textMuted)
                                        Spacer()
                                        Text(item.statusLabel)
                                            .font(theme.monoFont(10))
                                            .foregroundStyle(item.isNoise ? theme.warning : theme.textMuted)
                                    }
                                }
                                .padding(9)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(theme.elevated)
                                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: fillHeight ? .infinity : maxHeight)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .topLeading)
        .background(theme.surface)
        .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))
    }
}

private struct RememberAtomPanel: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        FerroCard(highlighted: true) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Remember Typed Atom (GuardedPipeline Active)").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                    Text("Secrets are redacted fail-closed before storage; .env* paths are rejected at Layer 1.").font(.system(size: 11.5)).foregroundStyle(theme.textMuted)
                }
                Spacer()
                FerroQuietButton(title: "Cancel") { model.showRememberSheet = false }
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Title").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Concise memory title…", text: $model.rememberTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textPrimary)
                        .padding(7)
                        .background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Kind").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    FerroDropdown(selection: $model.rememberKind, options: AtomKind.allCases, label: { $0.rawValue }, minWidth: 130, height: 30)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Trust Ring").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    FerroDropdown(selection: $model.rememberRing, options: TrustRing.allCases, label: { "Ring \($0.rawValue)" }, minWidth: 100, height: 30)
                }
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Distilled Takeaway").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Actionable fix or decision…", text: $model.rememberSummary)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textPrimary)
                        .padding(7)
                        .background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Cited Path").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Relative path…", text: $model.rememberPath)
                        .textFieldStyle(.plain)
                        .font(theme.monoFont(11.5))
                        .foregroundStyle(theme.textPrimary)
                        .padding(7)
                        .frame(width: 200)
                        .background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Error Sig").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Optional code…", text: $model.rememberErrorSig)
                        .textFieldStyle(.plain)
                        .font(theme.monoFont(11.5))
                        .foregroundStyle(theme.textPrimary)
                        .padding(7)
                        .frame(width: 120)
                        .background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(" ").font(.system(size: 11))
                    FerroSecondaryButton("Save Atom", highlighted: true, height: 30) { model.submitRememberAtom() }
                }
            }
        }
    }
}

private struct EditAtomPanel: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel
    let atomId: String

    var body: some View {
        FerroCard(highlighted: true) {
            HStack {
                Text("Edit Atom (\(atomId))").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                Spacer()
                FerroQuietButton(title: "Cancel") { model.editingAtomId = nil }
            }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Title").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Atom title…", text: $model.editTitle)
                        .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(theme.textPrimary)
                        .padding(7).background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Kind").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    FerroDropdown(selection: $model.editKind, options: AtomKind.allCases, label: { $0.rawValue }, minWidth: 130, height: 30)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ring").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    FerroDropdown(selection: $model.editRing, options: TrustRing.allCases, label: { "Ring \($0.rawValue)" }, minWidth: 100, height: 30)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Summary").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                TextField("Distilled summary…", text: $model.editSummary)
                    .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(theme.textPrimary)
                    .padding(7).background(theme.canvas)
                    .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
            }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Cited Paths").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Comma-separated relative paths…", text: $model.editCitedPathsText)
                        .textFieldStyle(.plain).font(theme.monoFont(11.5)).foregroundStyle(theme.textPrimary)
                        .padding(7).background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Vault").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Vault ID…", text: $model.editVault)
                        .textFieldStyle(.plain).font(theme.monoFont(11.5)).foregroundStyle(theme.textPrimary)
                        .padding(7).frame(width: 160).background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(" ").font(.system(size: 11))
                    FerroSecondaryButton("Save Changes", highlighted: true, height: 30) { model.submitEditAtom() }
                }
            }
        }
    }
}

private struct SupersedeAtomPanel: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel
    let oldAtomId: String

    var body: some View {
        FerroCard(highlighted: true) {
            HStack {
                Text("Supersede Atom (\(oldAtomId))").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                Spacer()
                FerroQuietButton(title: "Cancel") { model.supersedingAtomId = nil }
            }
            Text("Creates a replacement atom with a causal `supersedes` edge and marks the older atom orphaned.")
                .font(.system(size: 11.5)).foregroundStyle(theme.textMuted)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Replacement Title").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Updated takeaway title…", text: $model.supersedeTitle)
                        .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(theme.textPrimary)
                        .padding(7).background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Summary").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Why this replaces older fact…", text: $model.supersedeSummary)
                        .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(theme.textPrimary)
                        .padding(7).background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Kind").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    FerroDropdown(selection: $model.supersedeKind, options: AtomKind.allCases, label: { $0.rawValue }, minWidth: 125, height: 30)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(" ").font(.system(size: 11))
                    FerroSecondaryButton("Supersede", highlighted: true, height: 30) { model.submitSupersedeAtom() }
                }
            }
        }
    }
}

private struct ForgetConfirmBanner: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel
    let atomId: String

    var body: some View {
        HStack {
            FerroStatusDot(label: "Permanently delete atom \(atomId) from local SQLite store?", color: theme.danger)
            Spacer()
            FerroQuietButton(title: "Cancel") { model.pendingForgetAtomId = nil }
            FerroSecondaryButton("Confirm Delete", highlighted: true, height: 26) { model.confirmForgetAtom() }
        }
        .padding(10)
        .background(theme.danger.opacity(0.12))
        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.danger, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
    }
}

// MARK: - 2. Interactive 3D Knowledge Graph Explorer

struct KnowledgeGraphView: View {
    let model: FerroMemoriesAppModel

    var body: some View {
        KnowledgeGraph3DView(model: model)
    }
}

// MARK: - 3. Hybrid Search & Retrieval Debugger

struct SearchDebuggerView: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        let res = model.searchResponse
        let selectedHit = res.hits.first(where: { $0.id == model.selectedHitId }) ?? res.hits.first
        let qTokens = CodeTokenizer.tokenize(model.searchQuery)
        let qAliases = qTokens.compactMap { CodeTokenizer.expandAlias($0) }

        VStack(spacing: 0) {
            FerroSubbar {
                HStack(spacing: 8) {
                    TextField("Search code, errors, or concepts…", text: $model.searchQuery)
                        .textFieldStyle(.plain)
                        .font(theme.monoFont(12))
                        .foregroundStyle(theme.textPrimary)
                        .padding(.horizontal, 10)
                        .frame(minWidth: 280, maxWidth: 380, minHeight: 28, maxHeight: 28)
                        .background(theme.surface)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                        .onSubmit { model.runSearch() }

                    // Dynamic presets derived from real stored atoms (no fake hardcoded queries)
                    ForEach(model.atoms.prefix(2)) { atom in
                        let chip = atom.errorSig.isEmpty ? String(atom.title.prefix(16)) : atom.errorSig
                        FerroQuietButton(title: chip) { model.applySearchPreset(query: chip) }
                    }
                    if !model.searchQuery.isEmpty {
                        FerroQuietButton(title: "Clear") { model.applySearchPreset(query: "") }
                    }
                }
            } trailing: {
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Text("--budget-tokens \(Int(model.budgetTokensDouble))")
                            .font(theme.monoFont(11))
                            .foregroundStyle(theme.textSecondary)
                        FerroSlider(value: $model.budgetTokensDouble, range: 150...1200) {
                            model.runSearch()
                        }
                        .frame(width: 110)
                    }
                    FerroPrimaryButton(title: "Run Hybrid Query") { model.runSearch() }
                }
            }

            HStack(alignment: .top, spacing: 14) {
                FerroCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Step 1 · Ranked Compact Cards (Whole-Card Budget)").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                            Text("\(res.usedTokens) / \(res.budgetTokens) tokens used · \(res.truncatedCards) truncated · \(res.omittedCount) omitted cleanly")
                                .font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                            Text("Intent: \(QueryIntentClassifier.classify(model.searchQuery).rawValue) · Policy Rev #\(model.activePolicyRevision?.revision ?? 0)")
                                .font(theme.monoFont(10.5)).foregroundStyle(theme.textSecondary)
                        }
                        Spacer()
                        FerroStatusDot(label: "\(String(format: "%.2f", res.latencyMs)) ms", color: res.latencyMs < 10 ? theme.success : theme.warning)
                    }

                    if res.hits.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(model.atoms.isEmpty
                                 ? "Brain Store is Empty"
                                 : "0 Matching Atoms in Lens `\(model.activeLens.displayName)`")
                                .font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                            Text(model.atoms.isEmpty
                                 ? "Sync harness sessions or store a memory atom to benchmark hybrid BM25F + dense + 1-hop graph retrieval."
                                 : "Try broadening your query or switching the Context Lens in the top bar (isolated vaults never leak into Auto or Personal).")
                                .font(.system(size: 12)).foregroundStyle(theme.textSecondary)
                            if model.atoms.isEmpty {
                                FerroSecondaryButton("Sync Harness Sessions") { model.syncHarnessesNow() }
                            } else if model.activeLens != .allWork {
                                FerroSecondaryButton("Switch Lens to All Work") { model.selectLens(.allWork) }
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.elevated)
                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                        Spacer(minLength: 0)
                    } else {
                        ScrollView {
                            VStack(spacing: 8) {
                                ForEach(Array(res.hits.enumerated()), id: \.element.id) { idx, hit in
                                    Button {
                                        model.selectedHitId = hit.id
                                    } label: {
                                        VStack(alignment: .leading, spacing: 5) {
                                            HStack {
                                                Text("#\(idx + 1) · \(hit.atom.kind.rawValue) · \(hit.atom.title)")
                                                    .font(.system(size: 12.5, weight: .semibold))
                                                    .foregroundStyle(theme.textPrimary)
                                                    .lineLimit(1)
                                                Spacer()
                                                FerroCategoryTag(hit.sourceAttribution, tint: hit.sourceAttribution == "self" ? theme.success : nil)
                                                FerroStatusDot(label: hit.freshnessText, color: hit.atom.freshness == .fresh ? theme.success : theme.warning)
                                            }
                                            Text(hit.atom.summary)
                                                .font(.system(size: 11.5))
                                                .foregroundStyle(theme.textSecondary)
                                                .multilineTextAlignment(.leading)
                                                .lineLimit(2)
                                            HStack {
                                                let sha = hit.atom.validAsOfCommit.isEmpty ? "unanchored" : String(hit.atom.validAsOfCommit.prefix(7))
                                                Text("rrf: \(String(format: "%.3f", hit.scores.rrfScore)) · \(hit.cardTokens) tokens · \(sha)")
                                                    .font(theme.monoFont(10.5))
                                                    .foregroundStyle(theme.textMuted)
                                                Spacer()
                                                Text("Expand ->").font(theme.monoFont(10.5)).foregroundStyle(theme.info)
                                            }
                                        }
                                        .padding(10)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(theme.elevated)
                                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(hit.id == selectedHit?.id ? theme.accent : theme.borderSubtle, lineWidth: 1))
                                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                ScrollView {
                    VStack(spacing: 14) {
                        FerroCard {
                            HStack {
                                Text("Retrieval Inspector").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Spacer()
                                FerroSegmentedControl(selection: $model.searchInspectorTab, options: ["Breakdown", "Step-2 JSON"], label: { $0 })
                            }

                            if let hit = selectedHit {
                                if model.searchInspectorTab == "Breakdown" {
                                    HStack {
                                        Text("Fused RRF Score").font(.system(size: 11.5)).foregroundStyle(theme.textMuted)
                                        Spacer()
                                        Text(String(format: "%.3f", hit.scores.rrfScore)).font(theme.monoFont(13.5)).foregroundStyle(theme.accent)
                                    }
                                    FerroScoreBar(label: "BM25F Code", value: hit.scores.bm25, valueText: String(format: "%.2f", hit.scores.bm25), color: theme.accent)
                                    FerroScoreBar(label: "Dense Vector", value: hit.scores.vector, valueText: String(format: "%.2f", hit.scores.vector), color: theme.info)
                                    FerroScoreBar(label: "1-Hop Graph", value: hit.scores.graph, valueText: String(format: "%.2f", hit.scores.graph), color: theme.success)
                                    FerroScoreBar(label: "Freshness", value: hit.scores.freshness, valueText: String(format: "%.2f", hit.scores.freshness), color: theme.success)
                                    FerroScoreBar(label: "Trust Tier", value: hit.scores.trust, valueText: String(format: "%.2f", hit.scores.trust), color: theme.success)

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("STEP-2 EXPANDED BODY (memories_get)").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                        Text(hit.atom.body).font(.system(size: 12)).foregroundStyle(theme.textSecondary)
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(theme.elevated)
                                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                } else {
                                    Text("""
                                    {
                                      "schema_version": 1,
                                      "contract_id": "@ferro/memories@1",
                                      "id": "\(hit.atom.id)",
                                      "kind": "\(hit.atom.kind.rawValue)",
                                      "freshness": "\(hit.freshnessText)",
                                      "trust_tier": "\(hit.sourceAttribution)",
                                      "card_tokens": \(hit.cardTokens),
                                      "budget_tokens": \(res.budgetTokens),
                                      "truncated_cards": 0
                                    }
                                    """)
                                    .font(theme.monoFont(11))
                                    .foregroundStyle(theme.textSecondary)
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(theme.canvas)
                                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                }
                            } else {
                                Text("Select a search result to inspect its RRF score breakdown.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(theme.textMuted)
                            }
                        }

                        FerroCard {
                            Text("Code-Aware Tokenizer Expansion").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                            Text("tokens: [\(qTokens.map { "\"\($0)\"" }.joined(separator: ", "))]")
                                .font(theme.monoFont(11)).foregroundStyle(theme.info)
                            Text("aliases: [\(qAliases.isEmpty ? "none" : qAliases.map { "\"\($0)\"" }.joined(separator: ", "))]")
                                .font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                        }
                    }
                }
                .frame(width: 390)
            }
            .padding(18)
        }
    }
}

// MARK: - 4. Brain Activity & REM Sleep Consolidation

struct BrainActivitySleepView: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        VStack(spacing: 0) {
            FerroSubbar {
                HStack(spacing: 10) {
                    FerroSubbarTabs(selection: $model.activitySleepTab, options: ActivitySleepTab.allCases, label: \.rawValue)
                    Text("Power: \(model.powerState.isOnACPower ? "AC" : "Battery") · Idle \(Int(model.powerState.idleSeconds))s")
                        .font(theme.monoFont(11))
                        .foregroundStyle(theme.textMuted)
                        .lineLimit(1)
                }
            } trailing: {
                HStack(spacing: 8) {
                    FerroSecondaryButton(model.isSyncing ? "Syncing…" : "Sync Harnesses Now", height: 28) {
                        model.syncHarnessesNow()
                    }
                    FerroPrimaryButton(title: "Run REM Sleep Now") {
                        model.triggerRemSleep()
                    }
                }
            }

            Group {
                switch model.activitySleepTab {
                case .engineHygiene:
                    VStack(spacing: 14) {
                        HStack(spacing: 12) {
                            FerroCard {
                                Text("NOISE LINES FOLDED").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                Text("\(model.noiseStrippedTotal)").font(theme.metricFont(21)).foregroundStyle(theme.textPrimary)
                                Text("\(model.liveIngestEvents.count) recorded ingest event\(model.liveIngestEvents.count == 1 ? "" : "s")")
                                    .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary)
                            }
                            FerroCard {
                                Text("LAST REM CONSOLIDATION").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                Text(model.lastSleepReport.map { "\(String(format: "%.1f", $0.durationMs)) ms" } ?? "—")
                                    .font(theme.metricFont(21)).foregroundStyle(theme.textPrimary)
                                if let rep = model.lastSleepReport {
                                    Text("Deduped: \(rep.duplicatesFolded) · Pruned: \(rep.atomsPruned) · Staged: \(rep.airlockStaged)")
                                        .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary)
                                } else {
                                    Text("No sleep consolidation run yet")
                                        .font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                                }
                            }
                            FerroCard {
                                Text("GUARDED PIPELINE DLQ").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                Text("\(model.store.redactionsApplied) redacted").font(theme.metricFont(21)).foregroundStyle(theme.textPrimary)
                                Text("\(model.store.deadLetters.count) dead-letter entries · 0 secrets on disk")
                                    .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary)
                            }
                        }

                        HStack(alignment: .top, spacing: 14) {
                            VStack(alignment: .leading, spacing: 10) {
                                let isFrozen = model.activePolicyRevision?.frozen ?? model.store.activeTuningPolicy().frozen
                                let revNum = model.activePolicyRevision?.revision ?? 0
                                let tel = model.adaptiveTelemetry
                                HStack {
                                    Text("Self-Adapting Policy Engine").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Spacer()
                                    FerroStatusDot(label: isFrozen ? "Frozen" : "Auto-Tune", color: isFrozen ? theme.warning : theme.success)
                                }
                                Text("Rev #\(revNum) · \(tel.signalsAnalyzed) signals · CTR \(Int((tel.overallCtr * 100).rounded()))% · \(tel.reformulationMissCount) misses · WAL \(tel.walBytes / 1024) KB")
                                    .font(theme.monoFont(10.5))
                                    .foregroundStyle(theme.textMuted)
                                    .lineLimit(1)
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Freeze Auto-Tune").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                        Text("Locks weights against automatic REM adjustments").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                    }
                                    Spacer()
                                    FerroToggleSwitch(isOn: isFrozen) { model.togglePolicyFrozen() }
                                }
                                .padding(9).background(theme.elevated).clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                                HStack(spacing: 8) {
                                    FerroQuietButton(title: "Evaluate & Tune") { model.runAdaptiveTuneNow() }
                                    FerroQuietButton(title: "Rollback") { model.rollbackPolicyRevision() }
                                    FerroQuietButton(title: "Optimize DB") { model.runStorageMaintenanceNow() }
                                    Spacer()
                                }

                                if let rationale = model.lastTuningEvaluation?.rationale ?? model.activePolicyRevision?.rationale, !rationale.isEmpty {
                                    Text(rationale)
                                        .font(theme.monoFont(10.5))
                                        .foregroundStyle(theme.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                } else {
                                    Text("Baseline clamped policy active (Trap 2–5 bounds protected).")
                                        .font(theme.monoFont(10.5))
                                        .foregroundStyle(theme.textMuted)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .background(theme.surface)
                            .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))

                            VStack(alignment: .leading, spacing: 10) {
                                let hyg = model.hygieneReport
                                let flaggedTotal = hyg.noiseCandidates.count + hyg.duplicateClusters.reduce(0) { $0 + max(0, $1.count - 1) }
                                HStack {
                                    Text("Memory Hygiene & Quarantine").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Spacer()
                                    FerroCategoryTag(flaggedTotal > 0 ? "\(flaggedTotal) flagged" : "Clean", tint: flaggedTotal > 0 ? theme.warning : theme.success)
                                }
                                Text("Healthy \(hyg.healthyCount)/\(hyg.totalAtoms) · Duplicates \(hyg.duplicateClusters.count) · Stale \(hyg.staleCandidates.count) · Quarantined \(model.quarantinedAtoms.count)")
                                    .font(theme.monoFont(10.5))
                                    .foregroundStyle(theme.textMuted)
                                    .lineLimit(1)
                                HStack(spacing: 8) {
                                    FerroQuietButton(title: "Quarantine Noise") { model.runHygieneQuarantineNoise() }
                                    FerroQuietButton(title: "Merge Duplicates") { model.runHygieneMergeDuplicates() }
                                    if !model.quarantinedAtoms.isEmpty {
                                        FerroQuietButton(title: "Prune All") { model.pruneAllQuarantined() }
                                    }
                                    Spacer()
                                }
                                if model.quarantinedAtoms.isEmpty {
                                    Text("Quarantine is empty. Flagged noise moves here reversibly before pruning.")
                                        .font(theme.monoFont(11))
                                        .foregroundStyle(theme.textMuted)
                                        .padding(10)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(theme.elevated)
                                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                    Spacer(minLength: 0)
                                } else {
                                    ScrollView {
                                        LazyVStack(spacing: 6) {
                                            ForEach(model.quarantinedAtoms) { rec in
                                                HStack(spacing: 8) {
                                                    VStack(alignment: .leading, spacing: 2) {
                                                        Text(rec.atom.title)
                                                            .font(.system(size: 11.5, weight: .semibold))
                                                            .foregroundStyle(theme.textPrimary)
                                                            .lineLimit(1)
                                                        Text(rec.reason)
                                                            .font(theme.monoFont(10))
                                                            .foregroundStyle(theme.textMuted)
                                                            .lineLimit(1)
                                                    }
                                                    Spacer()
                                                    FerroQuietButton(title: "Restore") { model.restoreQuarantinedAtom(id: rec.atom.id) }
                                                    FerroQuietButton(title: "Prune") { model.pruneQuarantinedAtom(id: rec.atom.id) }
                                                }
                                                .padding(8)
                                                .background(theme.elevated)
                                                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                            }
                                        }
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .background(theme.surface)
                            .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                case .remPolicy:
                    HStack(alignment: .top, spacing: 14) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Sleep Consolidation LLM Auto-Detect").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Spacer()
                                FerroDropdown(
                                    selection: $model.sleepSchedule,
                                    options: ["Idle on AC (Recommended)", "Nightly 02:00", "Manual Only", "Deterministic Only (Off)"],
                                    label: { $0 },
                                    prefix: "REM Schedule",
                                    minWidth: 230,
                                    height: 26
                                )
                            }
                            ScrollView {
                                VStack(spacing: 8) {
                                    ForEach(model.sleepLlms) { opt in
                                        Button {
                                            model.selectedSleepLlmId = opt.id
                                        } label: {
                                            HStack {
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(opt.displayName).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                                    Text(opt.detail).font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted).lineLimit(1)
                                                }
                                                Spacer()
                                                if opt.recommended {
                                                    FerroCategoryTag("Recommended", tint: theme.success)
                                                } else {
                                                    FerroStatusDot(label: opt.available ? "Ready" : "Unavailable", color: opt.available ? theme.success : theme.textMuted)
                                                }
                                            }
                                            .padding(9)
                                            .background(theme.elevated)
                                            .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(model.selectedSleepLlmId == opt.id ? theme.accent : theme.borderSubtle, lineWidth: 1))
                                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(theme.surface)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))

                        VStack(alignment: .leading, spacing: 10) {
                            Text("Plasticity & Decay Policy").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Real-Time Deterministic Extractor").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Text("Error->fix pairs & corrections always active offline").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                }
                                Spacer()
                                FerroCategoryTag("On · Protected", tint: theme.success)
                            }
                            .padding(9).background(theme.elevated).clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Auto-Prune Unrecalled Ring-0 Episodes (> 14d)").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Text("Pinned & corroborated (>= 2) atoms resist decay").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                }
                                Spacer()
                                FerroToggleSwitch(isOn: model.autoPruneEnabled) { model.autoPruneEnabled.toggle() }
                            }
                            .padding(9).background(theme.elevated).clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Stage Ring 2 Candidates in Daily Sleep Review").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Text("Requires manual Airlock approval before network egress").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                }
                                Spacer()
                                FerroToggleSwitch(isOn: model.stageAirlockEnabled) { model.stageAirlockEnabled.toggle() }
                            }
                            .padding(9).background(theme.elevated).clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(theme.surface)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))
                    }

                case .liveStream:
                    HStack(alignment: .top, spacing: 14) {
                        LiveHippocampusCard(model: model, maxHeight: .infinity, fillHeight: true)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Guarded Pipeline DLQ").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Spacer()
                                FerroCategoryTag("\(model.store.deadLetters.count) entries", tint: model.store.deadLetters.isEmpty ? theme.success : theme.warning)
                            }
                            Text("\(model.store.redactionsApplied) secrets redacted fail-closed · \(model.noiseStrippedTotal) noise lines folded across \(model.liveIngestEvents.count) ingest events.")
                                .font(theme.monoFont(10.5))
                                .foregroundStyle(theme.textMuted)
                            if model.store.deadLetters.isEmpty {
                                Text("No blocked or dead-lettered items. Secret paths and Ring-0 egress violations appear here.")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(theme.textMuted)
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(theme.elevated)
                                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                Spacer(minLength: 0)
                            } else {
                                ScrollView {
                                    LazyVStack(spacing: 6) {
                                        ForEach(model.store.deadLetters) { dl in
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(dl.reason).font(theme.monoFont(11)).foregroundStyle(theme.warning)
                                                Text(dl.detail).font(.system(size: 11)).foregroundStyle(theme.textSecondary).lineLimit(2)
                                            }
                                            .padding(8)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(theme.elevated)
                                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                        .padding(14)
                        .frame(width: 390)
                        .frame(maxHeight: .infinity, alignment: .topLeading)
                        .background(theme.surface)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
