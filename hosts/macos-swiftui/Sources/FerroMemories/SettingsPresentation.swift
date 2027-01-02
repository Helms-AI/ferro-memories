import FerroMemoriesKit
import Foundation

/// The screen that opens at launch. It has to be a tab that people can see.
enum StartScreen {
    static func choices(visible: Set<AppPillar>) -> [AppPillar] {
        AppPillar.allCases.filter { $0.isCoreWorkspacePillar && visible.contains($0) }
    }

    static func valid(_ wanted: AppPillar, visible: Set<AppPillar>) -> AppPillar {
        choices(visible: visible).contains(wanted) ? wanted : .overview
    }
}

/// The log in sentences: who did what, and whether it worked.
struct LogPresentation {
    struct Entry: Identifiable {
        let id: String
        let time: Date
        let title: String
        let detail: String
        /// Nil if it worked.
        let failure: String?
        /// How many equal entries follow each other.
        let count: Int
    }

    let entries: [Entry]

    /// - Parameter events: the newest first
    init(_ events: [AuditEvent]) {
        var entries: [Entry] = []
        for event in events {
            let entry = Self.entry(event)
            if let last = entries.last, last.title == entry.title, last.detail == entry.detail, last.failure == entry.failure {
                entries[entries.count - 1] = Entry(id: last.id, time: last.time, title: last.title, detail: last.detail, failure: last.failure, count: last.count + 1)
            } else {
                entries.append(entry)
            }
        }
        self.entries = entries
    }

    private static func entry(_ event: AuditEvent) -> Entry {
        let who = ["desktop": "This app", "app": "This app", "CLI": "A command", "MCP": "An agent", "claude-code": "Claude Code", "codex": "Codex"][event.harness] ?? event.harness
        let action = actions[event.command] ?? Action("use", "used", event.command)
        // The command line records only whether a command ended well, which the entry already shows.
        let detail = ["Completed", "Rejected"].contains(event.detail) ? "" : event.detail
        return Entry(
            id: event.id, time: event.timestamp, title: action.sentence(who, worked: event.ok), detail: detail,
            failure: event.ok ? nil : event.errorCode == "E_SHARE_INCOMPLETE" ? "Not finished" : "Didn't work", count: 1
        )
    }

    private struct Action {
        let base: String
        let past: String
        let object: String

        init(_ base: String, _ past: String, _ object: String = "") {
            self.base = base
            self.past = past
            self.object = object
        }

        func sentence(_ who: String, worked: Bool) -> String {
            [who, worked ? past : "tried to \(base)", object].filter { !$0.isEmpty }.joined(separator: " ")
        }
    }

    private static let actions: [String: Action] = [
        "memories_status": .init("check", "checked", "the status"), "memories_search": .init("search", "searched"), "memories_fix": .init("search", "searched", "for a fix"),
        "memories_why": .init("ask", "asked", "why"), "memories_get": .init("read", "read", "a memory"), "memories_briefing": .init("ask", "asked", "for a briefing"),
        "memories_remember": .init("save", "saved", "a memory"), "memories_update": .init("edit", "edited", "a memory"), "memories_supersede": .init("replace", "replaced", "a memory"),
        "memories_confirm": .init("confirm", "confirmed", "a memory"), "memories_pin": .init("pin", "pinned", "a memory"), "memories_forget": .init("delete", "deleted", "a memory"),
        "memories_feedback": .init("rate", "rated", "a memory"), "memories_graduate": .init("make", "made", "a rule from a memory"), "memories_freshness": .init("compare", "compared", "memories with the files"),
        "memories_sync": .init("read", "read", "agent sessions"), "memories_watch": .init("watch", "watched", "agent sessions"), "memories_sleep": .init("tidy", "tidied", "up the memories"),
        "memories_hygiene": .init("check", "checked", "for noise"), "memories_tune": .init("use", "used", "the search tuning"), "memories_synapse": .init("use", "used", "sharing"),
        "memories_rules": .init("apply", "applied", "the vault rules"), "memories_route_explain": .init("test", "tested", "the vault rules"),
        "memories_help_json": .init("read", "read", "the help"), "memories_help_llms": .init("read", "read", "the help"),
        "harness_install": .init("connect", "connected", "an agent"), "harness_uninstall": .init("disconnect", "disconnected", "an agent"), "harness_rollback": .init("restore", "restored", "an agent's settings"),
        "keychain_set": .init("save", "saved", "an API key"), "keychain_delete": .init("remove", "removed", "an API key"),
    ]
}
