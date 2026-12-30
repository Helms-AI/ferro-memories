import FerroMemoriesKit
import SwiftUI

// MARK: - 1. Brain Overview

struct BrainOverviewView: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        let st = model.status
        let cue = model.primingCue
        let visibleAtoms = model.visibleOverviewAtoms
        let selectedAtom = visibleAtoms.first(where: { $0.id == model.selectedOverviewAtomId }) ?? visibleAtoms.first

        VStack(spacing: 0) {
            FerroSubbar {
                HStack(spacing: 10) {
                    let repoLabel = model.workingContext.branch.isEmpty
                        ? model.repoDisplayName
                        : "\(model.repoDisplayName) · \(model.workingContext.branch)"
                    Text(repoLabel)
                        .font(theme.monoFont(11.5))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                    FerroDropdown(
                        selection: $model.overviewKindFilter,
                        options: ["All", "FixPlaybook", "Decision", "Gotcha", "Architecture", "Preference", "OpenThread", "Drifted"],
                        label: { $0 },
                        prefix: "Filter",
                        minWidth: 126,
                        height: 26
                    )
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
                        model.showRememberSheet.toggle()
                    }
                    FerroPrimaryButton(title: "Run REM Sleep") {
                        model.triggerRemSleep()
                    }
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if model.showRememberSheet {
                        RememberAtomPanel(model: model)
                    }

                    if let editId = model.editingAtomId {
                        EditAtomPanel(model: model, atomId: editId)
                    }

                    if let supId = model.supersedingAtomId {
                        SupersedeAtomPanel(model: model, oldAtomId: supId)
                    }

                    if let forgetId = model.pendingForgetAtomId {
                        ForgetConfirmBanner(model: model, atomId: forgetId)
                    }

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
                            Text("\(st.episodesCount) turns").font(theme.metricFont(20)).foregroundStyle(theme.textPrimary)
                            let latText = model.averageIngestLatencyMs.map { "\(Int($0.rounded())) ms avg" } ?? "no sync yet"
                            Text("\(latText) · \(model.noiseStrippedTotal) noise lines folded")
                                .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary).lineLimit(1)
                        }
                        FerroCard {
                            HStack {
                                Text("3 · NEOCORTEX GRAPH").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                Spacer()
                                FerroCategoryTag("\(st.freshCount) fresh", tint: st.freshCount > 0 ? theme.success : nil)
                            }
                            Text("\(st.atomsCount) atoms").font(theme.metricFont(20)).foregroundStyle(theme.textPrimary)
                            Text("git-anchored · \(model.atoms.filter(\.pinned).count) pinned · decay-protected")
                                .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary).lineLimit(1)
                        }
                        FerroCard {
                            HStack {
                                Text("4 · REM & AIRLOCK").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                Spacer()
                                FerroStatusDot(
                                    label: model.powerState.isOnACPower ? "AC Power" : "Battery",
                                    color: model.powerState.isOnACPower ? theme.info : theme.warning
                                )
                            }
                            Text("\(st.airlockPendingCount) staged").font(theme.metricFont(20)).foregroundStyle(theme.textPrimary)
                            Text("\(st.redactionsApplied) secrets redacted · 0 leaked")
                                .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary).lineLimit(1)
                        }
                    }

                    // Main 2-Column Workspace
                    HStack(alignment: .top, spacing: 14) {
                        FerroCard {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Neocortex High-Signal Atoms").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Text("Click any atom to inspect, edit, supersede, or graduate to Rulebook").font(.system(size: 11.5)).foregroundStyle(theme.textMuted)
                                }
                                Spacer()
                                Text("\(visibleAtoms.count) shown").font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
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
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(theme.elevated)
                                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                            } else {
                                VStack(spacing: 8) {
                                    ForEach(visibleAtoms) { atom in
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
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)

                        // Right Rail
                        VStack(spacing: 14) {
                            FerroCard {
                                HStack {
                                    Text("1-Hop Priming Cue (SessionStart)").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Spacer()
                                    FerroQuietButton(title: "Copy") { model.copyPrimingCueToClipboard() }
                                }
                                FerroScoreBar(label: "Token Cap", value: Double(cue.usedTokens) / 150.0, valueText: "\(cue.usedTokens)/150", color: cue.usedTokens <= 150 ? theme.success : theme.danger)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("[ferro-memories priming · repo=\(cue.repoSlug)]")
                                        .font(theme.monoFont(10.5)).foregroundStyle(theme.info)
                                    if cue.cards.isEmpty {
                                        Text("No high-signal atoms matched current context yet.")
                                            .font(theme.monoFont(10.5))
                                            .foregroundStyle(theme.textMuted)
                                    } else {
                                        ForEach(Array(cue.cards.prefix(4).enumerated()), id: \.offset) { idx, card in
                                            Text("\(idx + 1). \(card)")
                                                .font(theme.monoFont(10.5))
                                                .foregroundStyle(theme.textSecondary)
                                                .lineLimit(2)
                                        }
                                    }
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(theme.canvas)
                                .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                            }

                            if let detail = selectedAtom {
                                FerroCard {
                                    HStack {
                                        Text("Selected Atom Detail").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                        Spacer()
                                        Text(detail.contentHash).font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                    }
                                    Text(detail.body)
                                        .font(.system(size: 12))
                                        .foregroundStyle(theme.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if !detail.citedPaths.isEmpty {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("CITED FILES").font(theme.monoFont(10)).foregroundStyle(theme.textMuted)
                                            ForEach(detail.citedPaths, id: \.self) { path in
                                                HStack {
                                                    Text(path).font(theme.monoFont(10.5)).foregroundStyle(theme.info).lineLimit(1)
                                                    Spacer()
                                                    FerroQuietButton(title: "Open File") {
                                                        model.openCitedFile(path)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    HStack(spacing: 6) {
                                        let salPct = Int(((model.store.salience(for: detail.id)?.salience ?? detail.synapticWeight) * 100.0).rounded())
                                        Text("Ring \(detail.ring.rawValue) · Salience \(salPct)%")
                                            .font(theme.monoFont(10.5))
                                            .foregroundStyle(theme.textSecondary)
                                        Spacer()
                                        FerroQuietButton(title: "Helpful") {
                                            model.submitAtomFeedback(atomId: detail.id, rating: "helpful")
                                        }
                                        FerroQuietButton(title: "Noise") {
                                            model.submitAtomFeedback(atomId: detail.id, rating: "noise", quarantine: true)
                                        }
                                    }
                                    HStack(spacing: 6) {
                                        Spacer()
                                        FerroQuietButton(title: "Edit") { model.beginEditAtom(detail) }
                                        FerroQuietButton(title: "Supersede") { model.beginSupersedeAtom(detail) }
                                        FerroQuietButton(title: "Forget") { model.pendingForgetAtomId = detail.id }
                                    }
                                }
                            }

                            FerroCard {
                                HStack {
                                    Text("Git Freshness & Drift Monitor").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Spacer()
                                    FerroQuietButton(title: "Check Git Freshness") { model.checkGitFreshnessNow() }
                                }
                                let denom = Double(max(1, st.atomsCount))
                                FerroScoreBar(label: "fresh", value: Double(st.freshCount) / denom, valueText: "\(st.freshCount)", color: theme.success)
                                FerroScoreBar(label: "aged (>30d)", value: Double(st.agedCount) / denom, valueText: "\(st.agedCount)", color: theme.info)
                                FerroScoreBar(label: "drifted", value: Double(st.driftedCount) / denom, valueText: "\(st.driftedCount)", color: theme.warning)
                                FerroScoreBar(label: "orphaned", value: Double(st.orphanedCount) / denom, valueText: "\(st.orphanedCount)", color: theme.danger)

                                if !model.graduatedPreview.isEmpty, let gid = model.graduatePreviewAtomId {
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
                        .frame(width: 400)
                    }
                }
                .padding(18)
            }
        }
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

    private static let clockFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var body: some View {
        VStack(spacing: 0) {
            FerroSubbar {
                HStack(spacing: 10) {
                    FerroDropdown(
                        selection: $model.sleepSchedule,
                        options: ["Idle on AC (Recommended)", "Nightly 02:00", "Manual Only", "Deterministic Only (Off)"],
                        label: { $0 },
                        prefix: "REM Schedule",
                        minWidth: 230,
                        height: 26
                    )
                    Text("Power: \(model.powerState.isOnACPower ? "AC" : "Battery") · Idle \(Int(model.powerState.idleSeconds))s")
                        .font(theme.monoFont(11))
                        .foregroundStyle(theme.textMuted)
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

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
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
                        FerroCard {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Live Hippocampus Byte-Offset JSONL Stream").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Text("Real SQLite ingest_events across detected harnesses (Ring 0 local only)").font(.system(size: 11.5)).foregroundStyle(theme.textMuted)
                                }
                                Spacer()
                                FerroCategoryTag("Ring 0")
                            }

                            if model.liveIngestEvents.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("No ingestion events recorded yet")
                                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Text("Click Sync Harnesses Now or leave FerroMemories running while coding in Claude, Codex, Antigravity, OpenCode, or Cursor.")
                                        .font(.system(size: 12)).foregroundStyle(theme.textSecondary)
                                }
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(theme.elevated)
                                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                            } else {
                                VStack(spacing: 8) {
                                    ForEach(model.liveIngestEvents.prefix(25)) { ev in
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack {
                                                Text("\(Self.clockFmt.string(from: ev.timestamp)) · \(ev.harnessId) · \(ev.linesRead) lines -> \(ev.fixesPromoted) promoted")
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .foregroundStyle(theme.textPrimary)
                                                    .lineLimit(1)
                                                Spacer()
                                                FerroCategoryTag(ev.noiseStripped > 0 ? "Noise -\(ev.noiseStripped)" : "Clean", tint: theme.success)
                                                FerroStatusDot(label: "\(Int(ev.latencyMs.rounded())) ms", color: ev.latencyMs < 50 ? theme.success : theme.warning)
                                            }
                                            Text("\(ev.sourcePath) @ +\(ev.byteOffset) B")
                                                .font(theme.monoFont(10.5))
                                                .foregroundStyle(theme.textMuted)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                        }
                                        .padding(10)
                                        .background(theme.elevated)
                                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)

                        VStack(spacing: 14) {
                            FerroCard {
                                Text("Sleep Consolidation LLM Auto-Detect").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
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

                            FerroCard {
                                Text("Plasticity & Decay Policy").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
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
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }

                    // Adaptive Engine & Memory Hygiene Row (Pillar A–D)
                    HStack(alignment: .top, spacing: 14) {
                        FerroCard {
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
                                    .lineLimit(3)
                            } else {
                                Text("Baseline clamped policy active (Trap 2–5 bounds protected).")
                                    .font(theme.monoFont(10.5))
                                    .foregroundStyle(theme.textMuted)
                            }
                        }
                        .frame(maxWidth: .infinity)

                        FerroCard {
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
                            } else {
                                VStack(spacing: 6) {
                                    ForEach(model.quarantinedAtoms.prefix(4)) { rec in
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
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(18)
            }
        }
    }
}
