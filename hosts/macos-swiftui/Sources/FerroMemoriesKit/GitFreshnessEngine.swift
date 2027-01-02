import Foundation

// MARK: - Live Git Freshness, WorkingContext Detection & CODEOWNERS Trust Weighting

public struct CodeownersEntry: Codable, Sendable, Equatable {
    public let pattern: String
    public let owners: [String]

    public init(pattern: String, owners: [String]) {
        self.pattern = pattern
        self.owners = owners
    }
}

public struct GitRepoInfo: Codable, Sendable, Equatable {
    public let rootPath: String
    public let repoSlug: String
    public let remoteUrl: String
    public let gitOrg: String
    public let headCommit: String
    public let branch: String
    public let dirtyPaths: [String]
    public let modifiedPaths: [String]
    public let deletedPaths: [String]
    public let codeowners: [CodeownersEntry]

    public init(
        rootPath: String,
        repoSlug: String,
        remoteUrl: String,
        gitOrg: String,
        headCommit: String,
        branch: String,
        dirtyPaths: [String],
        modifiedPaths: [String],
        deletedPaths: [String],
        codeowners: [CodeownersEntry]
    ) {
        self.rootPath = rootPath
        self.repoSlug = repoSlug
        self.remoteUrl = remoteUrl
        self.gitOrg = gitOrg
        self.headCommit = headCommit
        self.branch = branch
        self.dirtyPaths = dirtyPaths
        self.modifiedPaths = modifiedPaths
        self.deletedPaths = deletedPaths
        self.codeowners = codeowners
    }
}

public enum GitFreshnessEngine {
    private static let headCacheLock = NSLock()
    private nonisolated(unsafe) static var headCache: [String: (sha: String, expiresAt: Date)] = [:]

    public static func invalidateHeadCache() {
        headCacheLock.lock()
        headCache.removeAll()
        headCacheLock.unlock()
    }

    /// Executes `git` directly via `Process` (no shell interpolation).
    @discardableResult
    public static func runGit(_ args: [String], in directory: URL) -> (status: Int32, stdout: String)? {
        let gitBin = ["/usr/bin/git", "/opt/homebrew/bin/git", "/usr/local/bin/git"]
            .first(where: { FileManager.default.isExecutableFile(atPath: $0) }) ?? "/usr/bin/git"
        guard FileManager.default.fileExists(atPath: directory.path) else { return nil }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: gitBin)
        proc.arguments = args
        proc.currentDirectoryURL = directory
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        proc.environment = ["GIT_TERMINAL_PROMPT": "0", "PATH": "/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin"]

        do {
            try proc.run()
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            let output = String(data: data, encoding: .utf8) ?? ""
            return (proc.terminationStatus, output)
        } catch {
            return nil
        }
    }

    /// Fast non-spawning loose `.git/HEAD` read (never calls `Process.waitUntilExit()`).
    /// The files that Git tracks, as paths from the top of the project.
    public static func trackedFiles(repoRoot: URL) -> [String] {
        guard let result = runGit(["ls-files", "-z"], in: repoRoot), result.status == 0 else { return [] }
        return result.stdout.split(separator: "\0").map(String.init)
    }

    public static func currentHeadCommitFast(repoRoot: URL? = nil) -> String? {
        let dir = (repoRoot ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)).standardizedFileURL
        return readLooseHeadCommit(startingAt: dir)
    }

    public static func currentHeadCommit(repoRoot: URL? = nil) -> String? {
        let dir = (repoRoot ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)).standardizedFileURL
        // Fast path: resolve loose .git/HEAD directly without spawning a subprocess
        if let fast = readLooseHeadCommit(startingAt: dir) {
            return fast
        }
        // Fallback path with 2-second TTL cache for packed-refs / unusual git layouts
        let key = dir.path
        let now = Date()
        headCacheLock.lock()
        if let cached = headCache[key], cached.expiresAt > now {
            headCacheLock.unlock()
            return cached.sha.isEmpty ? nil : cached.sha
        }
        headCacheLock.unlock()

        let resolved: String
        if let res = runGit(["rev-parse", "--short", "HEAD"], in: dir), res.status == 0 {
            resolved = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            resolved = ""
        }
        headCacheLock.lock()
        headCache[key] = (resolved, now.addingTimeInterval(2.0))
        headCacheLock.unlock()
        return resolved.isEmpty ? nil : resolved
    }

    private static func readLooseHeadCommit(startingAt startURL: URL) -> String? {
        let fm = FileManager.default
        var current = startURL
        for _ in 0..<12 {
            let dotGit = current.appendingPathComponent(".git")
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: dotGit.path, isDirectory: &isDir) {
                let gitDir: URL
                if isDir.boolValue {
                    gitDir = dotGit
                } else if let ptr = try? String(contentsOf: dotGit, encoding: .utf8),
                          ptr.hasPrefix("gitdir:") {
                    let raw = ptr.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespacesAndNewlines)
                    gitDir = raw.hasPrefix("/") ? URL(fileURLWithPath: raw) : current.appendingPathComponent(raw)
                } else {
                    return nil
                }
                let headFile = gitDir.appendingPathComponent("HEAD")
                guard let headText = try? String(contentsOf: headFile, encoding: .utf8)
                    .trimmingCharacters(in: .whitespacesAndNewlines), !headText.isEmpty else {
                    return nil
                }
                if headText.hasPrefix("ref:") {
                    let refRel = headText.dropFirst("ref:".count).trimmingCharacters(in: .whitespacesAndNewlines)
                    let refURL = gitDir.appendingPathComponent(refRel)
                    if let sha = try? String(contentsOf: refURL, encoding: .utf8)
                        .trimmingCharacters(in: .whitespacesAndNewlines), sha.count >= 7 {
                        return String(sha.prefix(7))
                    }
                    // Check commondir for worktrees
                    let commonFile = gitDir.appendingPathComponent("commondir")
                    if let commonRel = try? String(contentsOf: commonFile, encoding: .utf8)
                        .trimmingCharacters(in: .whitespacesAndNewlines), !commonRel.isEmpty {
                        let commonURL = commonRel.hasPrefix("/") ? URL(fileURLWithPath: commonRel) : gitDir.appendingPathComponent(commonRel)
                        let commonRef = commonURL.appendingPathComponent(refRel)
                        if let sha = try? String(contentsOf: commonRef, encoding: .utf8)
                            .trimmingCharacters(in: .whitespacesAndNewlines), sha.count >= 7 {
                            return String(sha.prefix(7))
                        }
                    }
                    return nil
                } else if headText.count >= 7 {
                    return String(headText.prefix(7))
                }
                return nil
            }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { break }
            current = parent
        }
        return nil
    }

    public static func inspectRepo(repoRoot: URL) -> GitRepoInfo? {
        guard let topRes = runGit(["rev-parse", "--show-toplevel"], in: repoRoot), topRes.status == 0 else {
            return nil
        }
        let topPath = topRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let topURL = URL(fileURLWithPath: topPath)

        let head = runGit(["rev-parse", "--short", "HEAD"], in: topURL).flatMap {
            $0.status == 0 ? $0.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        } ?? ""
        let branch = runGit(["rev-parse", "--abbrev-ref", "HEAD"], in: topURL).flatMap {
            $0.status == 0 ? $0.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        } ?? ""
        let remote = runGit(["remote", "get-url", "origin"], in: topURL).flatMap {
            $0.status == 0 ? $0.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        } ?? ""

        let (org, slug) = parseRemoteSlug(remoteUrl: remote, fallbackName: topURL.lastPathComponent)

        var dirty: [String] = []
        var modified = Set<String>()
        var deleted = Set<String>()
        if let st = runGit(["status", "--porcelain"], in: topURL), st.status == 0 {
            for raw in st.stdout.split(separator: "\n") {
                let line = String(raw)
                guard line.count >= 4 else { continue }
                let code = String(line.prefix(2))
                var filePart = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                if let arrow = filePart.range(of: " -> ") {
                    filePart = String(filePart[arrow.upperBound...])
                }
                dirty.append(filePart)
                if code.contains("D") {
                    deleted.insert(filePart)
                } else {
                    modified.insert(filePart)
                }
            }
        }

        let owners = loadCodeowners(repoRoot: topURL)

        return GitRepoInfo(
            rootPath: topPath,
            repoSlug: slug,
            remoteUrl: remote,
            gitOrg: org,
            headCommit: head,
            branch: branch,
            dirtyPaths: dirty.sorted(),
            modifiedPaths: modified.sorted(),
            deletedPaths: deleted.sorted(),
            codeowners: owners
        )
    }

    public static func diffSinceAnchor(
        repoRoot: URL,
        anchorCommit: String
    ) -> (modified: Set<String>, deleted: Set<String>)? {
        let trimmed = anchorCommit.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.range(of: "^[0-9A-Za-z._\\-/~^]+$", options: .regularExpression) != nil else {
            return nil
        }
        guard let res = runGit(["diff", "--name-status", "\(trimmed)..HEAD"], in: repoRoot), res.status == 0 else {
            return nil
        }
        var modified = Set<String>()
        var deleted = Set<String>()
        for line in res.stdout.split(separator: "\n") {
            let cols = line.split(separator: "\t").map(String.init)
            guard cols.count >= 2 else { continue }
            let status = cols[0]
            if status.hasPrefix("D") {
                deleted.insert(cols[1])
            } else if status.hasPrefix("R") && cols.count >= 3 {
                deleted.insert(cols[1])
                modified.insert(cols[2])
            } else {
                modified.insert(cols[1])
            }
        }
        return (modified, deleted)
    }

    public static func detectLiveWorkingContext(repoRoot: URL? = nil, activeErrorSig: String = "") -> WorkingContext {
        let dir = repoRoot ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        guard let info = inspectRepo(repoRoot: dir) else {
            return WorkingContext(
                repoSlug: dir.lastPathComponent,
                branch: "",
                activeFile: "",
                activeErrorSig: activeErrorSig
            )
        }
        return WorkingContext(
            repoSlug: info.repoSlug,
            branch: info.branch,
            activeFile: info.dirtyPaths.first ?? "",
            activeErrorSig: activeErrorSig
        )
    }

    /// Evaluates every atom anchored in `repoRoot` against real `git diff --name-status <anchor>..HEAD`
    /// plus uncommitted `git status --porcelain`, and applies `CODEOWNERS` trust weighting.
    @discardableResult
    public static func refreshGitFreshness(store: BrainStore, repoRoot: URL) -> GitRepoInfo? {
        guard let info = inspectRepo(repoRoot: repoRoot), !info.headCommit.isEmpty else { return nil }
        let rootURL = URL(fileURLWithPath: info.rootPath)
        let dirtyMod = Set(info.modifiedPaths)
        let dirtyDel = Set(info.deletedPaths)

        let atoms = store.atoms
        var diffCache: [String: (modified: Set<String>, deleted: Set<String>)] = [:]

        for atom in atoms {
            if !atom.repoSlug.isEmpty && !info.repoSlug.isEmpty && atom.repoSlug != info.repoSlug {
                continue
            }
            var mod = dirtyMod
            var del = dirtyDel
            if !atom.validAsOfCommit.isEmpty && atom.validAsOfCommit != info.headCommit {
                if let cached = diffCache[atom.validAsOfCommit] {
                    mod.formUnion(cached.modified)
                    del.formUnion(cached.deleted)
                } else if let delta = diffSinceAnchor(repoRoot: rootURL, anchorCommit: atom.validAsOfCommit) {
                    diffCache[atom.validAsOfCommit] = delta
                    mod.formUnion(delta.modified)
                    del.formUnion(delta.deleted)
                }
            }
            let codeownerHit = atom.citedPaths.contains { !owners(for: $0, entries: info.codeowners).isEmpty }
            store.applyAtomFreshness(
                atomId: atom.id,
                headCommit: info.headCommit,
                modifiedPaths: mod,
                deletedPaths: del,
                isCodeowned: codeownerHit
            )
        }
        return info
    }

    public static func loadCodeowners(repoRoot: URL) -> [CodeownersEntry] {
        let candidates = [
            repoRoot.appendingPathComponent(".github/CODEOWNERS"),
            repoRoot.appendingPathComponent("CODEOWNERS"),
            repoRoot.appendingPathComponent("docs/CODEOWNERS"),
        ]
        guard let url = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return []
        }
        return parseCodeowners(text)
    }

    public static func parseCodeowners(_ text: String) -> [CodeownersEntry] {
        var entries: [CodeownersEntry] = []
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split { $0 == " " || $0 == "\t" }.map(String.init)
            guard parts.count >= 2 else { continue }
            entries.append(CodeownersEntry(pattern: parts[0], owners: Array(parts.dropFirst())))
        }
        return entries
    }

    /// Last matching CODEOWNERS rule wins, matching GitHub semantics.
    public static func owners(for path: String, entries: [CodeownersEntry]) -> [String] {
        var matched: [String] = []
        for entry in entries {
            if TomlPolicyParser.matchesGlob(pattern: entry.pattern, path: path) {
                matched = entry.owners
            }
        }
        return matched
    }

    public static func parseRemoteSlug(remoteUrl: String, fallbackName: String) -> (org: String, slug: String) {
        let trimmed = remoteUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ("", fallbackName) }
        var pathPart = trimmed
        if let colon = pathPart.range(of: ":"), !pathPart.contains("://") {
            pathPart = String(pathPart[colon.upperBound...])
        } else if let url = URL(string: pathPart) {
            pathPart = url.path
        }
        if pathPart.hasPrefix("/") { pathPart = String(pathPart.dropFirst()) }
        if pathPart.hasSuffix(".git") { pathPart = String(pathPart.dropLast(4)) }
        let comps = pathPart.split(separator: "/").map(String.init)
        if comps.count >= 2 {
            return (comps[comps.count - 2], "\(comps[comps.count - 2])/\(comps[comps.count - 1])")
        }
        return ("", comps.last ?? fallbackName)
    }
}
