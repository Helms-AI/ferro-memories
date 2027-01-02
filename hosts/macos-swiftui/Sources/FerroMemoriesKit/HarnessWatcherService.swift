#if canImport(CoreServices)
import CoreServices
#endif
import Darwin
import Foundation

// MARK: - Real Multi-Harness JSONL Discovery, Structured Parsers & DispatchSource Watcher

public struct HarnessWatchRoot: Sendable, Equatable {
    public let harnessId: String
    public let rootURL: URL
    public let filenameFilter: String?

    public init(harnessId: String, rootURL: URL, filenameFilter: String? = nil) {
        self.harnessId = harnessId
        self.rootURL = rootURL
        self.filenameFilter = filenameFilter
    }
}

public struct DiscoveredSessionFile: Sendable, Equatable {
    public let harnessId: String
    public let fileURL: URL
    public let sizeBytes: UInt64
    public let modifiedAt: Date
    public let inferredRepoSlug: String
}

public enum HarnessWatcherService {
    private static let errorCodeRegex = try? NSRegularExpression(
        pattern: "\\b([EG][0-9]{3,4}|ERR_[A-Z0-9_]+|E_[A-Z0-9_]+|EXIT_[0-9]+|CODEGEN_[A-Z_]+|SQLITE_[A-Z_]+)\\b",
        options: []
    )
    private static let citedPathRegex = try? NSRegularExpression(
        pattern: "(?:^|[\\s`'\"(])((?:[A-Za-z0-9._-]+/)+[A-Za-z0-9._-]+\\.[A-Za-z0-9]+|plugger\\.lock|Package\\.swift|Cargo\\.toml|\\.ferro-memories\\.toml)",
        options: []
    )
    private static let systemMessageBlockRegex = try? NSRegularExpression(
        pattern: "<SYSTEM_MESSAGE>[\\s\\S]*?</SYSTEM_MESSAGE>",
        options: [.caseInsensitive]
    )
    private static let systemMessagePreambleRegex = try? NSRegularExpression(
        pattern: "The following is a <SYSTEM_MESSAGE>[\\s\\S]*?attention to\\.",
        options: [.caseInsensitive]
    )
    private static let wrapperTimestampRegex = try? NSRegularExpression(
        pattern: "(?m)^\\s*(?:Created At|Completed At|Updated At|Timestamp):\\s*[^\\n]+$",
        options: [.caseInsensitive]
    )
    private static let codexScriptHeaderRegex = try? NSRegularExpression(
        pattern: "(?i)Script completed\\s+Wall time\\s+[0-9.]+\\s+seconds\\s+Output:\\s*",
        options: []
    )
    private static let codexTruncatedWarningRegex = try? NSRegularExpression(
        pattern: "(?i)Warning:\\s*truncated output\\s*\\([^)]*\\)\\s*Total output lines:\\s*[0-9]+\\s*",
        options: []
    )
    private static let codexChunkJsonRegex = try? NSRegularExpression(
        pattern: "^\\{\\s*\"chunk_id\"\\s*:[\\s\\S]*?\"output\"\\s*:\\s*\"?",
        options: []
    )
    private static let uuidRegex = try? NSRegularExpression(
        pattern: "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$",
        options: []
    )
    private static let exitCodeTextRegex = try? NSRegularExpression(
        pattern: "(?:exit(?:ed with)?(?: code| status)?[:=\\s]+)(-?[0-9]+)",
        options: []
    )

    public static func defaultWatchRoots() -> [HarnessWatchRoot] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            HarnessWatchRoot(harnessId: "claude", rootURL: home.appendingPathComponent(".claude/projects")),
            HarnessWatchRoot(harnessId: "codex", rootURL: home.appendingPathComponent(".codex/sessions")),
            HarnessWatchRoot(harnessId: "antigravity", rootURL: home.appendingPathComponent(".gemini/antigravity/brain"), filenameFilter: "transcript.jsonl"),
            HarnessWatchRoot(harnessId: "opencode", rootURL: home.appendingPathComponent(".opencode")),
            HarnessWatchRoot(harnessId: "opencode", rootURL: home.appendingPathComponent(".local/share/opencode")),
            HarnessWatchRoot(harnessId: "cursor", rootURL: home.appendingPathComponent(".cursor")),
        ]
    }

    public static func discoverSessions(
        roots: [HarnessWatchRoot] = defaultWatchRoots(),
        maxResults: Int? = nil,
        maxAgeSeconds: TimeInterval? = nil,
        maxEnumerateEntries: Int? = nil
    ) -> [DiscoveredSessionFile] {
        let fm = FileManager.default
        var found: [DiscoveredSessionFile] = []
        var seen = Set<String>()
        let cutoff = maxAgeSeconds.map { Date().addingTimeInterval(-$0) }

        for root in roots {
            guard fm.fileExists(atPath: root.rootURL.path) else { continue }
            guard let enumerator = fm.enumerator(
                at: root.rootURL,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey],
                options: [.skipsPackageDescendants]
            ) else { continue }

            var walked = 0
            for case let fileURL as URL in enumerator {
                walked += 1
                if let cap = maxEnumerateEntries, walked > cap { break }
                guard fileURL.pathExtension.lowercased() == "jsonl" else { continue }
                if let filter = root.filenameFilter, fileURL.lastPathComponent != filter { continue }
                guard let attrs = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]),
                      attrs.isRegularFile == true else { continue }
                let modDate = attrs.contentModificationDate ?? Date.distantPast
                if let cutoff, modDate < cutoff { continue }
                let canonical = fileURL.standardizedFileURL.resolvingSymlinksInPath()
                guard seen.insert(canonical.path).inserted else { continue }
                found.append(DiscoveredSessionFile(
                    harnessId: root.harnessId,
                    fileURL: canonical,
                    sizeBytes: UInt64(max(0, attrs.fileSize ?? 0)),
                    modifiedAt: modDate,
                    inferredRepoSlug: inferRepoSlug(from: canonical, harnessId: root.harnessId)
                ))
            }
        }
        let sorted = found.sorted { $0.modifiedAt > $1.modifiedAt }
        if let maxResults, sorted.count > maxResults {
            return Array(sorted.prefix(maxResults))
        }
        return sorted
    }

    public static func inferRepoSlug(from url: URL, harnessId: String) -> String {
        let parts = url.pathComponents
        if harnessId == "claude", let projIdx = parts.firstIndex(of: "projects"), projIdx + 1 < parts.count {
            let encoded = parts[projIdx + 1]
            let decoded = encoded.replacingOccurrences(of: "-", with: "/")
            let comps = decoded.split(separator: "/").map(String.init)
            if comps.count >= 2 {
                let candidate = comps.suffix(2).joined(separator: "/")
                return isNoisePathComponent(candidate) ? "" : candidate
            }
        }
        // Never emit internal log folders ("logs", ".system_generated", "sessions", bare years, or UUIDs) as repo slugs.
        if harnessId == "antigravity" || parts.contains(".system_generated") || parts.contains("brain") {
            return ""
        }
        let leaf = url.deletingLastPathComponent().lastPathComponent
        if isNoisePathComponent(leaf) { return "" }
        return leaf
    }

    private static func isNoisePathComponent(_ value: String) -> Bool {
        let low = value.lowercased()
        if low.isEmpty || low == "logs" || low == ".system_generated" || low == "sessions" || low == "brain" || low == "projects" {
            return true
        }
        if low.count == 4 && low.allSatisfy(\.isNumber) { return true }
        if low.count == 2 && low.allSatisfy(\.isNumber) { return true }
        if let rx = uuidRegex,
           rx.firstMatch(in: value, options: [], range: NSRange(value.startIndex..<value.endIndex, in: value)) != nil {
            return true
        }
        return false
    }

    /// Strips `<SYSTEM_MESSAGE>` notification wrappers and `Created At:` / `Completed At:` boilerplate.
    public static func stripWrapperNoise(_ text: String) -> String {
        var current = text
        if let rx = systemMessageBlockRegex {
            let range = NSRange(current.startIndex..<current.endIndex, in: current)
            current = rx.stringByReplacingMatches(in: current, options: [], range: range, withTemplate: " ")
        }
        if let rx = systemMessagePreambleRegex {
            let range = NSRange(current.startIndex..<current.endIndex, in: current)
            current = rx.stringByReplacingMatches(in: current, options: [], range: range, withTemplate: " ")
        }
        if let rx = wrapperTimestampRegex {
            let range = NSRange(current.startIndex..<current.endIndex, in: current)
            current = rx.stringByReplacingMatches(in: current, options: [], range: range, withTemplate: "")
        }
        if let rx = codexScriptHeaderRegex {
            let range = NSRange(current.startIndex..<current.endIndex, in: current)
            current = rx.stringByReplacingMatches(in: current, options: [], range: range, withTemplate: "")
        }
        if let rx = codexChunkJsonRegex {
            let range = NSRange(current.startIndex..<current.endIndex, in: current)
            current = rx.stringByReplacingMatches(in: current, options: [], range: range, withTemplate: "")
        }
        if let rx = codexTruncatedWarningRegex {
            let range = NSRange(current.startIndex..<current.endIndex, in: current)
            current = rx.stringByReplacingMatches(in: current, options: [], range: range, withTemplate: "")
        }
        // Collapse repeated whitespace left by stripped wrapper blocks
        let lines = current.split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("<SYSTEM_MESSAGE") && !$0.hasPrefix("</SYSTEM_MESSAGE") }
        return lines.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Reads line 1 (`session_meta`) of a Codex rollout JSONL to recover `org/repo` on incremental chunks.
    public static func inferRepoSlugFromSessionHeader(at url: URL, harnessId: String) -> String {
        guard harnessId == "codex" || harnessId == "claude",
              let handle = try? FileHandle(forReadingFrom: url) else {
            return ""
        }
        defer { try? handle.close() }
        guard let headData = try? handle.read(upToCount: 16 * 1024), !headData.isEmpty else {
            return ""
        }
        let text = String(decoding: headData, as: UTF8.self)
        for rawLine in text.split(separator: "\n").prefix(5) {
            guard let d = rawLine.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
                continue
            }
            let rec = parseStructuredRecord(obj, harnessId: harnessId)
            if !rec.inferredRepoSlug.isEmpty { return rec.inferredRepoSlug }
        }
        return ""
    }

    /// Whether two commands run the same check: the same program and first argument, whatever the folder and options.
    static func isSameCheck(_ one: String, _ other: String) -> Bool {
        func check(_ command: String) -> [Substring] {
            let last = command.components(separatedBy: "&&").last ?? command
            return Array(last.split(whereSeparator: \.isWhitespace).prefix(2))
        }
        return one.isEmpty || other.isEmpty || check(one) == check(other)
    }

    /// Parses structured Claude Code, Codex CLI, Antigravity, OpenCode, and Cursor JSONL lines
    /// into compact `EpisodicTurn` records with noise folding and verified `FixPlaybook` detection.
    public static func extractTurns(
        fromLines lines: [String],
        harnessId: String,
        repoSlug: String,
        startOffset: UInt64 = 0
    ) -> [EpisodicTurn] {
        struct PendingFailure {
            let command: String
            /// The command that failed. Only the same command can show that the failure is fixed.
            let failed: String
            let errorSig: String
            let citedPath: String
            let summary: String
            var retries: Int
        }

        var turns: [EpisodicTurn] = []
        var pendingFailure: PendingFailure?
        var runningOffset = startOffset
        var sessionRepoSlug = repoSlug
        var lastToolName = ""
        var lastCommand = ""

        for (idx, rawLine) in lines.enumerated() {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            runningOffset += UInt64(rawLine.utf8.count + 1)
            guard !trimmed.isEmpty else { continue }

            // Legacy/plain marker fallback
            guard let jsonData = trimmed.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
                let folded = foldLargeOutput(trimmed)
                let errSig = extractErrorSig(from: trimmed)
                let cited = extractCitedPath(from: trimmed)
                turns.append(EpisodicTurn(
                    id: "\(harnessId)_\(runningOffset)_\(idx)",
                    harnessId: harnessId,
                    repoSlug: sessionRepoSlug,
                    title: String(folded.prefix(90)),
                    rawOutput: folded,
                    verifiedFix: false,
                    errorSig: errSig,
                    citedPath: cited,
                    byteOffset: runningOffset
                ))
                continue
            }

            let parsed = parseStructuredRecord(obj, harnessId: harnessId)
            if !parsed.inferredRepoSlug.isEmpty {
                sessionRepoSlug = parsed.inferredRepoSlug
            }
            if parsed.skipRecord {
                continue
            }
            if !parsed.title.isEmpty && !parsed.isToolResult {
                lastToolName = parsed.title.lowercased()
            }
            let effectiveRepo = sessionRepoSlug
            let cleanedText = stripWrapperNoise(parsed.text)
            let wasWrapperOnly = !parsed.text.isEmpty && cleanedText.isEmpty
            let errSig = parsed.errorSig.isEmpty ? extractErrorSig(from: cleanedText) : parsed.errorSig
            let cited = parsed.citedPath.isEmpty ? extractCitedPath(from: cleanedText) : parsed.citedPath
            let folded = foldLargeOutput(cleanedText)
            let isReadOnlyResult = parsed.isToolResult && MemoryAdmissionClassifier.readOnlyInspectionTools.contains(lastToolName)
            let isDumpNoise = MemoryAdmissionClassifier.isToolDumpOrWrapper(cleanedText)

            let ranCommand = parsed.command.isEmpty ? lastCommand : parsed.command
            // Capture command/path metadata from tool-call invocations even when there is no stdout yet.
            if !parsed.command.isEmpty && parsed.exitCode == nil && !parsed.isToolResult && !parsed.isError {
                lastCommand = parsed.command
                if let prev = pendingFailure {
                    pendingFailure = PendingFailure(
                        command: parsed.command,
                        failed: prev.failed,
                        errorSig: prev.errorSig,
                        citedPath: cited.isEmpty ? prev.citedPath : cited,
                        summary: prev.summary,
                        retries: prev.retries
                    )
                }
            }

            // Never promote empty wrapper noise (`<SYSTEM_MESSAGE>` / timestamps) as a FixPlaybook.
            if wasWrapperOnly && parsed.command.isEmpty && parsed.exitCode == nil {
                continue
            }

            // Detect verified fix: exit code != 0 followed by exit code == 0 in same session
            if let exitCode = parsed.exitCode {
                if exitCode != 0 {
                    let hasSubstantiveSignal = !parsed.command.isEmpty || !errSig.isEmpty || !cited.isEmpty
                    if hasSubstantiveSignal {
                        if var existing = pendingFailure,
                           existing.errorSig == errSig || existing.citedPath == cited {
                            existing.retries += 1
                            pendingFailure = existing
                        } else {
                            pendingFailure = PendingFailure(
                                command: parsed.command,
                                failed: ranCommand,
                                errorSig: errSig.isEmpty ? "EXIT_\(exitCode)" : errSig,
                                citedPath: cited,
                                summary: folded,
                                retries: 1
                            )
                        }
                    }
                    turns.append(EpisodicTurn(
                        id: "\(harnessId)_\(runningOffset)_\(idx)",
                        harnessId: harnessId,
                        repoSlug: effectiveRepo,
                        title: parsed.command.isEmpty ? "Failed command (exit \(exitCode))" : "Failed: \(String(parsed.command.prefix(64)))",
                        rawOutput: folded,
                        verifiedFix: false,
                        errorSig: errSig.isEmpty ? "EXIT_\(exitCode)" : errSig,
                        citedPath: cited,
                        byteOffset: runningOffset
                    ))
                    continue
                } else if let prev = pendingFailure, !isReadOnlyResult, !isDumpNoise, isSameCheck(prev.failed, ranCommand) {
                    let fixErr = prev.errorSig
                    let fixPath = cited.isEmpty ? prev.citedPath : cited
                    let cmdLabel = (parsed.command.isEmpty ? prev.command : parsed.command).trimmingCharacters(in: .whitespacesAndNewlines)
                    pendingFailure = nil
                    // Trap 1: Never promote a FixPlaybook with empty command and empty/wrapper result.
                    guard (!cmdLabel.isEmpty || !fixPath.isEmpty), !folded.isEmpty else {
                        continue
                    }
                    let title = cmdLabel.isEmpty
                        ? "VERIFIED FIX (\(fixErr)): resolved in \(fixPath)"
                        : "VERIFIED FIX (\(fixErr)): \(String(cmdLabel.prefix(64)))"
                    let summary = cmdLabel.isEmpty
                        ? "Resolved \(fixErr) after \(prev.retries) failing attempt(s). Result: \(String(folded.prefix(180)))"
                        : "Resolved \(fixErr) after \(prev.retries) failing attempt(s). Command: \(cmdLabel). Result: \(String(folded.prefix(180)))"
                    let adm = MemoryAdmissionClassifier.evaluate(
                        title: title,
                        summary: summary,
                        body: folded,
                        kind: .fixPlaybook,
                        repoSlug: effectiveRepo,
                        errorSig: fixErr,
                        citedPaths: fixPath.isEmpty ? [] : [fixPath]
                    )
                    turns.append(EpisodicTurn(
                        id: "\(harnessId)_\(adm.admitted ? "fix" : "rej")_\(runningOffset)_\(idx)",
                        harnessId: harnessId,
                        repoSlug: effectiveRepo,
                        title: title,
                        rawOutput: summary,
                        verifiedFix: false,
                        errorSig: fixErr,
                        citedPath: MemoryAdmissionClassifier.isCleanCitedPath(fixPath) ? fixPath : "",
                        byteOffset: runningOffset,
                        teaches: adm.admitted
                    ))
                    continue
                }
            }

            // Explicit verified flag or tool_result success after prior failure
            if parsed.isError {
                if !parsed.command.isEmpty || !errSig.isEmpty || !cited.isEmpty {
                    pendingFailure = PendingFailure(
                        command: parsed.command,
                        failed: ranCommand,
                        errorSig: errSig.isEmpty ? "TOOL_ERROR" : errSig,
                        citedPath: cited,
                        summary: folded,
                        retries: (pendingFailure?.retries ?? 0) + 1
                    )
                }
            } else if (parsed.verifiedHint || (parsed.isToolResult && parsed.succeeded && !isReadOnlyResult && pendingFailure.map { isSameCheck($0.failed, ranCommand) } == true)) && !folded.isEmpty && !isDumpNoise {
                let prev = pendingFailure
                pendingFailure = nil
                let fixErr = prev?.errorSig ?? errSig
                let fixPath = cited.isEmpty ? (prev?.citedPath ?? "") : cited
                let title: String
                if !parsed.title.isEmpty {
                    title = parsed.title
                } else if !fixPath.isEmpty {
                    title = "VERIFIED FIX (\(fixErr)): resolved in \(fixPath)"
                } else {
                    title = "VERIFIED FIX (\(fixErr)): \(String(folded.prefix(64)))"
                }
                let adm = MemoryAdmissionClassifier.evaluate(
                    title: title,
                    summary: folded,
                    body: folded,
                    kind: .fixPlaybook,
                    repoSlug: effectiveRepo,
                    errorSig: fixErr,
                    citedPaths: fixPath.isEmpty ? [] : [fixPath]
                )
                turns.append(EpisodicTurn(
                    id: "\(harnessId)_\(adm.admitted ? "fix" : "rej")_\(runningOffset)_\(idx)",
                    harnessId: harnessId,
                    repoSlug: effectiveRepo,
                    title: title,
                    rawOutput: folded,
                    verifiedFix: false,
                    errorSig: fixErr,
                    citedPath: MemoryAdmissionClassifier.isCleanCitedPath(fixPath) ? fixPath : "",
                    byteOffset: runningOffset,
                    teaches: adm.admitted
                ))
                continue
            }

            // User correction & normative multi-kind directive extraction (Decision / Architecture / Gotcha / Preference)
            // Exclude tool_result payloads (Claude Code encodes them with role: "user") and huge file reads.
            if !parsed.isToolResult && cleanedText.count <= 2000 && (parsed.role == "user" || hasExplicitNormativePrefix(cleanedText)) {
                let isDirective = hasExplicitNormativePrefix(cleanedText)
                    || (parsed.role == "user" && isUserCorrection(cleanedText) && cleanedText.count >= 36)
                if isDirective && !isDumpNoise {
                    let inferredKind = inferPromotedKind(title: cleanedText, text: cleanedText, errorSig: errSig)
                    let prefixLabel = inferredKind.rawValue
                    var bodyForTitle = folded
                    let lowerPrefix = "\(prefixLabel.lowercased()):"
                    while bodyForTitle.lowercased().hasPrefix(lowerPrefix) {
                        bodyForTitle = String(bodyForTitle.dropFirst(lowerPrefix.count)).trimmingCharacters(in: .whitespaces)
                    }
                    let title = "\(prefixLabel): \(String(bodyForTitle.prefix(72)))"
                    let adm = MemoryAdmissionClassifier.evaluate(
                        title: title,
                        summary: folded,
                        body: folded,
                        kind: inferredKind,
                        repoSlug: effectiveRepo,
                        errorSig: errSig,
                        citedPaths: cited.isEmpty ? [] : [cited]
                    )
                    if adm.admitted && (inferredKind != .fixPlaybook || hasExplicitNormativePrefix(cleanedText)) {
                        turns.append(EpisodicTurn(
                            id: "\(harnessId)_kind_\(runningOffset)_\(idx)",
                            harnessId: harnessId,
                            repoSlug: effectiveRepo,
                            title: title,
                            rawOutput: folded,
                            verifiedFix: false,
                            errorSig: errSig,
                            citedPath: MemoryAdmissionClassifier.isCleanCitedPath(cited) ? cited : "",
                            byteOffset: runningOffset,
                            teaches: true
                        ))
                        continue
                    }
                    if parsed.role == "user" && isUserCorrection(cleanedText) {
                        turns.append(EpisodicTurn(
                            id: "\(harnessId)_corr_\(runningOffset)_\(idx)",
                            harnessId: harnessId,
                            repoSlug: effectiveRepo,
                            title: "Correction: \(String(folded.prefix(72)))",
                            rawOutput: folded,
                            verifiedFix: false,
                            errorSig: "USER_CORRECTION",
                            citedPath: cited,
                            byteOffset: runningOffset
                        ))
                        continue
                    }
                }
            }

            // Default episodic turn (compact, noise-folded)
            if !folded.isEmpty {
                turns.append(EpisodicTurn(
                    id: "\(harnessId)_\(runningOffset)_\(idx)",
                    harnessId: harnessId,
                    repoSlug: effectiveRepo,
                    title: parsed.title.isEmpty ? String(folded.prefix(90)) : parsed.title,
                    rawOutput: folded,
                    verifiedFix: false,
                    errorSig: errSig,
                    citedPath: cited,
                    byteOffset: runningOffset
                ))
            }
        }

        return turns
    }

    private struct ParsedRecord {
        var role: String = ""
        var title: String = ""
        var command: String = ""
        var text: String = ""
        var exitCode: Int?
        var isError: Bool = false
        var isToolResult: Bool = false
        var succeeded: Bool = false
        var verifiedHint: Bool = false
        var errorSig: String = ""
        var citedPath: String = ""
        var inferredRepoSlug: String = ""
        var skipRecord: Bool = false
    }

    private static let ignoredEventTypes: Set<String> = [
        "world_state", "compacted", "reasoning",
        "api-request", "api-request-blob", "api-request-shape", "api-request-route",
        "file-history-snapshot", "last-prompt", "atis-latch", "queue-operation",
        "attachment", "tools-used", "custom-title", "agent-name",
    ]

    private static func repoSlugFromGitOrCwd(gitURL: String?, cwd: String?) -> String {
        if let raw = gitURL?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            let stripped = raw
                .replacingOccurrences(of: ".git", with: "")
                .replacingOccurrences(of: "git@github.com:", with: "")
            let comps = stripped.split(separator: "/").map(String.init)
            if comps.count >= 2 {
                return "\(comps[comps.count - 2])/\(comps[comps.count - 1])"
            }
        }
        if let rawCwd = cwd?.trimmingCharacters(in: .whitespacesAndNewlines), !rawCwd.isEmpty {
            let comps = rawCwd.split(separator: "/").map(String.init)
            if comps.count >= 2 {
                let candidate = "\(comps[comps.count - 2])/\(comps[comps.count - 1])"
                return isNoisePathComponent(String(comps.last ?? "")) ? "" : candidate
            }
        }
        return ""
    }

    private static func parseStructuredRecord(_ rawObj: [String: Any], harnessId: String) -> ParsedRecord {
        var rec = ParsedRecord()
        let outerType = (rawObj["type"] as? String ?? "").lowercased()
        if ignoredEventTypes.contains(outerType) {
            rec.skipRecord = true
            return rec
        }

        // Codex v0.180.0 wraps session records inside `payload`
        let obj: [String: Any]
        if (outerType == "response_item" || outerType == "session_meta" || outerType == "turn_context"),
           let payload = rawObj["payload"] as? [String: Any] {
            obj = payload
            if outerType == "session_meta" || outerType == "turn_context" {
                let gitURL = (payload["git"] as? [String: Any])?["repository_url"] as? String
                let cwd = payload["cwd"] as? String
                rec.inferredRepoSlug = repoSlugFromGitOrCwd(gitURL: gitURL, cwd: cwd)
                rec.skipRecord = true
                return rec
            }
        } else {
            obj = rawObj
        }

        if let cwd = obj["cwd"] as? String ?? rawObj["cwd"] as? String, rec.inferredRepoSlug.isEmpty {
            let slug = repoSlugFromGitOrCwd(gitURL: nil, cwd: cwd)
            if !slug.isEmpty { rec.inferredRepoSlug = slug }
        }

        let type = (obj["type"] as? String ?? outerType).lowercased()
        if ignoredEventTypes.contains(type) {
            rec.skipRecord = true
            return rec
        }

        let role = (obj["role"] as? String ?? (obj["message"] as? [String: Any])?["role"] as? String ?? "").lowercased()
        if role == "developer" || role == "system" {
            rec.skipRecord = true
            return rec
        }
        rec.role = role

        if let exit = obj["exit_code"] as? Int {
            rec.exitCode = exit
        } else if let exit = obj["exitCode"] as? Int {
            rec.exitCode = exit
        }
        if let v = obj["verified"] as? Bool, v {
            rec.verifiedHint = true
        }
        if let cmd = obj["command"] as? String {
            rec.command = cmd
        }
        if let status = obj["status"] as? String {
            let low = status.lowercased()
            if low == "error" || low == "failed" { rec.isError = true }
            if low == "ok" || low == "success" || low == "completed" { rec.succeeded = true }
        }
        if let isErr = obj["is_error"] as? Bool, isErr {
            rec.isError = true
        }
        if let file = obj["file_path"] as? String ?? obj["path"] as? String {
            rec.citedPath = file
        }

        // Collect text content across Claude, Codex, Antigravity, OpenCode, and Cursor shapes
        var pieces: [String] = []
        func collect(_ value: Any?) {
            guard let value else { return }
            if let s = value as? String {
                if !s.isEmpty { pieces.append(s) }
            } else if let arr = value as? [Any] {
                for item in arr { collect(item) }
            } else if let dict = value as? [String: Any] {
                let dType = (dict["type"] as? String ?? "").lowercased()
                if dType == "tool_result" {
                    rec.isToolResult = true
                    if (dict["is_error"] as? Bool) == true { rec.isError = true } else { rec.succeeded = true }
                }
                if dType == "tool_use" || dType == "function_call" {
                    if let name = dict["name"] as? String { rec.title = name }
                    if let input = dict["input"] as? [String: Any] {
                        if let cmd = input["command"] as? String { rec.command = cmd }
                        if let fp = input["file_path"] as? String ?? input["path"] as? String { rec.citedPath = fp }
                    }
                }
                if let exit = dict["exit_code"] as? Int { rec.exitCode = exit }
                if let ec = dict["exitCode"] as? Int { rec.exitCode = ec }
                if let txt = dict["text"] as? String { pieces.append(txt) }
                if let out = dict["output"] as? String { pieces.append(out) }
                if let content = dict["content"] { collect(content) }
                if let stdout = dict["stdout"] as? String { pieces.append(stdout) }
                if let stderr = dict["stderr"] as? String { pieces.append(stderr) }
            }
        }

        if type == "function_call_output" || type == "custom_tool_call_output" || type == "tool_result" {
            rec.isToolResult = true
            if let ec = rec.exitCode {
                rec.isError = (ec != 0)
                rec.succeeded = (ec == 0)
            } else if !rec.isError {
                rec.succeeded = true
            }
        }

        if type == "function_call" || type == "custom_tool_call" {
            if let name = obj["name"] as? String { rec.title = name }
            if let argsStr = (obj["arguments"] as? String) ?? (obj["input"] as? String),
               let argsData = argsStr.data(using: .utf8),
               let argsObj = try? JSONSerialization.jsonObject(with: argsData) as? [String: Any] {
                if let cmd = argsObj["command"] as? String { rec.command = cmd }
                if let fp = argsObj["file_path"] as? String ?? argsObj["path"] as? String { rec.citedPath = fp }
            }
        }

        collect(obj["message"])
        collect(obj["content"])
        collect(obj["output"])
        collect(obj["result"])
        collect(obj["tool_result"])
        collect(obj["stdout"])
        collect(obj["stderr"])

        let joined = pieces.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        rec.text = joined
        let strippedForHints = stripWrapperNoise(joined)
        if strippedForHints.contains("VERIFIED FIX") { rec.verifiedHint = true }
        // Only infer exit code from non-wrapper text, and never from `<SYSTEM_MESSAGE>` notifications.
        if rec.exitCode == nil && !joined.contains("<SYSTEM_MESSAGE>") && !strippedForHints.isEmpty {
            if let match = extractExitCodeFromText(strippedForHints) {
                rec.exitCode = match
                rec.isError = (match != 0)
                rec.succeeded = (match == 0)
            }
        }
        return rec
    }

    private static func extractExitCodeFromText(_ text: String) -> Int? {
        let low = text.lowercased()
        guard let rx = exitCodeTextRegex,
              let m = rx.firstMatch(in: low, options: [], range: NSRange(low.startIndex..<low.endIndex, in: low)),
              m.numberOfRanges >= 2,
              let r = Range(m.range(at: 1), in: low) else {
            return nil
        }
        return Int(low[r])
    }

    private static func extractErrorSig(from text: String) -> String {
        guard let rx = errorCodeRegex,
              let m = rx.firstMatch(in: text, options: [], range: NSRange(text.startIndex..<text.endIndex, in: text)),
              m.numberOfRanges >= 2,
              let r = Range(m.range(at: 1), in: text) else {
            return ""
        }
        return String(text[r])
    }

    private static func extractCitedPath(from text: String) -> String {
        guard let rx = citedPathRegex else { return "" }
        let matches = rx.matches(in: text, options: [], range: NSRange(text.startIndex..<text.endIndex, in: text))
        for m in matches where m.numberOfRanges >= 2 {
            guard let r = Range(m.range(at: 1), in: text) else { continue }
            var candidate = String(text[r])
            if candidate.hasPrefix("a/") || candidate.hasPrefix("b/") {
                candidate = String(candidate.dropFirst(2))
            }
            if MemoryAdmissionClassifier.isCleanCitedPath(candidate) {
                return candidate
            }
        }
        return ""
    }

    public static func inferPromotedKind(title: String, text: String, errorSig: String) -> AtomKind {
        let lowTitle = title.lowercased()
        let lowText = text.lowercased()
        if lowTitle.hasPrefix("decision:") || lowText.hasPrefix("decision:") || lowText.contains("architecture decision:") || lowText.contains("decided to ") {
            return .decision
        }
        if lowTitle.hasPrefix("architecture:") || lowText.hasPrefix("architecture:") || lowTitle.hasPrefix("invariant:") || lowText.hasPrefix("invariant:") || lowTitle.hasPrefix("contract:") {
            return .architecture
        }
        if lowTitle.hasPrefix("gotcha:") || lowText.hasPrefix("gotcha:") || lowTitle.hasPrefix("pitfall:") || lowTitle.hasPrefix("caveat:") {
            return .gotcha
        }
        if lowTitle.hasPrefix("preference:") || lowText.hasPrefix("preference:") || lowText.hasPrefix("never ") || lowText.hasPrefix("always ") || lowText.hasPrefix("prefer ") {
            return .preference
        }
        if errorSig.isEmpty && (lowText.contains("must never ") || lowText.contains("always prefer ")) {
            return .preference
        }
        return .fixPlaybook
    }

    private static func hasExplicitNormativePrefix(_ text: String) -> Bool {
        let low = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return low.hasPrefix("decision:")
            || low.hasPrefix("architecture:")
            || low.hasPrefix("invariant:")
            || low.hasPrefix("gotcha:")
            || low.hasPrefix("pitfall:")
            || low.hasPrefix("preference:")
    }

    private static func isUserCorrection(_ text: String) -> Bool {
        let low = text.lowercased()
        return low.contains("don't ") || low.contains("never ") || low.contains("instead ")
            || low.contains("always ") || low.contains("actually ") || low.contains("stop doing")
    }

    private static func foldLargeOutput(_ text: String, maxChars: Int = 360) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxChars else { return trimmed }
        let head = String(trimmed.prefix(180))
        let tail = String(trimmed.suffix(120))
        let omitted = trimmed.count - 300
        return "\(head) …[\(omitted) chars folded]… \(tail)"
    }
}

// MARK: - Live Recursive FSEvents (+ DispatchSource Fallback) Background Watcher

#if canImport(CoreServices)
private final class FSEventStreamBox: @unchecked Sendable {
    weak var owner: HarnessDirectoryWatcher?
    init(owner: HarnessDirectoryWatcher) { self.owner = owner }
}
#endif

public final class HarnessDirectoryWatcher: @unchecked Sendable {
    private struct ResolvedRoot: Sendable {
        let harnessId: String
        let canonicalRootPath: String
        let filenameFilter: String?
    }

    private let store: BrainStore
    private let roots: [HarnessWatchRoot]
    private let resolvedRoots: [ResolvedRoot]
    private let maxFilesPerPass: Int
    private let maxBytesPerFile: Int
    private let maxAgeSeconds: TimeInterval?
    private let maxEnumerateEntries: Int
    private let maxWatchedDirs: Int
    private var onSyncComplete: (@Sendable (Int) -> Void)?
    private let queue = DispatchQueue(label: "ai.helms.ferromemories.watcher", qos: .utility)
    private let lock = NSLock()
    private var watching = false
    private var syncing = false
    private var sources: [DispatchSourceFileSystemObject] = []
    #if canImport(CoreServices)
    private var eventStream: FSEventStreamRef?
    #endif
    private var pendingWork: DispatchWorkItem?
    private var pendingFiles: [String: (harnessId: String, fileURL: URL)] = [:]
    private var pendingFullScan = false
    private var needsFollowUpSync = false

    public init(
        store: BrainStore,
        roots: [HarnessWatchRoot] = HarnessWatcherService.defaultWatchRoots(),
        maxFilesPerPass: Int = 25,
        maxBytesPerFile: Int = 256 * 1024,
        maxAgeSeconds: TimeInterval? = 7 * 24 * 3600,
        maxEnumerateEntries: Int = 2000,
        maxWatchedDirs: Int = 32,
        onSyncComplete: (@Sendable (Int) -> Void)? = nil
    ) {
        self.store = store
        self.roots = roots
        self.resolvedRoots = roots.map { root in
            ResolvedRoot(
                harnessId: root.harnessId,
                canonicalRootPath: Self.canonicalPath(for: root.rootURL),
                filenameFilter: root.filenameFilter
            )
        }
        self.maxFilesPerPass = max(1, maxFilesPerPass)
        self.maxBytesPerFile = max(4096, maxBytesPerFile)
        self.maxAgeSeconds = maxAgeSeconds
        self.maxEnumerateEntries = max(100, maxEnumerateEntries)
        self.maxWatchedDirs = max(1, maxWatchedDirs)
        self.onSyncComplete = onSyncComplete
    }

    deinit {
        stopWatching()
    }

    public func setOnSyncComplete(_ callback: (@Sendable (Int) -> Void)?) {
        lock.lock()
        onSyncComplete = callback
        lock.unlock()
    }

    public var isWatching: Bool {
        lock.lock()
        defer { lock.unlock() }
        return watching
    }

    private static func canonicalPath(for url: URL) -> String {
        let fm = FileManager.default
        let standardized = url.standardizedFileURL
        func posixRealpath(_ path: String) -> String {
            guard let resolved = Darwin.realpath(path, nil) else { return path }
            defer { Darwin.free(resolved) }
            return String(cString: resolved)
        }
        if fm.fileExists(atPath: standardized.path) {
            return posixRealpath(standardized.path)
        }
        var current = standardized
        var missingTail: [String] = []
        while current.path != "/" && !fm.fileExists(atPath: current.path) {
            missingTail.append(current.lastPathComponent)
            current = current.deletingLastPathComponent()
        }
        var resolved = URL(fileURLWithPath: posixRealpath(current.path))
        for component in missingTail.reversed() {
            resolved.appendPathComponent(component)
        }
        return resolved.path
    }

    /// Bounded incremental sync across discovered sessions (safe for large 10k+ file histories).
    @discardableResult
    public func syncNow() -> Int {
        lock.lock()
        if syncing {
            needsFollowUpSync = true
            lock.unlock()
            return 0
        }
        syncing = true
        lock.unlock()

        var total = 0
        do {
            let sessions = HarnessWatcherService.discoverSessions(
                roots: roots,
                maxResults: maxFilesPerPass,
                maxAgeSeconds: maxAgeSeconds,
                maxEnumerateEntries: maxEnumerateEntries
            )
            for session in sessions {
                total += store.syncJsonlFile(
                    at: session.fileURL,
                    harnessId: session.harnessId,
                    repoSlug: session.inferredRepoSlug,
                    maxBytes: maxBytesPerFile,
                    notify: false
                )
            }
        }

        let callback = finishSyncPass(total: total)
        if total > 0 {
            DarwinNotify.post(FerroMemoriesConstants.dbChangedNotification)
            callback?(total)
        }
        return total
    }

    private func syncSpecificFiles(_ entries: [(harnessId: String, fileURL: URL)]) {
        lock.lock()
        if syncing {
            for entry in entries {
                pendingFiles[entry.fileURL.path] = entry
            }
            needsFollowUpSync = true
            lock.unlock()
            return
        }
        syncing = true
        lock.unlock()

        var total = 0
        let fm = FileManager.default
        for entry in entries {
            guard fm.fileExists(atPath: entry.fileURL.path) else { continue }
            let repoSlug = HarnessWatcherService.inferRepoSlug(from: entry.fileURL, harnessId: entry.harnessId)
            // Drain up to 4 bounded chunks per event burst without starving other files.
            for _ in 0..<4 {
                let n = store.syncJsonlFile(
                    at: entry.fileURL,
                    harnessId: entry.harnessId,
                    repoSlug: repoSlug,
                    maxBytes: maxBytesPerFile,
                    notify: false
                )
                total += n
                if n == 0 { break }
            }
        }

        let callback = finishSyncPass(total: total)
        if total > 0 {
            DarwinNotify.post(FerroMemoriesConstants.dbChangedNotification)
            callback?(total)
        }
    }

    private func finishSyncPass(total: Int) -> (@Sendable (Int) -> Void)? {
        lock.lock()
        syncing = false
        let callback = total > 0 ? onSyncComplete : nil
        let shouldFollowUp = watching && (needsFollowUpSync || pendingFullScan || !pendingFiles.isEmpty)
        needsFollowUpSync = false
        lock.unlock()
        if shouldFollowUp {
            scheduleDebouncedSync()
        }
        return callback
    }

    /// Non-blocking startup: attaches recursive FSEvents immediately (< 5 ms) and schedules bounded catch-up asynchronously.
    public func startWatching() {
        lock.lock()
        if watching {
            lock.unlock()
            return
        }
        watching = true
        lock.unlock()

        #if canImport(CoreServices)
        if startFSEventStream() {
            queue.async { [weak self] in
                guard let self, self.isWatching else { return }
                _ = self.syncNow()
            }
            return
        }
        #endif

        startDispatchSourceFallback()
    }

    #if canImport(CoreServices)
    private func startFSEventStream() -> Bool {
        var uniquePaths: [String] = []
        var seen = Set<String>()
        for r in resolvedRoots {
            if seen.insert(r.canonicalRootPath).inserted {
                uniquePaths.append(r.canonicalRootPath)
            }
        }
        guard !uniquePaths.isEmpty else { return false }

        let box = FSEventStreamBox(owner: self)
        let stream: FSEventStreamRef? = withExtendedLifetime(box) {
            var context = FSEventStreamContext(
                version: 0,
                info: Unmanaged.passUnretained(box).toOpaque(),
                retain: { ptr in
                    guard let ptr else { return nil }
                    _ = Unmanaged<FSEventStreamBox>.fromOpaque(ptr).retain()
                    return UnsafeRawPointer(ptr)
                },
                release: { ptr in
                    guard let ptr else { return }
                    Unmanaged<FSEventStreamBox>.fromOpaque(ptr).release()
                },
                copyDescription: nil
            )
            let flags = FSEventStreamCreateFlags(
                kFSEventStreamCreateFlagUseCFTypes
                    | kFSEventStreamCreateFlagFileEvents
                    | kFSEventStreamCreateFlagNoDefer
            )
            let callback: FSEventStreamCallback = { _, info, numEvents, eventPaths, eventFlags, _ in
                guard let info else { return }
                let box = Unmanaged<FSEventStreamBox>.fromOpaque(info).takeUnretainedValue()
                guard let owner = box.owner else { return }
                let cfPaths = Unmanaged<CFArray>.fromOpaque(eventPaths).takeUnretainedValue()
                guard let paths = cfPaths as? [String] else { return }
                let count = min(numEvents, paths.count)
                var flagsCopy: [UInt32] = []
                flagsCopy.reserveCapacity(count)
                for i in 0..<count {
                    flagsCopy.append(eventFlags[i])
                }
                owner.handleFSEvents(paths: Array(paths.prefix(count)), flags: flagsCopy)
            }
            return FSEventStreamCreate(
                kCFAllocatorDefault,
                callback,
                &context,
                uniquePaths as CFArray,
                FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                0.15,
                flags
            )
        }

        guard let stream else { return false }
        FSEventStreamSetDispatchQueue(stream, queue)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return false
        }

        lock.lock()
        let stillWatching = watching
        if stillWatching {
            eventStream = stream
        }
        lock.unlock()

        if !stillWatching {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return false
        }
        return true
    }

    private func handleFSEvents(paths: [String], flags: [UInt32]) {
        var matched: [(String, (harnessId: String, fileURL: URL))] = []
        var fullScan = false
        let scanMask = UInt32(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged)
        let dirFlag = UInt32(kFSEventStreamEventFlagItemIsDir)
        let renamedFlag = UInt32(kFSEventStreamEventFlagItemRenamed)

        for i in 0..<paths.count {
            let path = paths[i]
            let flag = flags[i]
            if (flag & scanMask) != 0 || ((flag & dirFlag) != 0 && (flag & renamedFlag) != 0) {
                fullScan = true
                continue
            }
            guard path.lowercased().hasSuffix(".jsonl") else { continue }
            guard let root = bestMatchingRoot(for: path) else { continue }
            let url = URL(fileURLWithPath: path)
            if let filter = root.filenameFilter, url.lastPathComponent != filter { continue }
            matched.append((path, (harnessId: root.harnessId, fileURL: url)))
        }

        guard fullScan || !matched.isEmpty else { return }
        lock.lock()
        guard watching else {
            lock.unlock()
            return
        }
        if fullScan {
            pendingFullScan = true
        }
        for (path, entry) in matched {
            pendingFiles[path] = entry
        }
        lock.unlock()
        scheduleDebouncedSync()
    }

    private func bestMatchingRoot(for path: String) -> ResolvedRoot? {
        var best: ResolvedRoot?
        for root in resolvedRoots {
            let prefix = root.canonicalRootPath
            if path == prefix || path.hasPrefix(prefix + "/") {
                if let current = best {
                    if prefix.count > current.canonicalRootPath.count {
                        best = root
                    }
                } else {
                    best = root
                }
            }
        }
        return best
    }
    #endif

    private func startDispatchSourceFallback() {
        queue.async { [weak self] in
            guard let self, self.isWatching else { return }

            let fm = FileManager.default
            var openedDirs = Set<String>()
            var createdSources: [DispatchSourceFileSystemObject] = []

            for root in self.roots where fm.fileExists(atPath: root.rootURL.path) {
                guard self.isWatching else { break }
                if openedDirs.insert(root.rootURL.path).inserted {
                    if let src = self.makeDirSource(url: root.rootURL) {
                        createdSources.append(src)
                    }
                }
                if createdSources.count >= self.maxWatchedDirs { break }
                // Watch subdirectories containing recently modified sessions (bounded walk).
                let recent = HarnessWatcherService.discoverSessions(
                    roots: [root],
                    maxResults: self.maxWatchedDirs,
                    maxAgeSeconds: self.maxAgeSeconds,
                    maxEnumerateEntries: self.maxEnumerateEntries
                )
                for session in recent {
                    let parent = session.fileURL.deletingLastPathComponent()
                    if createdSources.count >= self.maxWatchedDirs { break }
                    if openedDirs.insert(parent.path).inserted {
                        if let src = self.makeDirSource(url: parent) {
                            createdSources.append(src)
                        }
                    }
                }
            }

            self.lock.lock()
            let stillWatching = self.watching
            if stillWatching {
                self.sources = createdSources
            }
            self.lock.unlock()

            if stillWatching {
                for src in createdSources { src.resume() }
                _ = self.syncNow()
            } else {
                for src in createdSources { src.cancel() }
            }
        }
    }

    public func stopWatching() {
        lock.lock()
        watching = false
        let activeSources = sources
        #if canImport(CoreServices)
        let activeStream = eventStream
        eventStream = nil
        #endif
        let work = pendingWork
        sources.removeAll()
        pendingWork = nil
        pendingFiles.removeAll()
        pendingFullScan = false
        needsFollowUpSync = false
        lock.unlock()
        work?.cancel()
        for src in activeSources { src.cancel() }
        #if canImport(CoreServices)
        if let activeStream {
            FSEventStreamStop(activeStream)
            FSEventStreamInvalidate(activeStream)
            FSEventStreamRelease(activeStream)
        }
        #endif
    }

    private func makeDirSource(url: URL) -> DispatchSourceFileSystemObject? {
        let fd = Darwin.open(url.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .extend, .rename, .attrib],
            queue: queue
        )
        src.setEventHandler { [weak self] in
            self?.lock.lock()
            self?.pendingFullScan = true
            self?.lock.unlock()
            self?.scheduleDebouncedSync()
        }
        src.setCancelHandler {
            Darwin.close(fd)
        }
        return src
    }

    private func scheduleDebouncedSync() {
        let item = DispatchWorkItem { [weak self] in
            self?.drainPendingEvents()
        }
        lock.lock()
        pendingWork?.cancel()
        pendingWork = item
        lock.unlock()
        queue.asyncAfter(deadline: .now() + .milliseconds(80), execute: item)
    }

    private func drainPendingEvents() {
        lock.lock()
        guard watching else {
            lock.unlock()
            return
        }
        let shouldFullScan = pendingFullScan
        let files = Array(pendingFiles.values)
        pendingFullScan = false
        pendingFiles.removeAll()
        lock.unlock()

        if !files.isEmpty {
            syncSpecificFiles(files)
        }
        if shouldFullScan {
            _ = syncNow()
        }
    }
}

// MARK: - macOS LaunchAgent Plist Generator / Installer

public enum LaunchAgentHelper {
    public static let defaultLabel = "ai.helms.ferromemories.watch"

    public static var defaultPlistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            .appendingPathComponent("\(defaultLabel).plist")
    }

    public static func generatePlist(
        binaryPath: String,
        label: String = defaultLabel,
        intervalSeconds: Int = 30
    ) -> String {
        let escapedBin = xmlEscape(binaryPath)
        let escapedLabel = xmlEscape(label)
        let throttle = max(5, min(60, intervalSeconds))
        let logPath = xmlEscape(
            FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".ferro-memories/watch.log").path
        )
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(escapedLabel)</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(escapedBin)</string>
                <string>watch</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>KeepAlive</key>
            <dict>
                <key>SuccessfulExit</key>
                <false/>
            </dict>
            <key>ThrottleInterval</key>
            <integer>\(throttle)</integer>
            <key>ProcessType</key>
            <string>Background</string>
            <key>StandardOutPath</key>
            <string>\(logPath)</string>
            <key>StandardErrorPath</key>
            <string>\(logPath)</string>
        </dict>
        </plist>
        """
    }

    @discardableResult
    public static func install(
        binaryPath: String,
        label: String = defaultLabel,
        intervalSeconds: Int = 30,
        plistURL: URL = defaultPlistURL
    ) throws -> URL {
        let dir = plistURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let xml = generatePlist(binaryPath: binaryPath, label: label, intervalSeconds: intervalSeconds)
        try Data(xml.utf8).write(to: plistURL, options: .atomic)
        return plistURL
    }

    public static func uninstall(plistURL: URL = defaultPlistURL) throws {
        if FileManager.default.fileExists(atPath: plistURL.path) {
            try FileManager.default.removeItem(at: plistURL)
        }
    }

    private static func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
