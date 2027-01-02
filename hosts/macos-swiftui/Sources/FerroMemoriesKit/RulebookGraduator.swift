import Foundation

// MARK: - Rulebook Graduator (Fail-Closed Path Traversal Validation + Live Rulebook Sync)

public struct RulebookGraduationRequest: Sendable, Equatable {
    public let repoRoot: URL
    public let slug: String
    public let description: String
    public let title: String
    public let body: String
    public let globs: [String]
    public let runSync: Bool

    public init(
        repoRoot: URL,
        slug: String,
        description: String,
        title: String,
        body: String,
        globs: [String] = [],
        runSync: Bool = true
    ) {
        self.repoRoot = repoRoot
        self.slug = slug
        self.description = description
        self.title = title
        self.body = body
        self.globs = globs
        self.runSync = runSync
    }
}

public struct RulebookGraduationResult: Codable, Sendable, Equatable {
    public let ruleFileURL: String
    public let slug: String
    public let syncRan: Bool
    public let syncCommand: String
    public let syncExitCode: Int32
    public let syncStdout: String
    public let syncStderr: String
}

public enum RulebookGraduatorError: Error, Sendable, Equatable, LocalizedError {
    case invalidSlug(String)
    case pathTraversalBlocked(String)
    case repoRootMissing(String)

    public var errorDescription: String? {
        switch self {
        case .invalidSlug(let slug):
            return "Invalid rule slug '\(slug)': expected lowercase kebab-case [a-z0-9-]."
        case .pathTraversalBlocked(let path):
            return "E_PATH_TRAVERSAL_BLOCKED: Refused to write outside <repo>/.rules/: \(path)"
        case .repoRootMissing(let path):
            return "Repository root does not exist: \(path)"
        }
    }
}

public enum RulebookGraduator {
    /// Strict validation preventing path traversal, absolute overrides, null bytes, or non-kebab slugs.
    public static func validateSlug(_ slug: String) throws -> String {
        let trimmed = slug.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.count <= 64,
              !trimmed.contains(".."),
              !trimmed.contains("/"),
              !trimmed.contains("\\"),
              !trimmed.contains("\0") else {
            throw RulebookGraduatorError.invalidSlug(slug)
        }
        let validSet = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")
        guard trimmed.unicodeScalars.allSatisfy({ validSet.contains($0) }),
              !trimmed.hasPrefix("-"),
              !trimmed.hasSuffix("-") else {
            throw RulebookGraduatorError.invalidSlug(slug)
        }
        return trimmed
    }

    /// Converts an arbitrary title into a safe kebab-case slug.
    public static func slugify(_ raw: String) -> String {
        let lower = raw.lowercased()
        var chars: [Character] = []
        var lastWasDash = false
        for ch in lower {
            if (ch >= "a" && ch <= "z") || (ch >= "0" && ch <= "9") {
                chars.append(ch)
                lastWasDash = false
            } else if !lastWasDash && !chars.isEmpty {
                chars.append("-")
                lastWasDash = true
            }
            if chars.count >= 48 { break }
        }
        while chars.last == "-" { chars.removeLast() }
        return chars.isEmpty ? "graduated-rule" : String(chars)
    }

    public static func graduate(_ request: RulebookGraduationRequest) throws -> RulebookGraduationResult {
        let fm = FileManager.default
        let canonicalRepo = request.repoRoot.standardizedFileURL.resolvingSymlinksInPath()
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: canonicalRepo.path, isDirectory: &isDir), isDir.boolValue else {
            throw RulebookGraduatorError.repoRootMissing(request.repoRoot.path)
        }

        let safeSlug = try validateSlug(request.slug)
        let rulesDir = canonicalRepo.appendingPathComponent(".rules", isDirectory: true)
        try fm.createDirectory(at: rulesDir, withIntermediateDirectories: true)
        let canonicalRulesDir = rulesDir.standardizedFileURL.resolvingSymlinksInPath()

        // Ensure .rules itself isn't a symlink escaping the repo root
        guard canonicalRulesDir.path.hasPrefix(canonicalRepo.path + "/") else {
            throw RulebookGraduatorError.pathTraversalBlocked(canonicalRulesDir.path)
        }

        let targetURL = canonicalRulesDir.appendingPathComponent("graduated-\(safeSlug).md")
        let canonicalTarget = targetURL.standardizedFileURL.resolvingSymlinksInPath()
        guard canonicalTarget.path.hasPrefix(canonicalRulesDir.path + "/"),
              canonicalTarget.deletingLastPathComponent().path == canonicalRulesDir.path else {
            throw RulebookGraduatorError.pathTraversalBlocked(canonicalTarget.path)
        }

        let safeDesc = RedactorChain.shared.redact(request.description).text
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
        let safeTitle = RedactorChain.shared.redact(request.title).text
        let safeBody = RedactorChain.shared.redact(request.body).text

        var frontmatter = ["---", "description: \"\(safeDesc)\""]
        if !request.globs.isEmpty {
            let escapedGlobs = request.globs.map { "\"\($0.replacingOccurrences(of: "\"", with: "\\\""))\"" }
            frontmatter.append("globs: [\(escapedGlobs.joined(separator: ", "))]")
        }
        frontmatter.append("---")

        let markdown = frontmatter.joined(separator: "\n") + "\n\n# \(safeTitle)\n\n\(safeBody)\n"
        // Manual drafts are create-only. Link the complete draft atomically so
        // another editor winning the race keeps their entire file.
        let draft = canonicalRulesDir.appendingPathComponent(".draft-\(UUID().uuidString)")
        try Data(markdown.utf8).write(to: draft, options: .withoutOverwriting)
        defer { try? fm.removeItem(at: draft) }
        try fm.linkItem(at: draft, to: targetURL)

        var syncRan = false
        var syncCommand = ""
        var exitCode: Int32 = 0
        var stdout = ""
        var stderr = ""

        if request.runSync {
            let syncScript = canonicalRulesDir.appendingPathComponent("sync.mjs")
            if fm.fileExists(atPath: syncScript.path),
               let nodeBin = SubprocessRunner.locateExecutable(["node"]) {
                syncRan = true
                syncCommand = "node .rules/sync.mjs"
                let out = try SubprocessRunner.run(
                    executable: nodeBin,
                    arguments: [".rules/sync.mjs"],
                    currentDirectory: canonicalRepo,
                    timeoutSeconds: 15.0
                )
                exitCode = out.exitCode
                stdout = out.stdoutString
                stderr = out.stderrString
            } else if let rulebookBin = SubprocessRunner.locateExecutable(["rulebook"]) {
                syncRan = true
                syncCommand = "rulebook sync"
                let out = try SubprocessRunner.run(
                    executable: rulebookBin,
                    arguments: ["sync"],
                    currentDirectory: canonicalRepo,
                    timeoutSeconds: 15.0
                )
                exitCode = out.exitCode
                stdout = out.stdoutString
                stderr = out.stderrString
            }
        }

        return RulebookGraduationResult(
            ruleFileURL: canonicalTarget.path,
            slug: safeSlug,
            syncRan: syncRan,
            syncCommand: syncCommand,
            syncExitCode: exitCode,
            syncStdout: stdout,
            syncStderr: stderr
        )
    }
}
