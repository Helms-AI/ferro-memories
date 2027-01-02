import FerroMemoriesKit
import Foundation

/// The files of one project, and what agents remember about each of them.
struct ProjectMap: Equatable {
    enum Filter: String, CaseIterable, Identifiable {
        case all = "All files"
        case needsLook = "Needs a look"
        var id: String { rawValue }
    }

    struct File: Equatable, Identifiable {
        let path: String
        let memories: [MemoryAtom]
        let isDeleted: Bool
        var id: String { path }
        var name: String { (path as NSString).lastPathComponent }
        var needsLook: Int { memories.count { $0.attentionReason != nil } }

        var caption: String {
            let all = memories.count == 1 ? "1 memory" : "\(memories.count) memories"
            let text = needsLook == 0 ? all : needsLook == memories.count ? "\(all) to check" : "\(all), \(needsLook) to check"
            return isDeleted ? "Deleted, \(text)" : text
        }
    }

    struct Folder: Equatable, Identifiable {
        let path: String
        let files: [File]
        /// How many of its files have a memory, such as "2 of 3 files".
        let coverage: String
        var id: String { path }
        var needsLook: Int { files.reduce(0) { $0 + $1.needsLook } }
    }

    struct UnknownFolder: Equatable, Identifiable {
        let path: String
        let fileCount: Int
        var id: String { path }
    }

    let folders: [Folder]
    /// Folders that no memory mentions, largest first.
    let unknown: [UnknownFolder]
    let withoutFile: [MemoryAtom]
    let selected: File?
    let headline: String
    let outdated: String

    init(atoms: [MemoryAtom], project: String, trackedFiles: [String], filter: Filter, selectedPath: String?) {
        let own = atoms.filter { $0.repoSlug == project }
        var byPath: [String: [MemoryAtom]] = [:]
        for atom in own {
            for path in Set(atom.citedPaths.map(Self.clean)) where !path.isEmpty { byPath[path, default: []].append(atom) }
        }
        let tracked = Set(trackedFiles)
        let files = byPath.map { path, memories in
            File(
                path: path,
                memories: memories.filter { $0.attentionReason != nil } + memories.filter { $0.attentionReason == nil },
                // A new file isn't in Git yet either, so its memories must say that it is gone.
                isDeleted: !tracked.isEmpty && !tracked.contains(path) && memories.contains { $0.freshness == .orphaned }
            )
        }
        let trackedByFolder = Dictionary(grouping: trackedFiles, by: Self.folder)
        let filesByFolder = Dictionary(grouping: files) { Self.folder($0.path) }

        folders = filesByFolder.compactMap { path, files -> Folder? in
            let shown = files.filter { filter == .all || $0.needsLook > 0 }
            guard !shown.isEmpty else { return nil }
            let known = files.count { tracked.contains($0.path) }
            let coverage = trackedByFolder[path].map { "\(known) of \(Self.count($0.count))" } ?? Self.count(files.count)
            return Folder(path: path, files: shown.sorted { ($1.needsLook, $1.memories.count, $0.path) < ($0.needsLook, $0.memories.count, $1.path) }, coverage: coverage)
        }
        .sorted { ($1.needsLook, $1.files.count, $0.path) < ($0.needsLook, $0.files.count, $1.path) }

        unknown = filter == .needsLook ? [] : trackedByFolder.filter { filesByFolder[$0.key] == nil }
            .map { UnknownFolder(path: $0.key, fileCount: $0.value.count) }
            .sorted { ($1.fileCount, $0.path) < ($0.fileCount, $1.path) }
        withoutFile = own.filter { $0.citedPaths.allSatisfy { Self.clean($0).isEmpty } && (filter == .all || $0.attentionReason != nil) }
        selected = folders.lazy.flatMap(\.files).first { $0.path == selectedPath }

        guard !files.isEmpty || !tracked.isEmpty else {
            headline = "Nothing on the map yet"
            outdated = "A memory appears here when it names a file."
            return
        }
        let known = files.count { tracked.contains($0.path) }
        headline = "Agents know something about " + (tracked.isEmpty ? Self.count(files.count) : "\(known) of \(Self.count(tracked.count))")
        outdated = switch files.count(where: { $0.needsLook > 0 }) {
        case 0: "Every memory is up to date."
        case 1: "1 file has a memory that needs a look."
        case let number: "\(number) files have a memory that needs a look."
        }
    }

    /// Deals the folders out, each to the column that is shortest so far.
    func columns(_ count: Int) -> [[Folder]] {
        var columns = Array(repeating: [Folder](), count: max(1, count))
        var heights = Array(repeating: 0, count: columns.count)
        for folder in folders {
            let shortest = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            columns[shortest].append(folder)
            heights[shortest] += 1 + 2 * ((folder.files.count + 1) / 2)
        }
        return columns
    }

    /// The projects to choose from: the open one first, then those with most memories.
    static func projects(in atoms: [MemoryAtom], open: String) -> [String] {
        let counts = Dictionary(grouping: atoms.map(\.repoSlug).filter { !$0.isEmpty && $0 != "/" }) { $0 }.mapValues(\.count)
        let others = counts.keys.filter { $0 != open }.sorted { (counts[$1] ?? 0, $0) < (counts[$0] ?? 0, $1) }
        return (open.isEmpty || open == "/" ? [] : [open]) + others
    }

    static func folderName(_ path: String) -> String { path.isEmpty ? "Top folder" : path }

    static func count(_ files: Int) -> String { files == 1 ? "1 file" : "\(files) files" }

    private static func folder(_ path: String) -> String { (path as NSString).deletingLastPathComponent }

    private static func clean(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespaces)
        return trimmed.hasPrefix("./") ? String(trimmed.dropFirst(2)) : trimmed
    }
}
