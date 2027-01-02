import FerroMemoriesKit
import Foundation

/// What the Agents screen says: which agents use the memory, and what connecting one changes.
struct AgentsPresentation {
    struct Found {
        let id: String
        let name: String
        let connection: AgentConnection
        let files: [AgentConnectionFile]
    }

    enum State {
        case connected, incomplete, notConnected

        var label: String {
            switch self {
            case .connected: return "Connected"
            case .incomplete: return "Needs an update"
            case .notConnected: return "Not connected"
            }
        }
    }

    struct File: Equatable {
        let path: String
        let purpose: String
    }

    struct Agent: Identifiable {
        let id: String
        let name: String
        let state: State
        let detail: String
        let files: [File]

        /// Nil if there is nothing left to do.
        var action: String? {
            switch state {
            case .connected: return nil
            case .incomplete: return "Update"
            case .notConnected: return "Connect"
            }
        }

        /// What happens after connecting, if the person has to do something.
        var hint: String? { id == "codex" ? "\(name) asks you once whether it may run the briefing." : nil }
    }

    let agents: [Agent]
    let selected: Agent?
    let searchNote: String

    init(found: [Found], selectedID: String?, home: URL, modelIsReady: Bool) {
        agents = found.map { Self.agent($0, home: home) }
        selected = agents.first { $0.id == selectedID } ?? agents.first
        searchNote = modelIsReady
            ? "Apple's models on this Mac also find memories by what they mean."
            : "Search works by words. To find memories by what they mean, it needs macOS 26 and Apple Intelligence turned on."
    }

    var headline: String {
        let connected = agents.filter { $0.state != .notConnected }.count
        switch (connected, agents.count) {
        case (_, 0): return "No agents found on this Mac"
        case (0, _): return "No agent uses your memory yet"
        case (1, 1): return "Your agent uses your memory"
        case (2, 2): return "Both agents use your memory"
        case let (some, all) where some == all: return "All \(all) agents use your memory"
        case let (some, all): return "\(some) of \(all) agents \(some == 1 ? "uses" : "use") your memory"
        }
    }

    private static func agent(_ found: Found, home: URL) -> Agent {
        let state = state(of: found.connection)
        return Agent(
            id: found.id, name: found.name, state: state, detail: detail(found.connection, state),
            files: found.files.map { File(path: shortened($0.url.path, home: home.path), purpose: purpose($0.role, found.name)) }
        )
    }

    private static func state(of connection: AgentConnection) -> State {
        guard connection.present.contains(.memory) else { return .notConnected }
        return connection.missing.isEmpty ? .connected : .incomplete
    }

    private static func detail(_ connection: AgentConnection, _ state: State) -> String {
        switch state {
        case .notConnected: return "Can't read or save memories"
        case .connected:
            return connection.present.contains(.startBriefing) ? "Starts each session with a briefing" : "Asks for memories when it needs them"
        case .incomplete:
            return connection.missing.contains(.startBriefing)
                ? "The briefing at the start of a session is missing"
                : "The guide that says when to use memories is missing"
        }
    }

    private static func purpose(_ role: AgentConnectionFile.Role, _ name: String) -> String {
        switch role {
        case .server: return "Lets \(name) read and save memories"
        case .guide: return "Tells \(name) when to use them"
        case .briefingScript: return "Writes the briefing"
        case .briefingHook: return "Runs it at the start of a session"
        }
    }

    private static func shortened(_ path: String, home: String) -> String {
        path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }
}
