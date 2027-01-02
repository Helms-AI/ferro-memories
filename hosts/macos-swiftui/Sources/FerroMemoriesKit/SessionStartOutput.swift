import Foundation

/// What a start hook prints. Claude Code and Codex read exactly these fields and ignore others,
/// so the plain `briefing --json` result never reached them.
/// https://code.claude.com/docs/en/hooks and https://developers.openai.com/codex/hooks
public struct SessionStartOutput: Encodable, Sendable, Equatable {
    public struct Output: Encodable, Sendable, Equatable {
        public let hookEventName: String
        public let additionalContext: String
    }

    public let hookSpecificOutput: Output?

    public init(_ cue: PrimingCue) {
        guard !cue.cards.isEmpty else {
            hookSpecificOutput = nil
            return
        }
        let project = cue.repoSlug.isEmpty ? "this project" : cue.repoSlug
        let text = "FerroMemories has these memories about \(project). Use memories_search to read one before you rely on it.\n"
            + cue.cards.map { "- \($0)" }.joined(separator: "\n")
        hookSpecificOutput = Output(hookEventName: "SessionStart", additionalContext: text)
    }

    /// Nil when there is nothing to tell the agent.
    public var json: String? {
        guard hookSpecificOutput != nil else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(self)).map { String(decoding: $0, as: UTF8.self) }
    }
}
