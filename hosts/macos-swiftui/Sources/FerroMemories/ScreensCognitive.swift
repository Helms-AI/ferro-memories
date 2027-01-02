import FerroMemoriesKit
import SwiftUI

// MARK: - Home forms

struct RememberAtomPanel: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        FerroCard(highlighted: true) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add a memory").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                    Text("Secrets are removed before it is saved. Memories that cite a .env file are refused.").font(.system(size: 11.5)).foregroundStyle(theme.textMuted)
                }
                Spacer()
                FerroQuietButton(title: "Cancel") { model.homeForm = nil }
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Title").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Short title…", text: $model.rememberTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textPrimary)
                        .padding(7)
                        .background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Kind").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    FerroDropdown(selection: $model.rememberKind, options: AtomKind.allCases, label: { $0.displayName }, minWidth: 130, height: 30)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("May be shared with").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    FerroDropdown(selection: $model.rememberRing, options: TrustRing.allCases, label: { $0.audience }, minWidth: 100, height: 30)
                }
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("What to remember").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Actionable fix or decision…", text: $model.rememberSummary)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textPrimary)
                        .padding(7)
                        .background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("File it is about").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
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
                    Text("Error code").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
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
                    FerroSecondaryButton("Save memory", highlighted: true, height: 30) { model.submitRememberAtom() }
                }
            }
        }
    }
}

struct EditAtomPanel: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel
    let atomId: String

    var body: some View {
        FerroCard(highlighted: true) {
            HStack {
                Text("Edit this memory").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                Spacer()
                FerroQuietButton(title: "Cancel") { model.homeForm = nil }
            }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Title").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Short title…", text: $model.editTitle)
                        .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(theme.textPrimary)
                        .padding(7).background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Kind").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    FerroDropdown(selection: $model.editKind, options: AtomKind.allCases, label: { $0.displayName }, minWidth: 130, height: 30)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("May be shared with").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    FerroDropdown(selection: $model.editRing, options: TrustRing.allCases, label: { $0.audience }, minWidth: 100, height: 30)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("What to remember").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                TextField("What to remember…", text: $model.editSummary)
                    .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(theme.textPrimary)
                    .padding(7).background(theme.canvas)
                    .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
            }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Files it is about").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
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
                    FerroSecondaryButton("Save changes", highlighted: true, height: 30) { model.submitEditAtom() }
                }
            }
        }
    }
}

struct SupersedeAtomPanel: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel
    let oldAtomId: String

    var body: some View {
        FerroCard(highlighted: true) {
            HStack {
                Text("Replace this memory").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                Spacer()
                FerroQuietButton(title: "Cancel") { model.homeForm = nil }
            }
            Text("Agents get the new memory first. The old one stays in the list, marked as replaced.")
                .font(.system(size: 11.5)).foregroundStyle(theme.textMuted)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("New title").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("Short title…", text: $model.supersedeTitle)
                        .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(theme.textPrimary)
                        .padding(7).background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("What to remember").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("What is true now…", text: $model.supersedeSummary)
                        .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(theme.textPrimary)
                        .padding(7).background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Kind").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    FerroDropdown(selection: $model.supersedeKind, options: AtomKind.allCases, label: { $0.displayName }, minWidth: 125, height: 30)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(" ").font(.system(size: 11))
                    FerroSecondaryButton("Replace", highlighted: true, height: 30) { model.submitSupersedeAtom() }
                }
            }
        }
    }
}

struct ForgetConfirmBanner: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel
    let atomId: String

    var body: some View {
        HStack {
            Text("Forget “\(model.atoms.first { $0.id == atomId }?.title ?? atomId)”? This deletes it from this Mac.")
                .font(theme.bodyFont(13, weight: .medium)).foregroundStyle(theme.textPrimary)
            Spacer()
            FerroQuietButton(title: "Cancel") { model.homeForm = nil }
            FerroSecondaryButton("Forget it", highlighted: true, height: 26) { model.confirmForgetAtom() }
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
                }
                .padding(18)
            }
        }
    }
}
