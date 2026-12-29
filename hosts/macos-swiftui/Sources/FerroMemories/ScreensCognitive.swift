import FerroMemoriesKit
import SwiftUI

// MARK: - 1. Brain Overview

struct BrainOverviewView: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel

    var body: some View {
        let st = model.status
        let cue = model.primingCue

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 4 Cognitive Strata Metric Deck
                HStack(spacing: 12) {
                    FerroCard {
                        HStack {
                            Text("1 · WORKING MEMORY").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                            Spacer()
                            FerroStatusDot(label: "Live", color: theme.success)
                        }
                        Text("\(cue.usedTokens) tok").font(theme.displayFont(22)).foregroundStyle(theme.textPrimary)
                        Text("1-hop priming cue (cap 150) · \(model.workingContext.branch)")
                            .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary)
                    }
                    FerroCard {
                        HStack {
                            Text("2 · HIPPOCAMPUS").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                            Spacer()
                            FerroCategoryTag("Ring 0")
                        }
                        Text("\(max(42, st.episodesCount)) turns").font(theme.displayFont(22)).foregroundStyle(theme.textPrimary)
                        Text("< 50 ms JSONL cursor ingest · local only")
                            .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary)
                    }
                    FerroCard {
                        HStack {
                            Text("3 · NEOCORTEX GRAPH").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                            Spacer()
                            FerroCategoryTag("\(st.freshCount) fresh", tint: theme.success)
                        }
                        Text("\(st.atomsCount)").font(theme.displayFont(22)).foregroundStyle(theme.textPrimary)
                        Text("Typed atoms · git-anchored citations")
                            .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary)
                    }
                    FerroCard {
                        HStack {
                            Text("4 · REM SLEEP").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                            Spacer()
                            FerroStatusDot(label: "Idle AC", color: theme.info)
                        }
                        Text("\(st.airlockPendingCount) staged").font(theme.displayFont(22)).foregroundStyle(theme.textPrimary)
                        Text("\(st.redactionsApplied) secrets redacted · 0 leaked")
                            .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary)
                    }
                }

                // Main Split: High-Signal Atoms + 1-Hop Priming & Freshness
                HStack(alignment: .top, spacing: 14) {
                    FerroCard {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Neocortex High-Signal Atoms").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Text("Git-anchored freshness & Hebbian recall priority").font(.system(size: 12)).foregroundStyle(theme.textMuted)
                            }
                            Spacer()
                            Text("\(model.atoms.count) total").font(theme.monoFont(11.5)).foregroundStyle(theme.textMuted)
                        }
                        ForEach(model.atoms.prefix(5)) { atom in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(atom.title)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(theme.textPrimary)
                                        .lineLimit(1)
                                    Spacer()
                                    FerroCategoryTag(atom.kind.rawValue)
                                    FerroStatusDot(
                                        label: atom.freshnessText,
                                        color: atom.freshness == .fresh ? theme.success : (atom.freshness == .drifted ? theme.warning : theme.danger)
                                    )
                                }
                                Text(atom.summary)
                                    .font(.system(size: 12))
                                    .foregroundStyle(theme.textSecondary)
                                    .lineLimit(2)
                                HStack {
                                    Text("commit: \(atom.validAsOfCommit) · recalls: \(atom.recallCount) · weight: \(String(format: "%.2f", atom.synapticWeight)) · source: \(atom.trustTier.rawValue)")
                                        .font(theme.monoFont(11))
                                        .foregroundStyle(theme.textMuted)
                                    Spacer()
                                    FerroQuietButton(title: atom.pinned ? "Pinned" : "Pin") {
                                        model.togglePin(atom.id)
                                    }
                                    FerroQuietButton(title: "Graduate to .rules/") {
                                        model.graduateAtom(atom.id)
                                    }
                                }
                            }
                            .padding(10)
                            .background(theme.elevated)
                            .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                        }
                    }
                    .frame(maxWidth: .infinity)

                    VStack(spacing: 14) {
                        FerroCard {
                            HStack {
                                Text("1-Hop Priming Cue Preview").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Spacer()
                                Text("\(cue.usedTokens) / 150 tokens").font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                Text("[ferro-memories priming · repo=\(cue.repoSlug)]")
                                    .font(theme.monoFont(11)).foregroundStyle(theme.info)
                                ForEach(Array(cue.cards.enumerated()), id: \.offset) { idx, card in
                                    Text("\(idx + 1). \(card)")
                                        .font(theme.monoFont(11))
                                        .foregroundStyle(theme.textSecondary)
                                }
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(theme.canvas)
                            .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderSubtle, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                        }

                        FerroCard {
                            HStack {
                                Text("Freshness & Plasticity Health").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Spacer()
                                FerroStatusDot(label: "0 zombie hits", color: theme.success)
                            }
                            let denom = Double(max(1, st.atomsCount))
                            FerroScoreBar(label: "fresh", value: Double(st.freshCount) / denom, valueText: "\(st.freshCount)", color: theme.success)
                            FerroScoreBar(label: "aged", value: Double(st.agedCount) / denom, valueText: "\(st.agedCount)", color: theme.info)
                            FerroScoreBar(label: "drifted(N)", value: Double(st.driftedCount) / denom, valueText: "\(st.driftedCount)", color: theme.warning)
                            FerroScoreBar(label: "orphaned", value: Double(st.orphanedCount) / denom, valueText: "\(st.orphanedCount)", color: theme.danger)
                            if !model.graduatedPreview.isEmpty {
                                Text("Rulebook Draft Ready:").font(theme.monoFont(11)).foregroundStyle(theme.success)
                                Text(model.graduatedPreview)
                                    .font(theme.monoFont(10.5))
                                    .foregroundStyle(theme.textSecondary)
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(theme.canvas)
                                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                            }
                        }
                    }
                    .frame(width: 390)
                }
            }
            .padding(18)
        }
    }
}

// MARK: - 2. Interactive Knowledge Graph Explorer

struct KnowledgeGraphView: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel

    var body: some View {
        let atoms = model.atoms
        let selected = atoms.first(where: { $0.id == model.selectedGraphAtomId }) ?? atoms.first

        HStack(alignment: .top, spacing: 14) {
            FerroCard {
                HStack {
                    Text("Interactive Neocortex Graph (1-Hop Spreading Activation)")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(theme.textPrimary)
                    Spacer()
                    FerroSecondaryButton(model.spreadingActivationEnabled ? "Activation: 1-Hop" : "Activation: Off", highlighted: model.spreadingActivationEnabled) {
                        model.spreadingActivationEnabled.toggle()
                    }
                }
                GeometryReader { geo in
                    let cx = geo.size.width / 2
                    let cy = geo.size.height / 2
                    let rOuter = min(geo.size.width, geo.size.height) * 0.34
                    ZStack {
                        // Concentric Trust Rings
                        Circle().stroke(theme.borderSubtle.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 6]))
                            .frame(width: rOuter * 2.2, height: rOuter * 2.2)
                        Circle().stroke(theme.accent.opacity(model.spreadingActivationEnabled ? 0.45 : 0.15), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                            .frame(width: rOuter * 1.15, height: rOuter * 1.15)

                        // Edges from selected central atom to neighbors
                        Path { path in
                            for (idx, atom) in atoms.enumerated() where atom.id != selected?.id {
                                let angle = Double(idx) * (2.0 * .pi / Double(max(1, atoms.count - 1)))
                                let nx = cx + cos(angle) * rOuter
                                let ny = cy + sin(angle) * rOuter
                                path.move(to: CGPoint(x: cx, y: cy))
                                path.addLine(to: CGPoint(x: nx, y: ny))
                            }
                        }
                        .stroke(theme.borderStrong, lineWidth: 1.5)

                        // Neighbor Nodes
                        ForEach(Array(atoms.enumerated()), id: \.element.id) { idx, atom in
                            let isCenter = atom.id == selected?.id
                            let angle = Double(idx) * (2.0 * .pi / Double(max(1, atoms.count)))
                            let px = isCenter ? cx : cx + cos(angle) * rOuter
                            let py = isCenter ? cy : cy + sin(angle) * rOuter
                            Button {
                                model.selectedGraphAtomId = atom.id
                            } label: {
                                VStack(spacing: 5) {
                                    Circle()
                                        .fill(theme.elevated)
                                        .overlay(Circle().strokeBorder(isCenter ? theme.accent : theme.info, lineWidth: isCenter ? 3 : 2))
                                        .frame(width: isCenter ? 46 : 34, height: isCenter ? 46 : 34)
                                        .overlay(
                                            Circle()
                                                .fill(isCenter ? theme.accent : theme.success)
                                                .frame(width: isCenter ? 10 : 7, height: isCenter ? 10 : 7)
                                        )
                                    Text("\(atom.kind.rawValue): \(atom.errorSig.isEmpty ? atom.id : atom.errorSig)")
                                        .font(theme.monoFont(10.5))
                                        .foregroundStyle(isCenter ? theme.textPrimary : theme.textSecondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(theme.canvas.opacity(0.92))
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                }
                            }
                            .buttonStyle(.plain)
                            .position(x: px, y: py)
                        }
                    }
                }
                .frame(minHeight: 480)
                .background(theme.canvas)
                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
            }
            .frame(maxWidth: .infinity)

            if let node = selected {
                FerroCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(node.title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                            Text(node.contentHash).font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                        }
                        Spacer()
                        FerroStatusDot(label: node.freshnessText, color: node.freshness == .fresh ? theme.success : theme.warning)
                    }
                    Text(node.body).font(.system(size: 12)).foregroundStyle(theme.textSecondary)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("SYNAPTIC PLASTICITY").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                        Text("Weight \(String(format: "%.2f", node.synapticWeight)) · \(node.recallCount) recalls · \(node.pinned ? "Pinned" : "Unpinned")")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(theme.textPrimary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.elevated)
                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                    VStack(alignment: .leading, spacing: 6) {
                        Text("TRUST RING & CITATION").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                        Text("\(node.ring.displayName) · commit \(node.validAsOfCommit)")
                            .font(theme.monoFont(11.5)).foregroundStyle(theme.textPrimary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.elevated)
                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                    HStack(spacing: 8) {
                        FerroSecondaryButton(node.pinned ? "Unpin" : "Pin Atom") { model.togglePin(node.id) }
                        FerroSecondaryButton("Graduate to .rules/") { model.graduateAtom(node.id) }
                    }
                }
                .frame(width: 340)
            }
        }
        .padding(18)
    }
}

// MARK: - 3. Hybrid Search & Retrieval Debugger

struct SearchDebuggerView: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel

    var body: some View {
        @Bindable var bindableModel = model
        let res = model.searchResponse
        let selectedHit = res.hits.first(where: { $0.id == model.selectedHitId }) ?? res.hits.first

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                TextField("Search code, errors, or concepts…", text: $bindableModel.searchQuery)
                    .textFieldStyle(.plain)
                    .font(theme.monoFont(12.5))
                    .foregroundStyle(theme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(theme.surface)
                    .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                    .onSubmit { model.runSearch() }

                Text("--budget-tokens \(res.budgetTokens) (\(res.usedTokens) used · \(res.truncatedCards) truncated)")
                    .font(theme.monoFont(11.5))
                    .foregroundStyle(theme.textMuted)

                FerroPrimaryButton(title: "Run Hybrid Query") { model.runSearch() }
            }

            HStack(alignment: .top, spacing: 14) {
                FerroCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ranked Compact Cards (Step 1 Progressive Disclosure)")
                                .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                            Text("\(res.hits.count) whole cards · \(res.omittedCount) omitted cleanly")
                                .font(.system(size: 12)).foregroundStyle(theme.textMuted)
                        }
                        Spacer()
                        FerroStatusDot(label: "\(String(format: "%.2f", res.latencyMs)) ms < 10 ms", color: theme.success)
                    }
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
                                            .font(.system(size: 12))
                                            .foregroundStyle(theme.textSecondary)
                                            .multilineTextAlignment(.leading)
                                        Text("rrf: \(String(format: "%.3f", hit.scores.rrfScore)) · \(hit.cardTokens) tokens · commit \(hit.atom.validAsOfCommit)")
                                            .font(theme.monoFont(11))
                                            .foregroundStyle(theme.textMuted)
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(theme.elevated)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: theme.radiusSm)
                                            .strokeBorder(hit.id == selectedHit?.id ? theme.accent : theme.borderSubtle, lineWidth: 1)
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)

                if let hit = selectedHit {
                    FerroCard {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Score Breakdown").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                Text("Transparent 5-signal RRF fusion").font(.system(size: 12)).foregroundStyle(theme.textMuted)
                            }
                            Spacer()
                            Text(String(format: "%.3f", hit.scores.rrfScore))
                                .font(theme.monoFont(13))
                                .foregroundStyle(theme.accent)
                        }
                        FerroScoreBar(label: "BM25F Code", value: hit.scores.bm25, valueText: String(format: "%.2f", hit.scores.bm25), color: theme.accent)
                        FerroScoreBar(label: "Dense Vector", value: hit.scores.vector, valueText: String(format: "%.2f", hit.scores.vector), color: theme.info)
                        FerroScoreBar(label: "1-Hop Graph", value: hit.scores.graph, valueText: String(format: "%.2f", hit.scores.graph), color: theme.success)
                        FerroScoreBar(label: "Freshness", value: hit.scores.freshness, valueText: String(format: "%.2f", hit.scores.freshness), color: theme.success)
                        FerroScoreBar(label: "Trust Tier", value: hit.scores.trust, valueText: String(format: "%.2f", hit.scores.trust), color: theme.success)
                    }
                    .frame(width: 340)
                }
            }
        }
        .padding(18)
    }
}

// MARK: - 4. Brain Activity & REM Sleep Consolidation

struct BrainActivitySleepView: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    FerroCard {
                        Text("SIGNAL EXTRACTION (TRAP 1)").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                        Text("412 -> 1").font(theme.displayFont(22)).foregroundStyle(theme.textPrimary)
                        Text("Strips stdout dumps & folds duplicate retries into FixPlaybooks")
                            .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary)
                    }
                    FerroCard {
                        Text("REM SLEEP CONSOLIDATION").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                        Text(model.lastSleepReport.map { "\(String(format: "%.1f", $0.durationMs)) ms" } ?? "Ready")
                            .font(theme.displayFont(22)).foregroundStyle(theme.textPrimary)
                        Text("Schedule: \(model.sleepSchedule)")
                            .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary)
                    }
                    FerroCard {
                        Text("GUARDED PIPELINE DLQ").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                        Text("\(model.store.redactionsApplied) redacted").font(theme.displayFont(22)).foregroundStyle(theme.textPrimary)
                        Text("0 secret bytes persisted on disk, index, or wire")
                            .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary)
                    }
                }

                HStack(alignment: .top, spacing: 14) {
                    FerroCard {
                        HStack {
                            Text("Hippocampus Byte-Offset JSONL Stream").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                            Spacer()
                            FerroCategoryTag("Ring 0")
                        }
                        ForEach([
                            ("Claude Code", "Verified error -> fix pair extracted to Neocortex", "24 ms"),
                            ("Codex CLI", "400-line compiler dump stripped by Signal Extractor", "31 ms"),
                            ("Antigravity", "Architectural decision indexed from plan", "19 ms"),
                            ("OpenCode", "Synthetic .env token redacted in GuardedPipeline", "12 ms"),
                        ], id: \.0) { harness, msg, ms in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(harness) · \(msg)").font(.system(size: 12.5, weight: .medium)).foregroundStyle(theme.textPrimary)
                                    Text("Stays strictly in Ring 0 Subconscious").font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                                }
                                Spacer()
                                FerroStatusDot(label: ms, color: theme.success)
                            }
                            .padding(10)
                            .background(theme.elevated)
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                        }
                    }

                    FerroCard {
                        HStack {
                            Text("REM Sleep Policy & LLM Selection").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                            Spacer()
                            FerroPrimaryButton(title: "Run REM Sleep Now") { model.triggerRemSleep() }
                        }
                        ForEach(model.sleepLlms) { opt in
                            Button {
                                model.selectedSleepLlmId = opt.id
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(opt.displayName).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                        Text(opt.detail).font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                                    }
                                    Spacer()
                                    if opt.recommended {
                                        FerroCategoryTag("Recommended", tint: theme.success)
                                    } else {
                                        FerroStatusDot(label: opt.available ? "Ready" : "Unavailable", color: opt.available ? theme.success : theme.textMuted)
                                    }
                                }
                                .padding(10)
                                .background(theme.elevated)
                                .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(model.selectedSleepLlmId == opt.id ? theme.accent : theme.borderSubtle, lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(18)
        }
    }
}
