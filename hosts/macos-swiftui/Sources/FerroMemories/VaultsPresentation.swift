import FerroMemoriesKit
import Foundation

/// The rules that decide how far a memory may travel, in plain words.
struct VaultsPresentation: Equatable {
    struct Rule: Equatable, Identifiable {
        let id: String
        let number: Int
        let condition: String
        let result: String
        let vault: String
        /// How many memories this rule decides.
        let memories: Int
        /// A rule above it already fits everything.
        let isNeverUsed: Bool
    }

    struct Vault: Equatable, Identifiable {
        let name: String
        let memories: Int
        var id: String { name }
        var isIsolated: Bool { MemoryRouter.isIsolatedVault(name) }
    }

    struct Answer: Equatable {
        let text: String
        let isSaved: Bool
    }

    let rules: [Rule]
    let vaults: [Vault]
    let outsideRules: Int

    init(router: MemoryRouter, atoms: [MemoryAtom], outsideRules: Int) {
        let decided = Dictionary(grouping: atoms.compactMap { try? router.placement(of: $0).ruleID }) { $0 }.mapValues(\.count)
        let firstCatchAll = router.userRules.firstIndex(where: \.isCatchAll) ?? router.userRules.count
        rules = router.userRules.enumerated().map { index, rule in
            Rule(
                id: rule.id, number: index + 1, condition: Self.condition(of: rule), result: Self.result(of: rule),
                vault: rule.isolated ? MemoryRouter.isolatedVaultID(rule.vaultId) : rule.vaultId,
                memories: decided[rule.id] ?? 0, isNeverUsed: index > firstCatchAll
            )
        }
        let stored = Dictionary(grouping: atoms, by: \.vaultId).mapValues(\.count)
        vaults = Set(stored.keys).union(rules.map(\.vault)).map { Vault(name: $0, memories: stored[$0] ?? 0) }
            .sorted { ($1.memories, $0.name) < ($0.memories, $1.name) }
        self.outsideRules = outsideRules
    }

    var headline: String {
        switch outsideRules {
        case 0: "Every memory follows your rules"
        case 1: "1 memory goes further than your rules allow"
        default: "\(outsideRules) memories go further than your rules allow"
        }
    }

    static func condition(of rule: RouteRule) -> String {
        let parts = [
            rule.pathContains.isEmpty ? nil : "files under \(rule.pathContains)",
            rule.pathGlob.isEmpty ? nil : "files that match \(rule.pathGlob)",
            rule.gitOrg.isEmpty ? nil : "projects of \(rule.gitOrg)",
            rule.remoteUrl.isEmpty ? nil : "repositories at \(rule.remoteUrl)",
            rule.branch.isEmpty ? nil : "branch \(rule.branch)",
            rule.harness.isEmpty ? nil : "memories from \(rule.harness)",
            rule.atomKind.isEmpty ? nil : "kind \(AtomKind(rawValue: rule.atomKind)?.displayName ?? rule.atomKind)",
            rule.tag.isEmpty ? nil : "tag \(rule.tag)",
        ].compactMap(\.self)
        guard let first = parts.first else { return "Everything else" }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + parts.dropFirst()).joined(separator: ", ")
    }

    static func result(of rule: RouteRule) -> String {
        let reach = RuleDraft.Reach(rule)
        if rule.isCatchAll && reach != .isolated { return "\(reach.rawValue), unless someone chooses otherwise" }
        return switch reach {
        case .isolated, .mac: reach.rawValue
        case .devices, .team, .everyone: "At most \(reach.rawValue.prefix(1).lowercased())\(reach.rawValue.dropFirst())"
        }
    }

    /// What happens to a memory about one file.
    static func answer(_ trace: RouteTrace, router: MemoryRouter) -> Answer {
        if trace.blocked {
            let reason = trace.matchedLayer == "ignore_policy" ? "The project's own file excludes this path." : "Files like this hold secrets."
            return Answer(text: "Never saved. \(reason)", isSaved: false)
        }
        if let index = router.userRules.firstIndex(where: { $0.id == trace.matchedRuleId }) {
            let condition = condition(of: router.userRules[index])
            return Answer(text: "\(result(of: router.userRules[index])). Rule \(index + 1) decides: \(condition.prefix(1).lowercased())\(condition.dropFirst()).", isSaved: true)
        }
        let audience = (TrustRing(rawValue: trace.ring) ?? .ring0Subconscious).audience
        return Answer(text: trace.matchedLayer == "in_repo_policy" ? "\(audience). The project's own file decides." : "\(audience). No rule fits.", isSaved: true)
    }
}

/// A rule while someone edits it. Conditions that the form doesn't show stay as they are.
struct RuleDraft: Equatable, Identifiable {
    var id: String { original.id }

    enum Reach: String, CaseIterable, Identifiable {
        case isolated = "This Mac only, hidden until you choose its vault"
        case mac = "This Mac only"
        case devices = "Your own devices"
        case team = "Your team"
        case everyone = "Everyone"
        var id: String { rawValue }

        init(_ rule: RouteRule) {
            if rule.isolated {
                self = .isolated
                return
            }
            self = switch rule.ring {
            case .ring0Subconscious: .mac
            case .ring1Personal: .devices
            case .ring2Team: .team
            case .ring3Ecosystem: .everyone
            }
        }

        var ring: TrustRing {
            switch self {
            case .isolated, .mac: .ring0Subconscious
            case .devices: .ring1Personal
            case .team: .ring2Team
            case .everyone: .ring3Ecosystem
            }
        }
    }

    private let original: RouteRule
    let isNew: Bool
    var folder: String
    var pattern: String
    var organisation: String
    var vault: String
    var reach: Reach

    init() {
        self.init(RouteRule(id: "rule_\(UUID().uuidString.prefix(6).lowercased())", vaultId: "personal", ring: .ring0Subconscious), isNew: true)
    }

    init(_ rule: RouteRule) { self.init(rule, isNew: false) }

    private init(_ rule: RouteRule, isNew: Bool) {
        original = rule
        self.isNew = isNew
        folder = rule.pathContains
        pattern = rule.pathGlob
        organisation = rule.gitOrg
        vault = rule.vaultId
        reach = Reach(rule)
    }

    var rule: RouteRule {
        func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        var rule = original
        rule.pathContains = clean(folder)
        rule.pathGlob = clean(pattern)
        rule.gitOrg = clean(organisation)
        rule.isolated = reach == .isolated
        rule.vaultId = rule.isolated ? MemoryRouter.isolatedVaultID(clean(vault)) : clean(vault)
        rule.ring = reach.ring
        return rule
    }

    var problem: String? {
        if rule.isCatchAll && (isNew || !original.isCatchAll) { return "Enter a folder, a pattern or an organisation." }
        return vault.trimmingCharacters(in: .whitespaces).isEmpty ? "Enter a vault." : nil
    }
}
