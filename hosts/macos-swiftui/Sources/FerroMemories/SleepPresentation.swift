import FerroMemoriesKit
import Foundation

/// What sleep did while nobody watched, and what can still be undone.
struct SleepPresentation: Equatable {
    struct Removed: Equatable, Identifiable {
        let atom: MemoryAtom
        let reason: String
        var id: String { atom.id }
        var title: String { atom.title }

        init(_ record: QuarantinedAtomRecord) {
            atom = record.atom
            reason = switch record.patternSignature {
            case "unused": "Its file is gone and nobody used it for \(MemoryAtom.daysUnused) days"
            case "exact_copy": "It was stored twice"
            case "near_duplicate": "Another memory says almost the same"
            case "user_feedback": "It was marked as noise"
            default: "It looks like noise from a session"
            }
        }
    }

    struct Learned: Equatable, Identifiable {
        let id: String
        let text: String
        let detail: String
        let at: Date
    }

    let lastRun: Date?
    let removed: [Removed]
    let selected: Removed?
    let learned: [Learned]
    /// Sessions that were read without a new memory, in one sentence.
    let quiet: String?
    private let report: SleepReport?

    init(clock: SleepClock, setAside: [QuarantinedAtomRecord], events: [IngestEvent], selectedID: String?) {
        lastRun = clock.lastRun
        report = clock.lastReport
        removed = setAside.map(Removed.init)
        selected = removed.first { $0.id == selectedID }
        learned = events.filter { $0.fixesPromoted > 0 }.map { event in
            Learned(
                id: event.id,
                text: "\(Self.count(event.fixesPromoted, "memory", "memories")) from \(Self.agentName(event.harnessId))",
                detail: [event.repoSlug, "\(Self.count(event.linesRead, "line", "lines")) read"].filter { !$0.isEmpty }.joined(separator: ", "),
                at: event.timestamp
            )
        }
        let others = events.count - learned.count
        quiet = others == 0 ? nil : "\(Self.count(others, learned.isEmpty ? "reading" : "more reading", learned.isEmpty ? "readings" : "more readings")) taught nothing new."
    }

    var headline: String {
        switch removed.count {
        case 0: lastRun == nil ? "No sleep yet" : "Nothing is set aside"
        case 1: "1 memory is set aside. You can bring it back."
        default: "\(removed.count) memories are set aside. You can bring them back."
        }
    }

    var lastSleep: String {
        guard lastRun != nil else { return "Sleep tidies your memories while you are away." }
        return report.map(Self.summary) ?? ""
    }

    static func summary(of report: SleepReport) -> String {
        var done: [String] = []
        if report.atomsPruned > 0 { done.append("set aside \(count(report.atomsPruned, "memory", "memories"))") }
        if report.airlockStaged > 0 { done.append("offered \(count(report.airlockStaged, "memory", "memories")) for sharing") }
        if report.duplicatesFolded > 0 { done.append("folded \(count(report.duplicatesFolded, "copy", "copies"))") }
        return done.isEmpty ? "It changed nothing." : "It \(done.formatted(.list(type: .and).locale(Locale(identifier: "en_GB"))))."
    }

    static func count(_ number: Int, _ one: String, _ many: String) -> String { "\(number) \(number == 1 ? one : many)" }

    private static func agentName(_ id: String) -> String {
        switch id.lowercased() {
        case "claude", "claude-code": "Claude Code"
        case "codex": "Codex"
        case "gemini", "gemini-cli": "Gemini CLI"
        case "opencode": "OpenCode"
        case "antigravity": "Antigravity"
        case "cursor": "Cursor"
        default: id
        }
    }
}

extension SleepScheduleMode {
    var title: String {
        switch self {
        case .idleOnAC: "When the Mac is idle and charging"
        case .deterministicOnly: "When the Mac is idle, also on battery"
        case .nightly0200: "Every night at 2:00"
        case .manualOnly: "Only when I start it"
        }
    }

    var note: String {
        switch self {
        case .idleOnAC, .deterministicOnly: "Idle means five minutes without input. There are at least 30 minutes between two sleeps."
        case .nightly0200: "The Mac must be awake then."
        case .manualOnly: "Memories are still collected from your agents."
        }
    }
}
