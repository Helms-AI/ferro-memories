import FerroMemoriesKit
import SwiftUI

// MARK: - Map: what agents know about each file of a project

struct MapScreen: View {
    @Environment(\.uiTheme) private var theme
    @Bindable var model: FerroMemoriesAppModel

    var body: some View {
        let projects = ProjectMap.projects(in: model.atoms, open: model.workingContext.repoSlug)
        let project = projects.contains(model.mapProject) ? model.mapProject : projects.first ?? ""
        let isOpen = project == model.workingContext.repoSlug
        let map = ProjectMap(
            atoms: model.atoms, project: project, trackedFiles: isOpen ? model.trackedFiles : [],
            filter: model.mapFilter, selectedPath: model.mapSelectedPath
        )
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: theme.spaceLg) {
                VStack(alignment: .leading, spacing: theme.spaceXs) {
                    Text(map.headline).heading(.screen).accessibilityAddTraits(.isHeader)
                    Text(map.outdated).font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary)
                }
                Spacer(minLength: theme.spaceSm)
                if projects.count > 1 {
                    FerroDropdown(
                        selection: Binding(get: { project }, set: { model.mapProject = $0; model.mapSelectedPath = nil }),
                        options: projects, label: { $0 }, prefix: "Project", minWidth: 200, height: 28
                    )
                }
                FerroDropdown(selection: $model.mapFilter, options: ProjectMap.Filter.allCases, label: \.rawValue, prefix: "Show", minWidth: 150, height: 28)
                if isOpen {
                    FerroSecondaryButton("Check against Git") {
                        model.checkGitFreshnessNow()
                        model.loadTrackedFiles()
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, theme.spaceLg)
            .background(theme.surface)
            .overlay(alignment: .bottom) { HairLine() }
            HStack(spacing: 0) {
                MapArea(model: model, map: map)
                Rectangle().fill(theme.borderSubtle).frame(width: 1)
                Group {
                    if let file = map.selected {
                        FilePanel(model: model, file: file, canOpen: isOpen && !file.isDeleted).id(file.path)
                    } else {
                        GapsPanel(model: model, map: map)
                    }
                }
                .frame(width: 380)
            }
        }
        .onAppear { model.loadTrackedFiles() }
    }
}

// MARK: - Folders and files

private struct MapArea: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel
    let map: ProjectMap

    /// Wide enough for two files side by side.
    private static let columnWidth: CGFloat = 372

    var body: some View {
        GeometryReader { geometry in
            let columns = map.columns(min(3, Int(geometry.size.width / Self.columnWidth)))
            ScrollView {
                if map.folders.isEmpty {
                    Text(model.mapFilter == .needsLook ? "No file needs a look." : "No memory of this project cites a file yet.")
                        .font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary)
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(alignment: .top, spacing: theme.spaceXl) {
                    ForEach(columns.indices, id: \.self) { index in
                        LazyVStack(alignment: .leading, spacing: 28) {
                            ForEach(columns[index]) { region($0) }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
                .padding(20)
            }
        }
    }

    private func region(_ folder: ProjectMap.Folder) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(ProjectMap.folderName(folder.path))
                    .font(folder.path.isEmpty ? theme.bodyFont(.body, weight: .semibold) : theme.monoFont(.folder)).foregroundStyle(theme.textPrimary)
                    .lineLimit(1).truncationMode(.middle)
                    .help(folder.path)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Text(folder.coverage).font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary).fixedSize()
            }
            FlowLayout(spacing: theme.spaceSm) {
                ForEach(folder.files) { file in
                    FileTile(file: file, selected: file.path == map.selected?.path) {
                        model.mapSelectedPath = file.path == map.selected?.path ? nil : file.path
                    }
                }
            }
        }
        .padding(.top, 10)
        .overlay(alignment: .top) { HairLine() }
    }
}

private struct FileTile: View {
    @Environment(\.uiTheme) private var base
    let file: ProjectMap.File
    let selected: Bool
    let open: () -> Void
    @State private var hovering = false

    private static let marksShown = 12

    var body: some View {
        let theme = base.over(selected ? .chosen : hovering ? .hover : nil)
        Button(action: open) {
            VStack(alignment: .leading, spacing: theme.spaceSm) {
                Text(file.name).font(theme.monoFont(.name)).foregroundStyle(theme.textPrimary).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 4) {
                    ForEach(file.memories.prefix(Self.marksShown)) { atom in mark(needsLook: atom.attentionReason != nil, theme) }
                    if file.memories.count > Self.marksShown {
                        Text("+\(file.memories.count - Self.marksShown)").font(theme.bodyFont(.note, weight: .regular)).foregroundStyle(theme.textSecondary)
                    }
                }
                .frame(height: 12)
                Text(file.caption).font(theme.bodyFont(.caption, weight: .regular)).foregroundStyle(file.needsLook > 0 ? theme.warning : theme.textSecondary)
            }
            .padding(.horizontal, theme.spaceMd)
            .padding(.vertical, 10)
            .frame(minWidth: 158, maxWidth: 260, alignment: .leading)
            .controlFill(selected || hovering ? theme.elevated : theme.surface, chosen: selected)
            .animation(theme.fastMotion, value: hovering)
            .overlay(RoundedRectangle(cornerRadius: theme.cardRadius).strokeBorder(selected ? theme.chosenMark : theme.borderSubtle, lineWidth: selected ? theme.strongLine : theme.borderWidth))
            .clipShape(RoundedRectangle(cornerRadius: theme.cardRadius))
            .contentShape(Rectangle())
        }
        .pressable(.filled)
        .onHover { hovering = $0 }
        .help(file.path)
        .accessibilityLabel("\(file.path), \(file.caption)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// One bar for each memory. An outdated one is hollow, so the difference doesn't depend on colour.
    @ViewBuilder private func mark(needsLook: Bool, _ theme: UiThemeStyle) -> some View {
        if needsLook {
            RoundedRectangle(cornerRadius: theme.smallRadius(atMost: 1)).strokeBorder(theme.warning, lineWidth: theme.hollowLine).frame(width: 10, height: 12)
        } else {
            RoundedRectangle(cornerRadius: theme.smallRadius(atMost: 1)).fill(theme.textSecondary).frame(width: 10, height: 12)
        }
    }
}

/// Places its children side by side, and starts a new row when one is full.
private struct FlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(subviews, width: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        var origin = CGPoint.zero
        var rowHeight: CGFloat = 0
        return subviews.map { view in
            let ideal = view.sizeThatFits(.unspecified)
            let size = CGSize(width: min(ideal.width, width), height: ideal.height)
            if origin.x > 0 && origin.x + size.width > width {
                origin = CGPoint(x: 0, y: origin.y + rowHeight + spacing)
                rowHeight = 0
            }
            defer {
                origin.x += size.width + spacing
                rowHeight = max(rowHeight, size.height)
            }
            return CGRect(origin: origin, size: size)
        }
    }
}

// MARK: - Beside the map

/// Where agents start without help. It gives way to a file when the person chooses one.
private struct GapsPanel: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel
    let map: ProjectMap

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if map.unknown.isEmpty && map.withoutFile.isEmpty {
                    Text("Choose a file to read its memories.").font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.textSecondary)
                }
                if !map.unknown.isEmpty {
                    section("No memories yet", "Agents start here without help. Your agents fill these gaps as they work, or you add a memory on the Overview.") {
                        ForEach(map.unknown) { folder in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(ProjectMap.folderName(folder.path))
                                    .font(folder.path.isEmpty ? theme.bodyFont(.body, weight: .regular) : theme.monoFont(.name)).foregroundStyle(theme.textPrimary)
                                    .lineLimit(1).truncationMode(.middle).help(folder.path)
                                Spacer(minLength: 0)
                                Text(ProjectMap.count(folder.fileCount)).font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary).fixedSize()
                            }
                            .frame(minHeight: 28)
                        }
                    }
                }
                if !map.withoutFile.isEmpty {
                    section("Without a file", "These memories count for the whole project.") {
                        ForEach(map.withoutFile) { atom in
                            Button { model.openInOverview(atom) } label: {
                                Text(atom.title).font(theme.bodyFont(.body, weight: .regular)).foregroundStyle(theme.link)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .pressable()
                            .help("Open this memory")
                        }
                    }
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
        .background(theme.rail)
    }

    private func section(_ title: String, _ detail: String, @ViewBuilder rows: () -> some View) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            Text(title).font(theme.bodyFont(.lead, weight: .semibold)).foregroundStyle(theme.textPrimary).accessibilityAddTraits(.isHeader)
            Text(detail).font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 3).padding(.bottom, theme.spaceSm)
            rows()
        }
    }
}

private struct FilePanel: View {
    @Environment(\.uiTheme) private var theme
    let model: FerroMemoriesAppModel
    let file: ProjectMap.File
    let canOpen: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(file.path).font(theme.monoFont(.title)).foregroundStyle(theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.bottom, theme.spaceLg)
                    ForEach(file.memories) { memory($0) }
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: theme.spaceSm) {
                if canOpen { FerroSecondaryButton("Open file") { model.openCitedFile(file.path) } }
                FerroSecondaryButton("Close") { model.mapSelectedPath = nil }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22)
            .frame(height: 52)
            .overlay(alignment: .top) { HairLine() }
        }
        .frame(maxHeight: .infinity)
        .background(theme.rail)
    }

    private func memory(_ atom: MemoryAtom) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(atom.kind.displayName).font(theme.bodyFont(.detail, weight: .regular)).foregroundStyle(theme.textSecondary)
            Text(atom.title).font(theme.bodyFont(.lead, weight: .semibold)).foregroundStyle(theme.textPrimary)
            if let reason = atom.attentionReason {
                Text(reason).font(theme.bodyFont(.body, weight: .semibold)).foregroundStyle(theme.warning)
            }
            Text(atom.body.isEmpty ? atom.summary : atom.body)
                .font(theme.bodyFont(.reading, weight: .regular)).foregroundStyle(theme.textPrimary).lineSpacing(theme.lineSpacing(.reading))
                .textSelection(.enabled)
            HStack(spacing: theme.spaceSm) {
                FerroSecondaryButton("Open memory") { model.openInOverview(atom) }
                if atom.canConfirm { FerroSecondaryButton("Still correct") { model.confirmStillCorrect(atom) } }
            }
            .padding(.top, theme.spaceXs)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, theme.spaceLg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { HairLine(betweenRows: true) }
    }
}
