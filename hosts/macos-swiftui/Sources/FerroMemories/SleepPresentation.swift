import FerroMemoriesKit
import Foundation

/// What sleep did while nobody watched, and what can still be undone.
struct SleepPresentation: Equatable {
    struct Removed: Equatable, Identifiable {
        let atom: MemoryAtom
        let daysLeft: Int
        var id: String { atom.id }
        var title: String { atom.title }
        var timeLeft: String { daysLeft == 1 ? "1 day left" : "\(daysLeft) days left" }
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
    private let removedLast: Int
    private let offered: Int
    private let folded: Int

    init(log: SleepLog, events: [IngestEvent], selectedID: String?, now: Date = Date()) {
        lastRun = log.lastRun
        removed = log.removed.map { entry in
            let days = now.timeIntervalSince(entry.removedAt) / 86_400
            return Removed(atom: entry.atom, daysLeft: max(0, Int((Double(SleepLog.daysKept) - days).rounded(.up))))
        }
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
        removedLast = log.removed.count { $0.removedAt == log.lastRun }
        offered = log.offered.count
        folded = log.folded.count
    }

    var headline: String {
        guard lastRun != nil else { return "No sleep yet" }
        switch removed.count {
        case 0: return "Nothing was removed"
        case 1: return "Sleep removed 1 memory. You can bring it back."
        default: return "Sleep removed \(removed.count) memories. You can bring them back."
        }
    }

    var lastSleep: String {
        guard lastRun != nil else { return "Sleep tidies your memories while you are away." }
        var done: [String] = []
        if removedLast > 0 { done.append("removed \(Self.count(removedLast, "memory", "memories"))") }
        if offered > 0 { done.append("offered \(Self.count(offered, "memory", "memories")) for sharing") }
        if folded > 0 { done.append("folded \(Self.count(folded, "copy", "copies"))") }
        return done.isEmpty ? "It changed nothing." : "It \(done.formatted(.list(type: .and).locale(Locale(identifier: "en_GB"))))."
    }

    private static func count(_ number: Int, _ one: String, _ many: String) -> String { "\(number) \(number == 1 ? one : many)" }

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
