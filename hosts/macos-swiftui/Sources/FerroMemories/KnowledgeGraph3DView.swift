import FerroMemoriesKit
import SwiftUI

// MARK: - Dynamic Live 3D Perspective Knowledge Graph Explorer (0..1,000+ Nodes, Native Metal Canvas)

private struct ProjectedNode: Identifiable {
    let id: String
    let node: KnowledgeGraphNode
    let screenPos: CGPoint
    let zDepth: Double
    let perspScale: Double
    let radius: CGFloat
}

struct KnowledgeGraph3DView: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    @State private var dragStartYaw: Double?
    @State private var dragStartPitch: Double?
    @State private var pinchStartZoom: Double?
    @State private var hoveredNodeId: String?

    var body: some View {
        let graph = model.buildKnowledgeGraph()
        let nodes = graph.nodes
        let edges = graph.edges
        let selected = nodes.first(where: { $0.id == model.selectedGraphNodeId }) ?? nodes.first
        let searchMatches = model.matchingGraphNodes(nodes: nodes)
        let matchIds = Set(searchMatches.map(\.id))
        let hasSearch = !model.graphSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        let effectiveDepth = model.graphBlastRadiusMode ? 2 : model.graphHopDepth
        let baseCenter = selected?.id ?? ""
        let neighborhoodIds: Set<String> = {
            if hasSearch && !matchIds.isEmpty {
                var union = matchIds
                for mid in matchIds {
                    union.formUnion(model.activatedNodeIds(center: mid, edges: edges, depth: max(1, effectiveDepth)))
                }
                return union
            }
            return model.activatedNodeIds(center: baseCenter, edges: edges, depth: effectiveDepth)
        }()

        let causalPath = model.shortestGraphPath(from: baseCenter, to: model.graphPathTargetId, edges: edges)
        let pathNodeIds = Set(causalPath)
        let pathEdgePairs: Set<String> = {
            guard causalPath.count >= 2 else { return [] }
            var s = Set<String>()
            for i in 0..<(causalPath.count - 1) {
                s.insert("\(causalPath[i])->\(causalPath[i + 1])")
                s.insert("\(causalPath[i + 1])->\(causalPath[i])")
            }
            return s
        }()

        let activeIds = neighborhoodIds.union(pathNodeIds)
        let connectedEdges = edges.filter { $0.fromId == selected?.id || $0.toId == selected?.id }
        let illuminatedTokenSum = nodes.filter { activeIds.contains($0.id) }.reduce(0) { $0 + $1.tokenCost }

        // Dynamic quick-trace chips derived purely from real live graph nodes
        let quickTraceChips: [(label: String, query: String)] = {
            var chips: [(String, String)] = []
            for n in nodes where n.category == .errorSig && chips.count < 2 {
                chips.append((n.shortLabel.replacingOccurrences(of: "Error: ", with: ""), n.title))
            }
            for n in nodes where n.category == .commit && chips.count < 4 {
                let tag = n.shortLabel.replacingOccurrences(of: "Commit: ", with: "")
                chips.append((tag, tag))
            }
            if nodes.contains(where: { $0.freshness.contains("drifted") || $0.freshness == "aged" }) {
                chips.append(("drifted", "drifted"))
            }
            if chips.isEmpty {
                for n in nodes where n.category == .atom && chips.count < 4 {
                    let word = n.title.split(separator: " ").first.map(String.init) ?? n.id
                    chips.append((word, word))
                }
            }
            return chips
        }()

        VStack(spacing: 0) {
            // Contextual 44pt Bar (Bar 2 of 2 max; single primary CTA)
            FerroSubbar {
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.textMuted)
                        TextField("Search nodes, files, errors…", text: $model.graphSearchQuery)
                            .textFieldStyle(.plain)
                            .font(theme.monoFont(11.5))
                            .foregroundStyle(theme.textPrimary)
                            .onSubmit {
                                if let top = searchMatches.first {
                                    withAnimation(.easeOut(duration: 0.35)) {
                                        model.focusCameraOnNode(top)
                                    }
                                }
                            }
                        if hasSearch {
                            Button {
                                model.graphSearchQuery = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(theme.textMuted)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 9)
                    .frame(width: 224, height: 28)
                    .background(theme.surface)
                    .overlay(RoundedRectangle(cornerRadius: theme.radiusSm).strokeBorder(hasSearch ? theme.accent : theme.borderStrong, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                    FerroDropdown(
                        selection: $model.graphTopology,
                        options: GraphTopologyMode.allCases,
                        label: { $0.rawValue },
                        prefix: "3D",
                        minWidth: 136,
                        height: 28
                    )

                    FerroDropdown(
                        selection: $model.graphFilter,
                        options: ["All", "Atoms", "Code & Git", "Drifted"],
                        label: { $0 },
                        prefix: "Show",
                        minWidth: 102,
                        height: 28
                    )

                    FerroSegmentedControl(
                        selection: $model.graphHopDepth,
                        options: [0, 1, 2],
                        label: { $0 == 0 ? "Focus" : "\($0)H" }
                    )
                    .fixedSize(horizontal: true, vertical: false)
                }
            } trailing: {
                HStack(spacing: 8) {
                    FerroSecondaryButton(model.graphBlastRadiusMode ? "Blast Radius: On" : "Blast Radius", highlighted: model.graphBlastRadiusMode, height: 28) {
                        model.graphBlastRadiusMode.toggle()
                    }
                    FerroPrimaryButton(title: "Copy Context Pack", disabled: nodes.isEmpty) {
                        model.exportIlluminatedContextPack(nodes: nodes, activeIds: activeIds, budget: 600)
                    }
                }
            }

            if nodes.isEmpty {
                // Intentional Anti-AI-Slop Empty-State Viewport (never a blank black frame)
                ZStack {
                    FerroDotGridCanvas(spacing: 24)
                    VStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .strokeBorder(theme.borderStrong, style: StrokeStyle(lineWidth: 1.2, dash: [5, 5]))
                                .frame(width: 84, height: 84)
                            Circle()
                                .strokeBorder(theme.accent.opacity(0.45), lineWidth: 1.2)
                                .frame(width: 52, height: 52)
                            Image(systemName: "point.3.connected.trianglepath.dotted")
                                .font(.system(size: 26, weight: .light))
                                .foregroundStyle(theme.accent)
                        }
                        Text("Knowledge Graph is Empty")
                            .font(theme.displayFont(19))
                            .foregroundStyle(theme.textPrimary)
                        Text("Sync local AI harness sessions or store your first typed memory atom to populate the 3D neural sphere, causal edges, and Git anchors.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(theme.textSecondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 460)
                        HStack(spacing: 10) {
                            FerroPrimaryButton(title: model.isSyncing ? "Syncing…" : "Sync Harness Sessions", disabled: model.isSyncing) {
                                model.syncHarnessesNow()
                            }
                            FerroSecondaryButton("+ Remember Atom", height: 28) {
                                model.selectPillar(.overview)
                                model.showRememberSheet = true
                            }
                        }
                        .padding(.top, 4)
                    }
                    .padding(32)
                    .background(theme.surface.opacity(0.94))
                    .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(18)
            } else {
                HStack(alignment: .top, spacing: 14) {
                    // Main Interactive 3D Viewport
                    VStack(spacing: 0) {
                        HStack(spacing: 6) {
                            if hasSearch && !searchMatches.isEmpty {
                                Text("Matches:")
                                    .font(theme.monoFont(10.5))
                                    .foregroundStyle(theme.accent)
                                ForEach(searchMatches.prefix(5)) { m in
                                    FerroQuietButton(title: m.shortLabel, highlighted: m.id == selected?.id) {
                                        withAnimation(.easeOut(duration: 0.3)) {
                                            model.focusCameraOnNode(m)
                                        }
                                    }
                                }
                            } else if !quickTraceChips.isEmpty {
                                Text("Quick Trace:")
                                    .font(theme.monoFont(10.5))
                                    .foregroundStyle(theme.textMuted)
                                ForEach(quickTraceChips.prefix(5), id: \.label) { chip in
                                    FerroQuietButton(title: chip.label, highlighted: model.graphSearchQuery.lowercased() == chip.query.lowercased()) {
                                        withAnimation(.easeOut(duration: 0.35)) {
                                            model.applyGraphSearch(chip.query, autoFocus: true)
                                        }
                                    }
                                }
                            }
                            Spacer()
                            if hasSearch {
                                FerroStatusDot(
                                    label: "\(searchMatches.count) match\(searchMatches.count == 1 ? "" : "es") · \(activeIds.count) connected",
                                    color: searchMatches.isEmpty ? theme.warning : theme.accent
                                )
                            } else {
                                Text("\(nodes.count) nodes · \(edges.count) edges · \(activeIds.count) illuminated (~\(min(600, illuminatedTokenSum)) tok)")
                                    .font(theme.monoFont(10.5))
                                    .foregroundStyle(theme.textMuted)
                            }
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(theme.surface)
                        .overlay(alignment: .bottom) { Rectangle().fill(theme.borderSubtle).frame(height: 1) }

                        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !model.graphAutoOrbit)) { timeline in
                            let liveYaw = model.graphAutoOrbit
                                ? model.graphYaw + timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60.0) * 0.22
                                : model.graphYaw
                            GeometryReader { geo in
                                let size = geo.size
                                let projected = projectAllNodes(nodes: nodes, in: size, yaw: liveYaw)
                                let projMap = Dictionary(uniqueKeysWithValues: projected.map { ($0.id, $0) })

                                ZStack {
                                    LinearGradient(
                                        colors: theme.isDark
                                            ? [theme.canvas, Color(ferroHex: "#0e131e"), theme.canvas]
                                            : [theme.surface, Color(ferroHex: "#eef2f8"), theme.surface],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                    FerroDotGridCanvas(spacing: 24)

                                    Canvas { ctx, canvasSize in
                                        drawTopologyGuides3D(ctx: &ctx, size: canvasSize, yaw: liveYaw, nodes: nodes)
                                        drawEdges3D(
                                            ctx: &ctx,
                                            edges: edges,
                                            projMap: projMap,
                                            activeIds: activeIds,
                                            pathEdgePairs: pathEdgePairs,
                                            highDensityLOD: nodes.count > 180
                                        )
                                        drawSpheres3D(
                                            ctx: &ctx,
                                            projected: projected,
                                            selectedId: selected?.id,
                                            hoveredId: hoveredNodeId,
                                            matchIds: matchIds,
                                            activeIds: activeIds,
                                            pathNodeIds: pathNodeIds,
                                            yaw: liveYaw
                                        )
                                        drawDeCollidedLabels3D(
                                            ctx: &ctx,
                                            canvasSize: canvasSize,
                                            projected: projected,
                                            edges: edges,
                                            projMap: projMap,
                                            selectedId: selected?.id,
                                            hoveredId: hoveredNodeId,
                                            matchIds: matchIds,
                                            activeIds: activeIds,
                                            pathNodeIds: pathNodeIds,
                                            pathEdgePairs: pathEdgePairs,
                                            hasSearch: hasSearch,
                                            highDensityLOD: nodes.count > 180
                                        )
                                        drawOrientationTriad3D(ctx: &ctx, size: canvasSize, yaw: liveYaw)
                                    }
                                    .contentShape(Rectangle())
                                    .gesture(
                                        DragGesture(minimumDistance: 3)
                                            .onChanged { value in
                                                if model.graphAutoOrbit { model.graphAutoOrbit = false }
                                                if dragStartYaw == nil {
                                                    dragStartYaw = model.graphYaw
                                                    dragStartPitch = model.graphPitch
                                                }
                                                let baseYaw = dragStartYaw ?? model.graphYaw
                                                let basePitch = dragStartPitch ?? model.graphPitch
                                                model.graphYaw = baseYaw + Double(value.translation.width) * 0.0085
                                                model.graphPitch = max(-1.15, min(1.15, basePitch + Double(value.translation.height) * 0.0075))
                                            }
                                            .onEnded { _ in
                                                dragStartYaw = nil
                                                dragStartPitch = nil
                                            }
                                    )
                                    .simultaneousGesture(
                                        MagnifyGesture()
                                            .onChanged { val in
                                                if pinchStartZoom == nil { pinchStartZoom = model.graphZoom }
                                                let base = pinchStartZoom ?? model.graphZoom
                                                model.graphZoom = max(0.70, min(1.45, base * Double(val.magnification)))
                                            }
                                            .onEnded { _ in pinchStartZoom = nil }
                                    )
                                    .onTapGesture { location in
                                        for p in projected.reversed() {
                                            let dx = location.x - p.screenPos.x
                                            let dy = location.y - p.screenPos.y
                                            let hitRadius = max(22, p.radius + 10)
                                            if dx * dx + dy * dy <= hitRadius * hitRadius {
                                                withAnimation(.easeOut(duration: 0.28)) {
                                                    model.focusCameraOnNode(p.node)
                                                }
                                                return
                                            }
                                        }
                                    }
                                    .onContinuousHover { phase in
                                        switch phase {
                                        case .active(let loc):
                                            var found: String? = nil
                                            for p in projected.reversed() {
                                                let dx = loc.x - p.screenPos.x
                                                let dy = loc.y - p.screenPos.y
                                                let hitRadius = max(20, p.radius + 8)
                                                if dx * dx + dy * dy <= hitRadius * hitRadius {
                                                    found = p.id
                                                    break
                                                }
                                            }
                                            hoveredNodeId = found
                                        case .ended:
                                            hoveredNodeId = nil
                                        }
                                    }
                                }
                            }
                        }

                        // Docked Legend + Camera Controls
                        HStack(spacing: 12) {
                            FerroStatusDot(label: "Selected / Path", color: theme.accent)
                            FerroStatusDot(label: "Neocortex Atom", color: theme.success)
                            FerroStatusDot(label: "File / Commit", color: theme.info)
                            FerroStatusDot(label: "ErrorSig", color: theme.danger)
                            FerroStatusDot(label: "Drifted / Aged", color: theme.warning)
                            Spacer()
                            Text("Drag to Orbit · Pinch Zoom · Yaw \(Int(model.graphYaw * 57.3))° · Pitch \(Int(model.graphPitch * 57.3))°")
                                .font(theme.monoFont(10))
                                .foregroundStyle(theme.textMuted)
                            FerroQuietButton(title: model.graphAutoOrbit ? "Orbit: On" : "Orbit", highlighted: model.graphAutoOrbit) {
                                model.graphAutoOrbit.toggle()
                            }
                            FerroQuietButton(title: "−") { model.graphZoom = max(0.70, model.graphZoom - 0.12) }
                            Text("\(Int(model.graphZoom * 100))%").font(theme.monoFont(10.5)).foregroundStyle(theme.textSecondary)
                            FerroQuietButton(title: "+") { model.graphZoom = min(1.45, model.graphZoom + 0.12) }
                            FerroQuietButton(title: "Reset 3D") {
                                withAnimation(.easeOut(duration: 0.3)) {
                                    model.resetCameraForTopology(model.graphTopology)
                                    model.graphPathTargetId = ""
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(theme.surface)
                        .overlay(alignment: .top) { Rectangle().fill(theme.borderSubtle).frame(height: 1) }
                    }
                    .overlay(RoundedRectangle(cornerRadius: theme.radiusMd).strokeBorder(theme.borderSubtle, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusMd))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    // Right Inspector
                    if let node = selected {
                        ScrollView {
                            VStack(spacing: 12) {
                                FerroCard {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            FerroCategoryTag(node.atomKind?.rawValue ?? node.category.rawValue)
                                            FerroStatusDot(label: node.freshness, color: node.freshness == "fresh" ? theme.success : theme.warning)
                                        }
                                        Text(node.title)
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(theme.textPrimary)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .padding(.top, 2)
                                        Text(node.subtitle)
                                            .font(theme.monoFont(10.5))
                                            .foregroundStyle(theme.textMuted)
                                    }

                                    Text(node.body)
                                        .font(.system(size: 12))
                                        .foregroundStyle(theme.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)

                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("SYNAPTIC WEIGHT & AGENT COST").font(theme.monoFont(10)).foregroundStyle(theme.textMuted)
                                        FerroScoreBar(label: "Hebbian Wt", value: node.weight, valueText: String(format: "%.2f", node.weight), color: theme.accent)
                                        Text("vault:\(node.vaultId) · Ring \(node.ring) · ~\(node.tokenCost) tok card")
                                            .font(theme.monoFont(10.5)).foregroundStyle(theme.textSecondary)
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(theme.elevated)
                                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                                    // Shortest Causal Path Finder (BFS)
                                    if nodes.count > 1 {
                                        VStack(alignment: .leading, spacing: 6) {
                                            Text("CAUSAL PATH TRACER (BFS SHORTEST PATH)").font(theme.monoFont(10)).foregroundStyle(theme.textMuted)
                                            let targetOptions = [""] + nodes.filter { $0.id != node.id }.map(\.id)
                                            FerroDropdown(
                                                selection: $model.graphPathTargetId,
                                                options: targetOptions,
                                                label: { tid in
                                                    if tid.isEmpty { return "Select target node…" }
                                                    return nodes.first(where: { $0.id == tid })?.shortLabel ?? tid
                                                },
                                                height: 28,
                                                fullWidth: true
                                            )
                                            if !causalPath.isEmpty {
                                                let chain = causalPath.compactMap { id in nodes.first(where: { $0.id == id })?.shortLabel }.joined(separator: " -> ")
                                                Text("\(causalPath.count - 1) hops: \(chain)")
                                                    .font(theme.monoFont(10.5))
                                                    .foregroundStyle(theme.accent)
                                                    .fixedSize(horizontal: false, vertical: true)
                                            } else if !model.graphPathTargetId.isEmpty {
                                                Text("No path — isolated compartment boundary (0 cross-vault edges).")
                                                    .font(theme.monoFont(10.5))
                                                    .foregroundStyle(theme.warning)
                                            }
                                        }
                                        .padding(10)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(theme.elevated)
                                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))
                                    }

                                    // Connected Neighborhood
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text("CONNECTED ENTITIES (\(connectedEdges.count))").font(theme.monoFont(10)).foregroundStyle(theme.textMuted)
                                        if connectedEdges.isEmpty {
                                            Text("No linked edges yet.")
                                                .font(theme.monoFont(10.5))
                                                .foregroundStyle(theme.textMuted)
                                        } else {
                                            ForEach(connectedEdges.prefix(20)) { e in
                                                let peerId = e.fromId == node.id ? e.toId : e.fromId
                                                if let peer = nodes.first(where: { $0.id == peerId }) {
                                                    Button {
                                                        withAnimation(.easeOut(duration: 0.3)) {
                                                            model.focusCameraOnNode(peer)
                                                        }
                                                    } label: {
                                                        HStack(spacing: 6) {
                                                            Text(e.relation)
                                                                .font(theme.monoFont(10))
                                                                .foregroundStyle(e.relation == "supersedes" ? theme.warning : theme.info)
                                                            Text("-> \(peer.shortLabel)")
                                                                .font(theme.monoFont(11))
                                                                .foregroundStyle(theme.textPrimary)
                                                                .lineLimit(1)
                                                            Spacer()
                                                            Text("Fly")
                                                                .font(theme.monoFont(9.5))
                                                                .foregroundStyle(theme.textMuted)
                                                        }
                                                        .padding(.vertical, 3)
                                                        .contentShape(Rectangle())
                                                    }
                                                    .buttonStyle(.plain)
                                                }
                                            }
                                        }
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(theme.elevated)
                                    .clipShape(RoundedRectangle(cornerRadius: theme.radiusSm))

                                    if !model.graphContextPackNotice.isEmpty {
                                        Text(model.graphContextPackNotice)
                                            .font(theme.monoFont(10.5))
                                            .foregroundStyle(theme.success)
                                    }

                                    // Inspector Actions (Pin / Edit / Supersede / Forget / Open File / Graduate)
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack(spacing: 6) {
                                            if let aid = node.atomId, let atom = model.store.getAtom(id: aid) {
                                                FerroSecondaryButton(atom.pinned ? "Unpin" : "Pin", height: 26) { model.togglePin(aid) }
                                                FerroSecondaryButton("Edit", height: 26) {
                                                    model.beginEditAtom(atom)
                                                    model.selectedOverviewAtomId = aid
                                                    model.selectPillar(.overview)
                                                }
                                                FerroSecondaryButton("Supersede", height: 26) {
                                                    model.beginSupersedeAtom(atom)
                                                    model.selectedOverviewAtomId = aid
                                                    model.selectPillar(.overview)
                                                }
                                            }
                                            if let path = node.filePath, !path.isEmpty {
                                                FerroSecondaryButton("Open File", height: 26) {
                                                    model.openCitedFile(path)
                                                }
                                            }
                                        }
                                        HStack(spacing: 6) {
                                            if let aid = node.atomId {
                                                FerroSecondaryButton("Graduate .rules/", height: 26) {
                                                    model.graduateAtom(aid)
                                                    model.selectPillar(.overview)
                                                }
                                                FerroQuietButton(title: "Forget") {
                                                    model.pendingForgetAtomId = aid
                                                    model.selectPillar(.overview)
                                                }
                                            }
                                            FerroQuietButton(title: "Debug in Search") {
                                                model.applySearchPreset(query: node.title)
                                                model.selectPillar(.search)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .frame(width: 365)
                    }
                }
                .padding(18)
            }
        }
        .onChange(of: model.graphTopology) { _, newTopology in
            withAnimation(.easeOut(duration: 0.35)) {
                model.resetCameraForTopology(newTopology)
            }
        }
    }

    // MARK: - True 3D Perspective Camera Math

    private func projectPoint(_ v: Vec3D, size: CGSize, yaw: Double) -> (point: CGPoint, zRot: Double, scale: Double) {
        let cy = cos(yaw)
        let sy = sin(yaw)
        let cp = cos(model.graphPitch)
        let sp = sin(model.graphPitch)

        let x1 = v.x * cy - v.z * sy
        let z1 = v.x * sy + v.z * cy

        let y2 = v.y * cp - z1 * sp
        let z2 = v.y * sp + z1 * cp

        let fov = 3.15
        let depth = max(0.85, fov - z2)
        let persp = (fov / depth) * model.graphZoom
        let unit = min(size.width, size.height) * 0.42
        let sx = size.width * 0.5 + CGFloat(x1 * persp) * unit
        let syScreen = size.height * 0.48 + CGFloat(y2 * persp) * unit
        return (CGPoint(x: sx, y: syScreen), z2, persp)
    }

    private func projectAllNodes(nodes: [KnowledgeGraphNode], in size: CGSize, yaw: Double) -> [ProjectedNode] {
        let densityScale: CGFloat = nodes.count > 250 ? 0.62 : (nodes.count > 80 ? 0.80 : 1.0)
        return nodes.map { node in
            let p3 = model.positionForNode(node, topology: model.graphTopology)
            let proj = projectPoint(p3, size: size, yaw: yaw)
            let baseR: CGFloat = node.id == model.selectedGraphNodeId ? 17.5 : (node.category == .atom ? 12.0 * densityScale : 9.5 * densityScale)
            let r = max(4.0, baseR * CGFloat(proj.scale))
            return ProjectedNode(id: node.id, node: node, screenPos: proj.point, zDepth: proj.zRot, perspScale: proj.scale, radius: r)
        }
        .sorted { $0.zDepth < $1.zDepth }
    }

    // MARK: - 3D Topology Architectural Guides

    private func drawTopologyGuides3D(ctx: inout GraphicsContext, size: CGSize, yaw: Double, nodes: [KnowledgeGraphNode]) {
        let guideColor = theme.isDark ? theme.borderStrong.opacity(0.42) : theme.borderStrong.opacity(0.50)
        let accentGuide = theme.accent.opacity(theme.isDark ? 0.40 : 0.32)

        switch model.graphTopology {
        case .neuralSphere:
            let radii: [(Double, Color)] = [(0.92, guideColor), (0.60, guideColor.opacity(0.85)), (0.34, accentGuide)]
            for (rad, col) in radii {
                var eq = Path()
                var mer1 = Path()
                var mer2 = Path()
                let steps = 54
                for i in 0...steps {
                    let a = Double(i) * (2.0 * .pi / Double(steps))
                    let pEq = projectPoint(Vec3D(x: cos(a) * rad, y: 0, z: sin(a) * rad), size: size, yaw: yaw).point
                    let pM1 = projectPoint(Vec3D(x: cos(a) * rad, y: sin(a) * rad, z: 0), size: size, yaw: yaw).point
                    let pM2 = projectPoint(Vec3D(x: 0, y: sin(a) * rad, z: cos(a) * rad), size: size, yaw: yaw).point
                    if i == 0 {
                        eq.move(to: pEq); mer1.move(to: pM1); mer2.move(to: pM2)
                    } else {
                        eq.addLine(to: pEq); mer1.addLine(to: pM1); mer2.addLine(to: pM2)
                    }
                }
                ctx.stroke(eq, with: .color(col), style: StrokeStyle(lineWidth: 1.05, dash: [4, 5]))
                if rad > 0.7 {
                    ctx.stroke(mer1, with: .color(col.opacity(0.58)), style: StrokeStyle(lineWidth: 0.85, dash: [3, 6]))
                    ctx.stroke(mer2, with: .color(col.opacity(0.58)), style: StrokeStyle(lineWidth: 0.85, dash: [3, 6]))
                }
            }

        case .fourStrata:
            let planes: [(Double, String)] = [
                (-0.58, "STRATUM 1 · WORKING MEMORY & PINNED"),
                (-0.18, "STRATUM 3 · NEOCORTEX GRAPH"),
                (0.22, "CODE, ERRORS & GIT ANCHORS"),
                (0.58, "HIPPOCAMPUS · HARNESSES · PEERS"),
            ]
            for (yPlane, label) in planes {
                let c1 = projectPoint(Vec3D(x: -0.95, y: yPlane, z: -0.70), size: size, yaw: yaw).point
                let c2 = projectPoint(Vec3D(x: 0.95, y: yPlane, z: -0.70), size: size, yaw: yaw).point
                let c3 = projectPoint(Vec3D(x: 0.95, y: yPlane, z: 0.70), size: size, yaw: yaw).point
                let c4 = projectPoint(Vec3D(x: -0.95, y: yPlane, z: 0.70), size: size, yaw: yaw).point
                var quad = Path()
                quad.move(to: c1); quad.addLine(to: c2); quad.addLine(to: c3); quad.addLine(to: c4); quad.closeSubpath()
                ctx.fill(quad, with: .color(theme.elevated.opacity(theme.isDark ? 0.24 : 0.36)))
                ctx.stroke(quad, with: .color(guideColor), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                ctx.draw(Text(label).font(theme.monoFont(9.5)).foregroundStyle(theme.textMuted), at: CGPoint(x: c4.x + 102, y: c4.y - 6))
            }

        case .gitTimeline:
            let pStart = projectPoint(Vec3D(x: -0.96, y: 0, z: 0), size: size, yaw: yaw).point
            let pEnd = projectPoint(Vec3D(x: 0.96, y: 0, z: 0), size: size, yaw: yaw).point
            var spine = Path()
            spine.move(to: pStart); spine.addLine(to: pEnd)
            ctx.stroke(spine, with: .color(theme.info.opacity(0.75)), style: StrokeStyle(lineWidth: 2))

            let commitNodes = nodes.filter { $0.category == .commit }.prefix(6)
            for cn in commitNodes {
                let tag = cn.shortLabel.replacingOccurrences(of: "Commit: ", with: "")
                let top = projectPoint(Vec3D(x: cn.commitOrder * 0.90, y: -0.10, z: 0), size: size, yaw: yaw).point
                let bot = projectPoint(Vec3D(x: cn.commitOrder * 0.90, y: 0.10, z: 0), size: size, yaw: yaw).point
                var tPath = Path()
                tPath.move(to: top); tPath.addLine(to: bot)
                ctx.stroke(tPath, with: .color(theme.info.opacity(0.65)), lineWidth: 1.5)
                ctx.draw(Text(tag).font(theme.monoFont(9)).foregroundStyle(theme.info.opacity(0.88)), at: CGPoint(x: bot.x, y: bot.y + 11))
            }
            ctx.draw(Text("<- OLDER ANCHORS").font(theme.monoFont(9)).foregroundStyle(theme.textMuted), at: CGPoint(x: pStart.x + 54, y: pStart.y - 14))
            ctx.draw(Text("LATEST ANCHORS ->").font(theme.monoFont(9)).foregroundStyle(theme.info), at: CGPoint(x: pEnd.x - 54, y: pEnd.y - 14))

        case .vaultIslands:
            let islands: [(Vec3D, Double, Color, String)] = [
                (Vec3D(x: -0.52, y: 0.62, z: 0.0), 0.44, theme.info, "WORK / TEAM VAULTS"),
                (Vec3D(x: 0.06, y: -0.26, z: 0.0), 0.28, theme.success, "VAULT: PERSONAL (RING 1)"),
                (Vec3D(x: 0.80, y: 0.46, z: 0.0), 0.24, theme.danger, "ISOLATED (RING 0)"),
            ]
            for (center, rad, col, title) in islands {
                var ring = Path()
                for i in 0...36 {
                    let a = Double(i) * (2.0 * .pi / 36.0)
                    let pt = projectPoint(Vec3D(x: center.x + cos(a) * rad, y: center.y, z: center.z + sin(a) * rad), size: size, yaw: yaw).point
                    if i == 0 { ring.move(to: pt) } else { ring.addLine(to: pt) }
                }
                ctx.fill(ring, with: .color(col.opacity(theme.isDark ? 0.06 : 0.07)))
                ctx.stroke(ring, with: .color(col.opacity(0.45)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                let lblPt = projectPoint(Vec3D(x: center.x, y: center.y + 0.09, z: center.z + rad * 0.7), size: size, yaw: yaw).point
                ctx.draw(Text(title).font(theme.monoFont(9)).foregroundStyle(col.opacity(0.88)), at: CGPoint(x: lblPt.x, y: lblPt.y + 10))
            }

            let xWall = 0.48
            let w1 = projectPoint(Vec3D(x: xWall, y: -0.78, z: -0.72), size: size, yaw: yaw).point
            let w2 = projectPoint(Vec3D(x: xWall, y: -0.78, z: 0.72), size: size, yaw: yaw).point
            let w3 = projectPoint(Vec3D(x: xWall, y: 0.78, z: 0.72), size: size, yaw: yaw).point
            let w4 = projectPoint(Vec3D(x: xWall, y: 0.78, z: -0.72), size: size, yaw: yaw).point
            var wall = Path()
            wall.move(to: w1); wall.addLine(to: w2); wall.addLine(to: w3); wall.addLine(to: w4); wall.closeSubpath()
            ctx.fill(wall, with: .color(theme.danger.opacity(0.09)))
            ctx.stroke(wall, with: .color(theme.danger.opacity(0.75)), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            ctx.draw(Text("ISOLATION FIREWALL (0 EDGES)").font(theme.monoFont(9.5)).foregroundStyle(theme.danger), at: CGPoint(x: (w1.x + w2.x) * 0.5, y: min(w1.y, w2.y) - 10))
        }
    }

    // MARK: - 3D Curved Synaptic Filaments (with LOD Culling for Large Graphs)

    private func drawEdges3D(
        ctx: inout GraphicsContext,
        edges: [KnowledgeGraphEdge],
        projMap: [String: ProjectedNode],
        activeIds: Set<String>,
        pathEdgePairs: Set<String>,
        highDensityLOD: Bool
    ) {
        for edge in edges {
            guard let a = projMap[edge.fromId], let b = projMap[edge.toId] else { continue }
            let isPathEdge = pathEdgePairs.contains("\(edge.fromId)->\(edge.toId)")
            let isActive = isPathEdge || (activeIds.contains(edge.fromId) && activeIds.contains(edge.toId))
            if highDensityLOD && !isActive { continue }

            let avgDepth = (a.zDepth + b.zDepth) * 0.5
            let depthAlpha = max(0.22, min(1.0, 0.58 + avgDepth * 0.42))

            let baseColor: Color = isPathEdge
                ? theme.accent
                : (edge.relation == "supersedes" || edge.relation == "drifted_on"
                    ? theme.warning
                    : (edge.relation == "corroborates" || edge.relation == "corroborated_by"
                        ? theme.success
                        : (isActive ? theme.accent : theme.borderStrong)))

            let mid = CGPoint(x: (a.screenPos.x + b.screenPos.x) * 0.5, y: (a.screenPos.y + b.screenPos.y) * 0.5)
            let dx = b.screenPos.x - a.screenPos.x
            let dy = b.screenPos.y - a.screenPos.y
            let ctrl = CGPoint(x: mid.x - dy * 0.09, y: mid.y + dx * 0.09)

            var curve = Path()
            curve.move(to: a.screenPos)
            curve.addQuadCurve(to: b.screenPos, control: ctrl)

            let strokeWidth: CGFloat = isPathEdge ? 3.0 : (isActive ? 1.85 : 1.0)
            let alpha = isPathEdge ? 1.0 : (isActive ? 0.85 * depthAlpha : (theme.isDark ? 0.24 : 0.30) * depthAlpha)

            ctx.stroke(
                curve,
                with: .color(baseColor.opacity(alpha)),
                style: StrokeStyle(lineWidth: strokeWidth, dash: (edge.relation == "supersedes" || edge.relation == "drifted_on") ? [5, 4] : [])
            )
        }
    }

    // MARK: - Depth-Sorted Shaded 3D Spheres + Tilted Selection Orbit Ring

    private func drawSpheres3D(
        ctx: inout GraphicsContext,
        projected: [ProjectedNode],
        selectedId: String?,
        hoveredId: String?,
        matchIds: Set<String>,
        activeIds: Set<String>,
        pathNodeIds: Set<String>,
        yaw: Double
    ) {
        for p in projected {
            let isSelected = p.id == selectedId
            let isHovered = p.id == hoveredId
            let isMatch = matchIds.contains(p.id)
            let isPath = pathNodeIds.contains(p.id)
            let isLit = activeIds.contains(p.id)
            let baseColor = colorForNode(p.node, isSelected: isSelected || isPath || isMatch)

            let depthFactor = max(0.42, min(1.0, 0.70 + p.zDepth * 0.38))
            let opacity = (isSelected || isMatch || isPath) ? 1.0 : (isLit ? 0.96 * depthFactor : (theme.isDark ? 0.32 : 0.42) * depthFactor)

            let r = p.radius * (isHovered ? 1.12 : 1.0)
            let c = p.screenPos

            if isSelected || isMatch || isPath {
                let haloR = r * (isSelected ? 2.35 : 1.85)
                let haloRect = CGRect(x: c.x - haloR, y: c.y - haloR, width: haloR * 2, height: haloR * 2)
                ctx.fill(
                    Path(ellipseIn: haloRect),
                    with: .radialGradient(
                        Gradient(colors: [baseColor.opacity(theme.isDark ? 0.38 : 0.22), baseColor.opacity(0.0)]),
                        center: c,
                        startRadius: r * 0.5,
                        endRadius: haloR
                    )
                )
                if isSelected {
                    let ringRx = r * 1.55
                    let ringRy = r * 0.62
                    var orbitRing = Path()
                    let rot = CGFloat(yaw * 0.35 - 0.32)
                    for i in 0...36 {
                        let a = CGFloat(i) * (2.0 * .pi / 36.0)
                        let lx = cos(a) * ringRx
                        let ly = sin(a) * ringRy
                        let rx = c.x + lx * cos(rot) - ly * sin(rot)
                        let ry = c.y + lx * sin(rot) + ly * cos(rot)
                        if i == 0 { orbitRing.move(to: CGPoint(x: rx, y: ry)) } else { orbitRing.addLine(to: CGPoint(x: rx, y: ry)) }
                    }
                    ctx.stroke(orbitRing, with: .color(theme.accent.opacity(0.75)), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                }
            }

            let sphereRect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
            let specCenter = CGPoint(x: c.x - r * 0.32, y: c.y - r * 0.32)
            ctx.fill(
                Path(ellipseIn: sphereRect),
                with: .radialGradient(
                    Gradient(colors: [
                        Color.white.opacity((theme.isDark ? 0.85 : 0.95) * opacity),
                        baseColor.opacity(0.95 * opacity),
                        baseColor.opacity(0.48 * opacity),
                    ]),
                    center: specCenter,
                    startRadius: 0.5,
                    endRadius: r * 1.15
                )
            )
            ctx.stroke(
                Path(ellipseIn: sphereRect),
                with: .color(baseColor.opacity(opacity)),
                lineWidth: isSelected ? 2.2 : 1.2
            )
        }
    }

    // MARK: - Priority-Ordered Screen-Space Label De-Collision Pass

    private func drawDeCollidedLabels3D(
        ctx: inout GraphicsContext,
        canvasSize: CGSize,
        projected: [ProjectedNode],
        edges: [KnowledgeGraphEdge],
        projMap: [String: ProjectedNode],
        selectedId: String?,
        hoveredId: String?,
        matchIds: Set<String>,
        activeIds: Set<String>,
        pathNodeIds: Set<String>,
        pathEdgePairs: Set<String>,
        hasSearch: Bool,
        highDensityLOD: Bool
    ) {
        var placedRects: [CGRect] = []
        let pad: CGFloat = 4.0
        let bounds = CGRect(x: 10, y: 10, width: max(40, canvasSize.width - 20), height: max(40, canvasSize.height - 20))

        let prioritized: [(p: ProjectedNode, priority: Double, mustShow: Bool)] = projected.compactMap { p in
            let isSelected = p.id == selectedId
            let isHovered = p.id == hoveredId
            let isMatch = matchIds.contains(p.id)
            let isPath = pathNodeIds.contains(p.id)
            let isLit = activeIds.contains(p.id)
            let wantLabel: Bool
            if highDensityLOD {
                wantLabel = isSelected || isHovered || isMatch || isPath
            } else {
                wantLabel = isSelected || isHovered || isMatch || isPath || isLit || (!hasSearch && p.zDepth > 0.18)
            }
            guard wantLabel else { return nil }
            let pri: Double
            if isSelected { pri = 1000 }
            else if isHovered { pri = 950 }
            else if isMatch { pri = 900 + p.zDepth * 10 }
            else if isPath { pri = 850 + p.zDepth * 10 }
            else if isLit { pri = 500 + p.zDepth * 40 }
            else { pri = 100 + p.zDepth * 40 }
            return (p, pri, isSelected || isHovered || isMatch || isPath)
        }
        .sorted { $0.priority > $1.priority }

        for item in prioritized.prefix(highDensityLOD ? 24 : 60) {
            let p = item.p
            let isSelected = p.id == selectedId
            let isMatch = matchIds.contains(p.id)
            let isPath = pathNodeIds.contains(p.id)
            let isLit = activeIds.contains(p.id)
            let labelText = p.node.shortLabel
            let pillW = CGFloat(labelText.count) * 6.35 + 14
            let pillH: CGFloat = 18
            let c = p.screenPos
            let r = p.radius

            let candidates: [CGRect] = [
                CGRect(x: c.x - pillW * 0.5, y: c.y + r + 4, width: pillW, height: pillH),
                CGRect(x: c.x - pillW * 0.5, y: c.y - r - pillH - 4, width: pillW, height: pillH),
                CGRect(x: c.x + r + 6, y: c.y - pillH * 0.5, width: pillW, height: pillH),
                CGRect(x: c.x - r - pillW - 6, y: c.y - pillH * 0.5, width: pillW, height: pillH),
            ]

            var chosen: CGRect? = nil
            for cand in candidates {
                guard bounds.contains(cand) else { continue }
                let expanded = cand.insetBy(dx: -pad, dy: -pad)
                if !placedRects.contains(where: { $0.intersects(expanded) }) {
                    chosen = cand
                    break
                }
            }

            if chosen == nil && item.mustShow {
                let fallback = candidates[0]
                let clampedX = max(bounds.minX, min(bounds.maxX - pillW, fallback.minX))
                let clampedY = max(bounds.minY, min(bounds.maxY - pillH, fallback.minY))
                chosen = CGRect(x: clampedX, y: clampedY, width: pillW, height: pillH)
            }

            guard let rect = chosen else { continue }
            placedRects.append(rect)

            let depthFactor = max(0.55, min(1.0, 0.76 + p.zDepth * 0.30))
            let opacity = (isSelected || isMatch || isPath) ? 1.0 : (isLit ? 0.96 * depthFactor : 0.65 * depthFactor)

            ctx.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(theme.canvas.opacity(0.92 * opacity)))
            ctx.stroke(
                Path(roundedRect: rect, cornerRadius: 4),
                with: .color((isSelected || isMatch || isPath) ? theme.accent : theme.borderSubtle.opacity(opacity)),
                lineWidth: (isSelected || isMatch) ? 1.25 : 0.8
            )
            ctx.draw(
                Text(labelText)
                    .font(theme.monoFont(isSelected ? 10.5 : 10))
                    .foregroundStyle((isSelected || isLit || isMatch) ? theme.textPrimary.opacity(opacity) : theme.textMuted.opacity(opacity)),
                at: CGPoint(x: rect.midX, y: rect.midY)
            )
        }

        let suppressDenseEdgeLabels = highDensityLOD || edges.count > 30
        var placedEdgePills = 0
        for edge in edges {
            guard placedEdgePills < 6 else { break }
            guard let a = projMap[edge.fromId], let b = projMap[edge.toId] else { continue }
            let isPathEdge = pathEdgePairs.contains("\(edge.fromId)->\(edge.toId)")
            if suppressDenseEdgeLabels && !isPathEdge { continue }
            let isActive = isPathEdge || (activeIds.contains(edge.fromId) && activeIds.contains(edge.toId))
            guard isActive && (isPathEdge || a.id == selectedId || b.id == selectedId) else { continue }

            let dx = b.screenPos.x - a.screenPos.x
            let dy = b.screenPos.y - a.screenPos.y
            let dist = hypot(dx, dy)
            guard dist >= 68 else { continue }

            let mid = CGPoint(x: (a.screenPos.x + b.screenPos.x) * 0.5, y: (a.screenPos.y + b.screenPos.y) * 0.5)
            let ctrl = CGPoint(x: mid.x - dy * 0.09, y: mid.y + dx * 0.09)
            let ptMid = CGPoint(
                x: 0.25 * a.screenPos.x + 0.5 * ctrl.x + 0.25 * b.screenPos.x,
                y: 0.25 * a.screenPos.y + 0.5 * ctrl.y + 0.25 * b.screenPos.y
            )
            let lblW = CGFloat(edge.relation.count) * 5.8 + 12
            let pillRect = CGRect(x: ptMid.x - lblW * 0.5, y: ptMid.y - 7.5, width: lblW, height: 15)
            let expanded = pillRect.insetBy(dx: -3, dy: -3)
            guard bounds.contains(pillRect), !placedRects.contains(where: { $0.intersects(expanded) }) else { continue }
            placedRects.append(pillRect)
            placedEdgePills += 1

            ctx.fill(Path(roundedRect: pillRect, cornerRadius: 3), with: .color(theme.canvas.opacity(0.92)))
            ctx.stroke(Path(roundedRect: pillRect, cornerRadius: 3), with: .color(isPathEdge ? theme.accent : theme.borderSubtle), lineWidth: 0.75)
            ctx.draw(
                Text(edge.relation).font(theme.monoFont(8.8)).foregroundStyle(isPathEdge ? theme.accent : theme.textSecondary),
                at: CGPoint(x: pillRect.midX, y: pillRect.midY)
            )
        }
    }

    // MARK: - Live Rotating 3D CAD Orientation Triad (Bottom-Left)

    private func drawOrientationTriad3D(ctx: inout GraphicsContext, size: CGSize, yaw: Double) {
        let origin = CGPoint(x: 42, y: size.height - 38)
        let cy = cos(yaw)
        let sy = sin(yaw)
        let cp = cos(model.graphPitch)
        let sp = sin(model.graphPitch)
        let len: CGFloat = 20

        let axes: [(Vec3D, String, Color)] = [
            (Vec3D(x: 1, y: 0, z: 0), "X", theme.accent),
            (Vec3D(x: 0, y: -1, z: 0), "Y", theme.success),
            (Vec3D(x: 0, y: 0, z: 1), "Z", theme.info),
        ]

        let gimbalRect = CGRect(x: origin.x - 24, y: origin.y - 24, width: 48, height: 48)
        ctx.fill(Path(ellipseIn: gimbalRect), with: .color(theme.surface.opacity(theme.isDark ? 0.55 : 0.72)))
        ctx.stroke(Path(ellipseIn: gimbalRect), with: .color(theme.borderSubtle), lineWidth: 0.8)

        for (v, name, color) in axes {
            let x1 = v.x * cy - v.z * sy
            let z1 = v.x * sy + v.z * cy
            let y2 = v.y * cp - z1 * sp
            let tip = CGPoint(x: origin.x + CGFloat(x1) * len, y: origin.y + CGFloat(y2) * len)
            var seg = Path()
            seg.move(to: origin)
            seg.addLine(to: tip)
            ctx.stroke(seg, with: .color(color.opacity(0.90)), lineWidth: 1.4)
            let lblPos = CGPoint(x: origin.x + CGFloat(x1) * (len + 7), y: origin.y + CGFloat(y2) * (len + 7))
            ctx.draw(Text(name).font(theme.monoFont(8.5)).foregroundStyle(color), at: lblPos)
        }
    }

    private func colorForNode(_ node: KnowledgeGraphNode, isSelected: Bool) -> Color {
        if isSelected { return theme.accent }
        if node.freshness.contains("drifted") || node.freshness == "aged" || node.freshness == "orphaned" { return theme.warning }
        switch node.category {
        case .atom: return theme.success
        case .file, .commit: return theme.info
        case .errorSig: return theme.danger
        case .harness, .peer, .rule: return theme.textSecondary
        }
    }
}
