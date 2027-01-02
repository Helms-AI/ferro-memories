import FerroMemoriesKit

/// What the home screen shows: the briefing, and the memories with the ones that need a look first.
struct HomePresentation: Equatable {
    struct Group: Equatable, Identifiable {
        let title: String
        let needsLook: Bool
        let atoms: [MemoryAtom]
        var id: String { title }
    }

    /// One line of the briefing. `atomID` is nil when the memory isn't in the list, such as one from another project.
    struct BriefingCard: Equatable {
        let title: String
        let atomID: String?
        let needsLook: Bool
    }

    /// The list as one sequence. Separate lists would keep drawing the old text of a row that changes group.
    enum Entry: Equatable, Identifiable {
        case heading(title: String, count: Int, needsLook: Bool)
        case memory(MemoryAtom)

        var id: String {
            switch self {
            case let .heading(title, _, _): title
            case let .memory(atom): atom.id
            }
        }
    }

    var entries: [Entry] {
        groups.flatMap { group in
            [.heading(title: group.title, count: group.atoms.count, needsLook: group.needsLook)] + group.atoms.map(Entry.memory)
        }
    }

    let groups: [Group]
    let briefing: [BriefingCard]
    let selected: MemoryAtom?

    init(atoms: [MemoryAtom], cue: PrimingCue, selectedID: String?) {
        let groups = [
            Group(title: "Needs a look", needsLook: true, atoms: atoms.filter { $0.attentionReason != nil }),
            Group(title: "Up to date", needsLook: false, atoms: atoms.filter { $0.attentionReason == nil }),
        ].filter { !$0.atoms.isEmpty }
        self.groups = groups
        selected = atoms.first { $0.id == selectedID } ?? groups.first?.atoms.first
        briefing = cue.cards.map { card in
            // A card reads "[Kind · freshness] Title".
            let title = card.range(of: "] ").map { String(card[$0.upperBound...]) } ?? card
            let atom = atoms.first { $0.title == title }
            return BriefingCard(title: title, atomID: atom?.id, needsLook: atom?.attentionReason != nil)
        }
    }

    func headline(project: String?) -> String {
        let agent = project.map { "The next agent in \($0)" } ?? "Your next agent"
        return switch briefing.count {
        case 0: "\(agent) starts without any memories"
        case 1: "\(agent) starts with this memory"
        default: "\(agent) starts with these \(briefing.count) memories"
        }
    }
}

extension MemoryAtom {
    /// Why someone should check this memory, or nil when nothing it relies on has changed.
    var attentionReason: String? {
        switch freshness {
        case .fresh, .aged: return nil
        case .drifted: return files(oneVerb: "has changed", manyVerb: "have changed")
        case .orphaned:
            return supersededBy == nil ? files(oneVerb: "was deleted", manyVerb: "were deleted") : "A newer memory replaced it"
        }
    }

    /// A person can confirm a memory whose file changed. When the file is gone, it needs an edit instead.
    var canConfirm: Bool { freshness == .drifted }

    /// The edit form shows the summary only. The body follows it, unless the memory has a longer text of its own.
    func edited(summary newSummary: String) -> MemoryAtom {
        var copy = self
        if body == summary { copy.body = newSummary }
        copy.summary = newSummary
        return copy
    }

    var useText: String {
        switch recallCount {
        case 0: "Not yet"
        case 1: "Once"
        case 2: "Twice"
        default: "\(recallCount) times"
        }
    }

    private func files(oneVerb: String, manyVerb: String) -> String {
        guard citedPaths.count > 1 else { return "The file it cites \(oneVerb)" }
        let count = max(1, driftedFileCount)
        return "\(count) of the \(citedPaths.count) files it cites \(count == 1 ? oneVerb : manyVerb)"
    }
}

extension AtomKind {
    var displayName: String {
        switch self {
        case .decision: "Decision"
        case .gotcha: "Trap"
        case .fixPlaybook: "Fix"
        case .architecture: "Architecture"
        case .preference: "Preference"
        case .openThread: "Open question"
        }
    }
}

extension TrustRing {
    /// How far a memory may travel, in plain words.
    var audience: String {
        switch self {
        case .ring0Subconscious: "This Mac only"
        case .ring1Personal: "Your own devices"
        case .ring2Team: "Your team"
        case .ring3Ecosystem: "Everyone"
        }
    }
}
