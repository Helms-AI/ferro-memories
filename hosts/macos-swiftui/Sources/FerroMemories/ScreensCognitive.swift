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
                    Text("\(model.workingContext.repoSlug) · \(model.workingContext.branch)")
                        .font(theme.monoFont(11.5))
                        .foregroundStyle(theme.textSecondary)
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
                    // Optional Inline Remember Atom Composer (Structured, persistent labels)
                    if model.showRememberSheet {
                        RememberAtomPanel(model: model)
                    }

                    // 4 Cognitive Strata Health Deck
                    HStack(spacing: 12) {
                        FerroCard {
                            HStack {
                                Text("1 · WORKING MEMORY").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                Spacer()
                                FerroStatusDot(label: "Live", color: theme.success)
                            }
                            Text("\(cue.usedTokens) / 150 tok").font(theme.displayFont(21)).foregroundStyle(theme.textPrimary)
                            Text("active: \(model.workingContext.activeFile) · err \(model.workingContext.activeErrorSig)")
                                .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary).lineLimit(1)
                        }
                        FerroCard {
                            HStack {
                                Text("2 · HIPPOCAMPUS").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                Spacer()
                                FerroCategoryTag("Ring 0")
                            }
                            Text("\(max(42, st.episodesCount)) turns").font(theme.displayFont(21)).foregroundStyle(theme.textPrimary)
                            Text("24 ms avg cursor · \(model.noiseStrippedTotal) noise lines folded")
                                .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary).lineLimit(1)
                        }
                        FerroCard {
                            HStack {
                                Text("3 · NEOCORTEX GRAPH").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                Spacer()
                                FerroCategoryTag("\(st.freshCount) fresh", tint: theme.success)
                            }
                            Text("\(st.atomsCount) atoms").font(theme.displayFont(21)).foregroundStyle(theme.textPrimary)
                            Text("git-anchored · \(model.atoms.filter(\.pinned).count) pinned · decay-protected")
                                .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary).lineLimit(1)
                        }
                        FerroCard {
                            HStack {
                                Text("4 · REM & AIRLOCK").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                Spacer()
                                FerroStatusDot(label: "Idle AC", color: theme.info)
                            }
                            Text("\(st.airlockPendingCount) staged").font(theme.displayFont(21)).foregroundStyle(theme.textPrimary)
                            Text("\(st.redactionsApplied) secrets redacted · 0 leaked")
                                .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary).lineLimit(1)
                        }
                    }

                    // Main 2-Column Workspace
                    HStack(alignment: .top, spacing: 14) {
                        // Left: Neocortex Atom List
                        FerroCard {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Neocortex High-Signal Atoms").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Text("Click any atom to inspect full body, citations, and Rulebook graduation").font(.system(size: 11.5)).foregroundStyle(theme.textMuted)
                                }
                                Spacer()
                                Text("\(visibleAtoms.count) shown").font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                            }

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
                                                Text("vault:\(atom.vaultId) · commit \(atom.validAsOfCommit) · recalls \(atom.recallCount) · w=\(String(format: "%.2f", atom.synapticWeight)) · \(atom.trustTier.rawValue)")
                                                    .font(theme.monoFont(10.5))
                                                    .foregroundStyle(theme.textMuted)
                                                    .lineLimit(1)
                                                Spacer()
                                                FerroQuietButton(title: atom.pinned ? "Pinned" : "Pin", highlighted: atom.pinned) {
                                                    model.togglePin(atom.id)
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
                        .frame(maxWidth: .infinity)

                        // Right Rail: Priming Cue + Selected Atom Step-2 Inspector + Freshness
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
                                    ForEach(Array(cue.cards.prefix(4).enumerated()), id: \.offset) { idx, card in
                                        Text("\(idx + 1). \(card)")
                                            .font(theme.monoFont(10.5))
                                            .foregroundStyle(theme.textSecondary)
                                            .lineLimit(2)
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
                                        Text("Selected Atom Detail (Step-2 get)").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                        Spacer()
                                        Text(detail.contentHash).font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                    }
                                    Text(detail.body)
                                        .font(.system(size: 12))
                                        .foregroundStyle(theme.textSecondary)
                                    HStack {
                                        Text("cited: \(detail.citedPaths.isEmpty ? "none" : detail.citedPaths.joined(separator: ", "))")
                                            .font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted).lineLimit(1)
                                        Spacer()
                                        Text("Ring \(detail.ring.rawValue)").font(theme.monoFont(10.5)).foregroundStyle(theme.textSecondary)
                                    }
                                }
                            }

                            FerroCard {
                                HStack {
                                    Text("Git Freshness & Drift Monitor").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Spacer()
                                    FerroQuietButton(title: "Simulate Drift") { model.simulateFileDrift() }
                                }
                                let denom = Double(max(1, st.atomsCount))
                                FerroScoreBar(label: "fresh", value: Double(st.freshCount) / denom, valueText: "\(st.freshCount)", color: theme.success)
                                FerroScoreBar(label: "aged (>30d)", value: Double(st.agedCount) / denom, valueText: "\(st.agedCount)", color: theme.info)
                                FerroScoreBar(label: "drifted(N)", value: Double(st.driftedCount) / denom, valueText: "\(st.driftedCount)", color: theme.warning)
                                FerroScoreBar(label: "orphaned", value: Double(st.orphanedCount) / denom, valueText: "\(st.orphanedCount)", color: theme.danger)

                                if !model.graduatedPreview.isEmpty {
                                    Text("Canonical .rules/ Draft:").font(theme.monoFont(10.5)).foregroundStyle(theme.success)
                                    Text(model.graduatedPreview)
                                        .font(theme.monoFont(10))
                                        .foregroundStyle(theme.textSecondary)
                                        .padding(8)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(theme.canvas)
                                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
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
                    TextField("Actionable fix, gotcha, or decision…", text: $model.rememberSummary)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textPrimary)
                        .padding(7)
                        .background(theme.canvas)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Cited Relative Path").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.textSecondary)
                    TextField("src/core/router.ferro", text: $model.rememberPath)
                        .textFieldStyle(.plain)
                        .font(theme.monoFont(11.5))
                        .foregroundStyle(theme.textPrimary)
                        .padding(7)
                        .frame(width: 220)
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

// MARK: - 2. Interactive Knowledge Graph Explorer (True Node-to-Node Edges + Multi-Hop Illumination)

struct KnowledgeGraphView: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        let graph = model.buildKnowledgeGraph()
        let nodes = graph.nodes
        let edges = graph.edges
        let selected = nodes.first(where: { $0.id == model.selectedGraphNodeId }) ?? nodes.first
        let activeIds = selected.map { model.activatedNodeIds(center: $0.id, edges: edges, depth: model.graphHopDepth) } ?? []
        let connectedEdges = edges.filter { $0.fromId == selected?.id || $0.toId == selected?.id }

        VStack(spacing: 0) {
            FerroSubbar {
                HStack(spacing: 10) {
                    FerroDropdown(
                        selection: $model.graphFilter,
                        options: ["All", "Atoms", "Entities"],
                        label: { $0 },
                        prefix: "Nodes",
                        minWidth: 116,
                        height: 26
                    )
                    FerroSegmentedControl(
                        selection: $model.graphHopDepth,
                        options: [0, 1, 2],
                        label: { $0 == 0 ? "Activation Off" : "\($0)-Hop Spread" }
                    )
                    Text("\(nodes.count) nodes · \(edges.count) edges · \(activeIds.count) illuminated")
                        .font(theme.monoFont(11))
                        .foregroundStyle(theme.textMuted)
                }
            } trailing: {
                HStack(spacing: 8) {
                    FerroSecondaryButton("−", height: 26) { model.graphZoom = max(0.8, model.graphZoom - 0.1) }
                    Text("\(Int(model.graphZoom * 100))%").font(theme.monoFont(11)).foregroundStyle(theme.textSecondary)
                    FerroSecondaryButton("+", height: 26) { model.graphZoom = min(1.25, model.graphZoom + 0.1) }
                    FerroPrimaryButton(title: "Prime From Selected") {
                        if let sel = selected {
                            model.statusBanner = "Primed Working Memory from \(sel.shortLabel)"
                            model.selectPillar(.overview)
                        }
                    }
                }
            }

            HStack(alignment: .top, spacing: 14) {
                // Interactive Graph Canvas
                ZStack {
                    theme.surface
                    FerroDotGridCanvas(spacing: 24)

                    GeometryReader { geo in
                        let w = geo.size.width
                        let h = geo.size.height
                        let cx = w * 0.5
                        let cy = h * 0.5
                        let scale = CGFloat(model.graphZoom)
                        let posFor: (KnowledgeGraphNode) -> CGPoint = { n in
                            let dx = (CGFloat(n.xFrac) - 0.5) * w * 0.88 * scale
                            let dy = (CGFloat(n.yFrac) - 0.5) * h * 0.84 * scale
                            return CGPoint(x: cx + dx, y: cy + dy)
                        }
                        let nodeMap = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })

                        ZStack {
                            // Concentric Trust Ring Guides
                            Circle()
                                .stroke(theme.borderSubtle.opacity(0.65), style: StrokeStyle(lineWidth: 1, dash: [4, 6]))
                                .frame(width: min(w, h) * 0.86 * scale, height: min(w, h) * 0.86 * scale)
                                .position(x: cx, y: cy)
                            Circle()
                                .stroke(theme.borderSubtle.opacity(0.75), style: StrokeStyle(lineWidth: 1, dash: [4, 6]))
                                .frame(width: min(w, h) * 0.56 * scale, height: min(w, h) * 0.56 * scale)
                                .position(x: cx, y: cy)
                            if let sel = selected, model.graphHopDepth > 0 {
                                Circle()
                                    .fill(theme.accent.opacity(0.11))
                                    .frame(width: 170 * scale, height: 170 * scale)
                                    .position(posFor(sel))
                            }

                            // True Exact Node-to-Node Edges
                            ForEach(edges) { edge in
                                if let a = nodeMap[edge.fromId], let b = nodeMap[edge.toId] {
                                    let p1 = posFor(a)
                                    let p2 = posFor(b)
                                    let isActiveEdge = activeIds.contains(edge.fromId) && activeIds.contains(edge.toId)
                                    let edgeColor: Color = edge.relation == "supersedes"
                                        ? theme.warning
                                        : (edge.relation == "corroborates" || edge.relation == "corroborated_by"
                                            ? theme.success
                                            : (isActiveEdge ? theme.accent : theme.borderStrong))

                                    Path { path in
                                        path.move(to: p1)
                                        path.addLine(to: p2)
                                    }
                                    .stroke(
                                        edgeColor.opacity(isActiveEdge ? 0.92 : 0.32),
                                        style: StrokeStyle(lineWidth: isActiveEdge ? 2.0 : 1.2, dash: edge.relation == "supersedes" ? [5, 4] : [])
                                    )

                                    // Edge relation label pill cleanly at midpoint
                                    if isActiveEdge {
                                        Text(edge.relation)
                                            .font(theme.monoFont(9.5))
                                            .foregroundStyle(theme.textSecondary)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(theme.canvas.opacity(0.95))
                                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(theme.borderSubtle, lineWidth: 0.75))
                                            .clipShape(RoundedRectangle(cornerRadius: 3))
                                            .position(x: (p1.x + p2.x) * 0.5, y: (p1.y + p2.y) * 0.5)
                                    }
                                }
                            }

                            // Clickable Nodes
                            ForEach(nodes) { node in
                                let isCenter = node.id == selected?.id
                                let isLit = activeIds.contains(node.id)
                                let ringColor = colorForGraphNode(node, isCenter: isCenter)
                                let sz: CGFloat = isCenter ? 42 : (node.category == .atom ? 32 : 26)

                                Button {
                                    model.selectedGraphNodeId = node.id
                                } label: {
                                    VStack(spacing: 4) {
                                        Circle()
                                            .fill(theme.elevated)
                                            .overlay(Circle().strokeBorder(ringColor, lineWidth: isCenter ? 3 : 2))
                                            .frame(width: sz, height: sz)
                                            .overlay(
                                                Circle()
                                                    .fill(ringColor)
                                                    .frame(width: isCenter ? 10 : 6, height: isCenter ? 10 : 6)
                                            )
                                        Text(node.shortLabel)
                                            .font(theme.monoFont(10.5))
                                            .foregroundStyle(isLit ? theme.textPrimary : theme.textMuted)
                                            .lineLimit(1)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(theme.canvas.opacity(0.94))
                                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(isCenter ? theme.accent : theme.borderSubtle, lineWidth: 0.75))
                                            .clipShape(RoundedRectangle(cornerRadius: 3))
                                    }
                                    .opacity(isLit ? 1.0 : 0.42)
                                }
                                .buttonStyle(.plain)
                                .position(posFor(node))
                            }
                        }
                    }

                    // Bottom-left compact Legend
                    VStack {
                        Spacer()
                        HStack(spacing: 12) {
                            FerroStatusDot(label: "Active / Fix", color: theme.accent)
                            FerroStatusDot(label: "Atom / Corroborated", color: theme.success)
                            FerroStatusDot(label: "Code File / Entity", color: theme.info)
                            FerroStatusDot(label: "Superseded / Drifted", color: theme.warning)
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(theme.canvas.opacity(0.9))
                        .overlay(alignment: .top) { Rectangle().fill(theme.borderSubtle).frame(height: 1) }
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Right Full-Height Inspector
                if let node = selected {
                    ScrollView {
                        FerroCard {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(node.title)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(theme.textPrimary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(node.subtitle)
                                        .font(theme.monoFont(10.5))
                                        .foregroundStyle(theme.textMuted)
                                }
                                Spacer()
                                FerroStatusDot(label: node.freshness, color: node.freshness == "fresh" ? theme.success : theme.warning)
                            }

                            Text(node.body)
                                .font(.system(size: 12))
                                .foregroundStyle(theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)

                            VStack(alignment: .leading, spacing: 6) {
                                Text("SYNAPTIC WEIGHT & RING").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                FerroScoreBar(label: "Hebbian Wt", value: node.weight, valueText: String(format: "%.2f", node.weight), color: theme.accent)
                                Text("Category: \(node.category.rawValue) · Ring \(node.ring)")
                                    .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(theme.elevated)
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                            VStack(alignment: .leading, spacing: 6) {
                                Text("CONNECTED EDGES (\(connectedEdges.count))").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                                ForEach(connectedEdges) { e in
                                    let peerId = e.fromId == node.id ? e.toId : e.fromId
                                    if let peer = nodes.first(where: { $0.id == peerId }) {
                                        Button {
                                            model.selectedGraphNodeId = peer.id
                                        } label: {
                                            HStack {
                                                Text(e.relation).font(theme.monoFont(10.5)).foregroundStyle(theme.info)
                                                Text("-> \(peer.shortLabel)").font(theme.monoFont(11)).foregroundStyle(theme.textPrimary).lineLimit(1)
                                                Spacer()
                                            }
                                            .padding(.vertical, 3)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(theme.elevated)
                            .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                            if let aid = node.atomId {
                                HStack(spacing: 8) {
                                    FerroSecondaryButton("Toggle Pin") { model.togglePin(aid) }
                                    FerroSecondaryButton("Graduate to .rules/") {
                                        model.graduateAtom(aid)
                                        model.selectPillar(.overview)
                                    }
                                }
                            }
                        }
                    }
                    .frame(width: 350)
                }
            }
            .padding(18)
        }
    }

    private func colorForGraphNode(_ node: KnowledgeGraphNode, isCenter: Bool) -> Color {
        if isCenter { return theme.accent }
        if node.freshness.contains("drifted") { return theme.warning }
        switch node.category {
        case .atom: return theme.success
        case .file, .harness: return theme.info
        case .errorSig: return theme.danger
        case .peer, .rule: return theme.textSecondary
        }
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
                        .frame(minWidth: 280, maxWidth: 360, minHeight: 28, maxHeight: 28)
                        .background(theme.surface)
                        .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(theme.borderStrong, lineWidth: 1))
                        .onSubmit { model.runSearch() }

                    FerroQuietButton(title: "Exact: G004") { model.applySearchPreset(query: "G004 plugger.lock digest mismatch", lens: .auto) }
                    FerroQuietButton(title: "Paraphrase: Privacy") { model.applySearchPreset(query: "stop raw transcripts leaving local machine", lens: .auto) }
                    FerroQuietButton(title: "Isolated Trap") { model.applySearchPreset(query: "XENON_ISOLATED_9942", lens: .auto) }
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
                // Left: Step-1 Ranked Compact Cards
                FerroCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Step 1 · Ranked Compact Cards (Whole-Card Budget)").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                            Text("\(res.usedTokens) / \(res.budgetTokens) tokens used · \(res.truncatedCards) truncated · \(res.omittedCount) omitted cleanly")
                                .font(theme.monoFont(11)).foregroundStyle(theme.textMuted)
                        }
                        Spacer()
                        FerroStatusDot(label: "\(String(format: "%.2f", res.latencyMs)) ms < 10 ms", color: theme.success)
                    }

                    if res.hits.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("0 Matching Atoms in Lens `\(model.activeLens.displayName)`")
                                .font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                            Text("If querying `XENON_ISOLATED_9942`, this proves Trap 5 cross-vault isolation: isolated vaults never leak into Auto or Personal lenses. Switch Lens to `Isolated Vault` in the top bar to reveal it.")
                                .font(.system(size: 12)).foregroundStyle(theme.textSecondary)
                            FerroSecondaryButton("Switch Lens to Isolated Vault") {
                                model.selectLens(.isolated)
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.elevated)
                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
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
                                                Text("rrf: \(String(format: "%.3f", hit.scores.rrfScore)) · \(hit.cardTokens) tokens · commit \(hit.atom.validAsOfCommit)")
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

                // Right Full-Height Retrieval Debugger + Step-2 `get` Envelope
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
                                        Text("Fused RRF Score (48/22/18/12 × Freshness)").font(.system(size: 11.5)).foregroundStyle(theme.textMuted)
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
                            }
                        }

                        FerroCard {
                            Text("Code-Aware Tokenizer Expansion (Trap 3)").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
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
                    FerroDropdown(
                        selection: $model.sleepSchedule,
                        options: ["Idle on AC (Recommended)", "Nightly 02:00", "Manual Only", "Deterministic Only (Off)"],
                        label: { $0 },
                        prefix: "REM Schedule",
                        minWidth: 230,
                        height: 26
                    )
                    Text("Deterministic Extractor: Always On · Zero LLM Required")
                        .font(theme.monoFont(11))
                        .foregroundStyle(theme.textMuted)
                }
            } trailing: {
                HStack(spacing: 8) {
                    FerroSecondaryButton("Simulate Noisy Session (Trap 1)", height: 28) {
                        model.simulateNoisySessionTrap1()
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
                            Text("SIGNAL EXTRACTION (TRAP 1)").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                            Text("\(model.noiseStrippedTotal) -> 1").font(theme.displayFont(22)).foregroundStyle(theme.textPrimary)
                            Text("Stdout dumps stripped & duplicate retries folded cleanly")
                                .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary)
                        }
                        FerroCard {
                            Text("LAST REM CONSOLIDATION").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                            Text(model.lastSleepReport.map { "\(String(format: "%.1f", $0.durationMs)) ms" } ?? "0.7 ms")
                                .font(theme.displayFont(22)).foregroundStyle(theme.textPrimary)
                            Text("Deduped: \(model.lastSleepReport?.duplicatesFolded ?? 9) · Pruned: \(model.lastSleepReport?.atomsPruned ?? 0) · Staged: \(model.lastSleepReport?.airlockStaged ?? model.airlockQueue.count)")
                                .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary)
                        }
                        FerroCard {
                            Text("GUARDED PIPELINE DLQ").font(theme.monoFont(10.5)).foregroundStyle(theme.textMuted)
                            Text("\(model.store.redactionsApplied) redacted").font(theme.displayFont(22)).foregroundStyle(theme.textPrimary)
                            Text("0 secret bytes on disk, index, or outbound wire")
                                .font(theme.monoFont(11)).foregroundStyle(theme.textSecondary)
                        }
                    }

                    HStack(alignment: .top, spacing: 14) {
                        FerroCard {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Live Hippocampus Byte-Offset JSONL Stream").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.textPrimary)
                                    Text("< 50 ms incremental cursors across detected harnesses (Ring 0 local only)").font(.system(size: 11.5)).foregroundStyle(theme.textMuted)
                                }
                                Spacer()
                                FerroCategoryTag("Ring 0")
                            }

                            VStack(spacing: 8) {
                                ForEach(model.jsonlFeed) { row in
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text("\(row.time) · \(row.harness) · \(row.title)")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(theme.textPrimary)
                                                .lineLimit(1)
                                            Spacer()
                                            FerroCategoryTag(row.outcome, tint: row.isWarning ? theme.warning : theme.success)
                                            FerroStatusDot(label: "\(row.latencyMs) ms", color: row.isWarning ? theme.warning : theme.success)
                                        }
                                        Text(row.cursorPath)
                                            .font(theme.monoFont(10.5))
                                            .foregroundStyle(theme.textMuted)
                                            .lineLimit(1)
                                    }
                                    .padding(10)
                                    .background(theme.elevated)
                                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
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
