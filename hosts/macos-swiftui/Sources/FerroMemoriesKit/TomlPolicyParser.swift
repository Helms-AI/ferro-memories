import Foundation

// MARK: - Real `.ferro-memories.toml` & `.memoriesignore` Parser + Glob Matcher

public struct RepoPolicyFile: Codable, Sendable, Equatable {
    public var policy: RepoPolicy
    public var ignoreGlobs: [String]
    public var rules: [RouteRule]

    public init(policy: RepoPolicy, ignoreGlobs: [String] = [], rules: [RouteRule] = []) {
        self.policy = policy
        self.ignoreGlobs = ignoreGlobs
        self.rules = rules
    }
}

public enum TomlPolicyParser {
    /// Reads `<repoRoot>/.ferro-memories.toml` and `<repoRoot>/.memoriesignore` if present.
    public static func loadRepoPolicy(from repoRoot: URL) -> RepoPolicyFile? {
        let tomlURL = repoRoot.appendingPathComponent(".ferro-memories.toml")
        let ignoreURL = repoRoot.appendingPathComponent(".memoriesignore")
        let fm = FileManager.default

        let hasToml = fm.fileExists(atPath: tomlURL.path)
        let hasIgnore = fm.fileExists(atPath: ignoreURL.path)
        guard hasToml || hasIgnore else { return nil }

        let repoMatch = repoRoot.lastPathComponent
        var file: RepoPolicyFile
        if hasToml, let text = try? String(contentsOf: tomlURL, encoding: .utf8) {
            file = parseToml(text, repoMatch: repoMatch)
        } else {
            file = RepoPolicyFile(
                policy: RepoPolicy(
                    repoMatch: repoMatch,
                    defaultVault: "personal",
                    maxRing: .ring2Team,
                    synapseChannel: repoMatch
                )
            )
        }

        if hasIgnore, let ignoreText = try? String(contentsOf: ignoreURL, encoding: .utf8) {
            let globs = parseMemoriesIgnore(ignoreText)
            file.ignoreGlobs.append(contentsOf: globs)
            file.policy.ignoreGlobs = file.ignoreGlobs
        }
        return file
    }

    public static func parseToml(_ text: String, repoMatch: String) -> RepoPolicyFile {
        var defaultVault = "personal"
        var maxRing: TrustRing = .ring2Team
        var synapseChannel = repoMatch
        var ignoreGlobs: [String] = []
        var rawRuleDicts: [[String: String]] = []
        var currentRule: [String: String]?
        var inArrayRule = false
        var activeSection = ""
        var collectingIgnoreArray = false

        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let stripped = stripInlineComment(String(rawLine)).trimmingCharacters(in: .whitespaces)
            if stripped.isEmpty { continue }

            // Handle multi-line array continuation for ignore_globs
            if collectingIgnoreArray {
                let items = extractStringArrayItems(from: stripped)
                ignoreGlobs.append(contentsOf: items)
                if stripped.contains("]") { collectingIgnoreArray = false }
                continue
            }

            if stripped == "[[rules]]" {
                if let prev = currentRule { rawRuleDicts.append(prev) }
                currentRule = [:]
                inArrayRule = true
                activeSection = "rules"
                continue
            }

            if stripped.hasPrefix("[") && stripped.hasSuffix("]") {
                if let prev = currentRule {
                    rawRuleDicts.append(prev)
                    currentRule = nil
                }
                inArrayRule = false
                activeSection = String(stripped.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                continue
            }

            guard let eqIdx = stripped.firstIndex(of: "=") else { continue }
            let key = stripped[..<eqIdx].trimmingCharacters(in: .whitespaces)
            let val = stripped[stripped.index(after: eqIdx)...].trimmingCharacters(in: .whitespaces)

            if inArrayRule {
                currentRule?[key] = unquote(val)
                continue
            }

            guard activeSection.isEmpty || activeSection == "policy" || activeSection == "memory" else { continue }

            switch key {
            case "default_vault":
                defaultVault = unquote(val)
            case "max_ring":
                if let r = Int(unquote(val)), let ring = TrustRing(rawValue: max(0, min(3, r))) {
                    maxRing = ring
                }
            case "synapse_channel":
                synapseChannel = unquote(val)
            case "ignore_globs":
                let items = extractStringArrayItems(from: val)
                ignoreGlobs.append(contentsOf: items)
                if val.hasPrefix("[") && !val.contains("]") {
                    collectingIgnoreArray = true
                }
            default:
                break
            }
        }

        if let last = currentRule { rawRuleDicts.append(last) }

        let parsedRules: [RouteRule] = rawRuleDicts.enumerated().map { idx, d in
            let ringVal = Int(d["ring"] ?? "") ?? maxRing.rawValue
            let ring = TrustRing(rawValue: max(0, min(ringVal, maxRing.rawValue))) ?? .ring0Subconscious
            let ttl = Int(d["retention_ttl_days"] ?? "") ?? 90
            let airlock = AirlockMode(rawValue: d["airlock_mode"] ?? "") ?? .dailyReview
            let isolated = (d["isolated"]?.lowercased() == "true") || MemoryRouter.isIsolatedVault(d["vault_id"] ?? d["vault"] ?? "")
            return RouteRule(
                id: d["id"] ?? "toml_rule_\(idx + 1)",
                gitOrg: d["git_org"] ?? "",
                pathContains: d["path_contains"] ?? "",
                branch: d["branch"] ?? "",
                harness: d["harness"] ?? "",
                vaultId: d["vault_id"] ?? d["vault"] ?? defaultVault,
                ring: ring,
                retentionTtlDays: ttl,
                airlockMode: airlock,
                isolated: isolated,
                remoteUrl: d["remote_url"] ?? "",
                pathGlob: d["path_glob"] ?? d["glob"] ?? "",
                atomKind: d["atom_kind"] ?? d["kind"] ?? "",
                tag: d["tag"] ?? ""
            )
        }

        let policy = RepoPolicy(
            repoMatch: repoMatch,
            defaultVault: defaultVault,
            maxRing: maxRing,
            synapseChannel: synapseChannel,
            ignoreGlobs: ignoreGlobs
        )
        return RepoPolicyFile(policy: policy, ignoreGlobs: ignoreGlobs, rules: parsedRules)
    }

    /// Parses `.memoriesignore` using gitignore-style lines (`#` comments, blank lines ignored).
    public static func parseMemoriesIgnore(_ text: String) -> [String] {
        var globs: [String] = []
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            globs.append(trimmed)
        }
        return globs
    }

    /// Returns true if `path` is ignored by the ordered list of `.memoriesignore` patterns (supports `!negation`).
    public static func isIgnored(path: String, patterns: [String]) -> Bool {
        var ignored = false
        for raw in patterns {
            let pat = raw.trimmingCharacters(in: .whitespaces)
            guard !pat.isEmpty, !pat.hasPrefix("#") else { continue }
            if pat.hasPrefix("!") {
                let inner = String(pat.dropFirst())
                if matchesGlob(pattern: inner, path: path) {
                    ignored = false
                }
            } else if matchesGlob(pattern: pat, path: path) {
                ignored = true
            }
        }
        return ignored
    }

    /// Real gitignore-style glob matcher supporting `*`, `**`, `?`, `[abc]`, leading `/`, and trailing `/`.
    public static func matchesGlob(pattern rawPattern: String, path rawPath: String) -> Bool {
        var pattern = rawPattern.trimmingCharacters(in: .whitespaces)
        var path = rawPath.replacingOccurrences(of: "\\", with: "/")
        guard !pattern.isEmpty else { return false }

        if path.hasPrefix("./") { path = String(path.dropFirst(2)) }
        if path.hasPrefix("/") { path = String(path.dropFirst()) }

        let anchored = pattern.hasPrefix("/")
        if anchored { pattern = String(pattern.dropFirst()) }

        let dirOnly = pattern.hasSuffix("/")
        if dirOnly {
            pattern = String(pattern.dropLast())
            if !pattern.contains("/") {
                let comps = path.split(separator: "/").map(String.init)
                if comps.contains(where: { matchRegex(globToRegex(pattern), target: $0) }) {
                    return true
                }
            }
            let prefixRegex = "^" + globBodyToRegex(pattern) + "(?:/.*)?$"
            return matchRegex(prefixRegex, target: path)
        }

        // If unanchored and contains no slash, match against basename or full path
        if !anchored && !pattern.contains("/") {
            let base = (path as NSString).lastPathComponent
            let baseRegex = "^" + globBodyToRegex(pattern) + "$"
            return matchRegex(baseRegex, target: base) || matchRegex(baseRegex, target: path)
        }

        let body = globBodyToRegex(pattern)
        let fullRegex = anchored ? "^\(body)$" : "(?:^|/)\(body)$"
        return matchRegex(fullRegex, target: path)
    }

    private static func globToRegex(_ glob: String) -> String {
        "^\(globBodyToRegex(glob))$"
    }

    private static func globBodyToRegex(_ glob: String) -> String {
        let chars = Array(glob)
        var i = 0
        var out = ""
        while i < chars.count {
            let c = chars[i]
            if c == "*" {
                if i + 1 < chars.count && chars[i + 1] == "*" {
                    if i + 2 < chars.count && chars[i + 2] == "/" {
                        out += "(?:.*/)?"
                        i += 3
                    } else {
                        out += ".*"
                        i += 2
                    }
                } else {
                    out += "[^/]*"
                    i += 1
                }
            } else if c == "?" {
                out += "[^/]"
                i += 1
            } else if c == "[" {
                var j = i + 1
                if j < chars.count && chars[j] == "!" { j += 1 }
                while j < chars.count && chars[j] != "]" { j += 1 }
                if j < chars.count {
                    var inner = String(chars[(i + 1)..<j])
                    if inner.hasPrefix("!") { inner = "^" + inner.dropFirst() }
                    out += "[\(inner)]"
                    i = j + 1
                } else {
                    out += "\\["
                    i += 1
                }
            } else if ".+^$(){}|\\".contains(c) {
                out += "\\\(c)"
                i += 1
            } else {
                out.append(c)
                i += 1
            }
        }
        return out
    }

    private static func matchRegex(_ pattern: String, target: String) -> Bool {
        guard let rx = try? NSRegularExpression(pattern: pattern, options: []) else { return false }
        let range = NSRange(target.startIndex..<target.endIndex, in: target)
        return rx.firstMatch(in: target, options: [], range: range) != nil
    }

    private static func stripInlineComment(_ line: String) -> String {
        var inSingle = false
        var inDouble = false
        var escaped = false
        var result = ""
        for ch in line {
            if escaped {
                result.append(ch)
                escaped = false
                continue
            }
            if ch == "\\" && inDouble {
                result.append(ch)
                escaped = true
                continue
            }
            if ch == "\"" && !inSingle {
                inDouble.toggle()
            } else if ch == "'" && !inDouble {
                inSingle.toggle()
            } else if ch == "#" && !inSingle && !inDouble {
                break
            }
            result.append(ch)
        }
        return result
    }

    private static func unquote(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespaces)
        if (s.hasPrefix("\"") && s.hasSuffix("\"")) || (s.hasPrefix("'") && s.hasSuffix("'")) {
            return String(s.dropFirst().dropLast())
        }
        return s
    }

    private static func extractStringArrayItems(from raw: String) -> [String] {
        var s = raw.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("[") { s = String(s.dropFirst()) }
        if let end = s.firstIndex(of: "]") { s = String(s[..<end]) }
        return s.split(separator: ",").compactMap { part in
            let item = unquote(String(part))
            return item.isEmpty ? nil : item
        }
    }
}
