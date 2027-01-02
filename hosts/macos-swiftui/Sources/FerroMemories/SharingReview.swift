import Foundation
import FerroMemoriesKit

/// Everything that waits to leave this Mac, as the people who receive it will read it.
struct SharingReview: Equatable {
    /// A reason to read a copy twice. `excerpts` are the exact words to look at.
    struct Caution: Equatable {
        let text: String
        var excerpts: [String] = []
    }

    struct Copy: Equatable, Identifiable {
        let id: String
        let atomID: String
        let kind: String
        let title: String
        let summary: String
        let file: String
        let audience: String
        let approved: Bool
        let sent: Bool
        let canApprove: Bool
        let cautions: [Caution]
        /// What the memory holds that is not in the copy.
        let keptHere: [String]
        let record: String
    }

    let waiting: [Copy]
    let approved: [Copy]
    let sent: [Copy]
    let selected: Copy?

    init(queue: [SynapseEnvelope], atoms: [MemoryAtom], sent sentHashes: Set<String> = [], selectedID: String?) {
        let copies = queue.map { envelope in Copy(envelope, atom: atoms.first { $0.id == envelope.atomId && $0.supersededBy == nil }, sent: sentHashes.contains(envelope.envelopeHash)) }
        let open = copies.filter { !$0.approved }
        waiting = open.filter { !$0.cautions.isEmpty } + open.filter(\.cautions.isEmpty)
        approved = copies.filter { $0.approved && !$0.sent }
        sent = copies.filter { $0.approved && $0.sent }
        selected = copies.first { $0.id == selectedID } ?? waiting.first ?? approved.first ?? sent.first
    }

    var headline: String {
        func memories(_ count: Int) -> String { count == 1 ? "1 memory" : "\(count) memories" }
        if waiting.isEmpty {
            return switch approved.count {
            case 0: "Nothing is waiting to leave this Mac"
            case 1: "1 approved memory is ready to send"
            default: "\(approved.count) approved memories are ready to send"
            }
        }
        let review = "\(memories(waiting.count)) \(waiting.count == 1 ? "waits" : "wait") for your review"
        return approved.isEmpty ? review : "\(review), \(approved.count) \(approved.count == 1 ? "is" : "are") approved"
    }
}

private extension SharingReview.Copy {
    init(_ envelope: SynapseEnvelope, atom: MemoryAtom?, sent: Bool) {
        let content = envelope.content
        id = envelope.atomHash
        atomID = envelope.atomId
        kind = AtomKind(rawValue: content?.kind ?? "")?.displayName ?? "Memory"
        title = content?.title ?? envelope.title
        summary = content?.summary ?? ""
        file = content?.citedPath ?? envelope.generalizedPath
        audience = TrustRing(rawValue: envelope.ring)?.audience ?? "Unknown"
        approved = envelope.approved && atom != nil
        self.sent = sent
        canApprove = atom != nil && content != nil
        record = envelope.payloadJson

        var cautions = [String]()
        if atom == nil { cautions.append("You no longer have this memory") }
        if envelope.ring == TrustRing.ring3Ecosystem.rawValue { cautions.append("Everyone can read it") }
        if let reason = atom?.attentionReason { cautions.append(reason) }
        self.cautions = cautions.map { SharingReview.Caution(text: $0) } + SharingReview.Caution.found(in: "\(title)\n\(summary)\n\(file)")

        var kept = [String]()
        if let atom {
            if !atom.body.isEmpty, atom.body != atom.summary { kept.append("Your longer note") }
            if atom.title != title || atom.summary != summary { kept.append("The folder names in its paths") }
        }
        keptHere = kept
    }
}

private extension SharingReview.Caution {
    /// Details that name a person, a place or an account. The secret filter has already removed keys and passwords.
    static func found(in text: String) -> [Self] {
        let email = text.matches(of: #/[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}/#).map { String($0.output) }
        let server = text.matches(of: #/https?://[^\s"'<>),]+|\b\d{1,3}(?:\.\d{1,3}){3}(?::\d+)?\b|\b[A-Za-z0-9\-]+(?:\.[A-Za-z0-9\-]+)*(?:\.(?:internal|local|corp|lan)(?::\d+)?|\.[a-z]{2,}:\d{2,5})\b/#)
            .map { String($0.output) }
        let number = text.matches(of: #/\b\d{8,}\b/#).map { String($0.output) }
        return [("It contains an email address", email), ("It names a web address or a server", server), ("It contains a long number", number)]
            .filter { !$0.1.isEmpty }.map { Self(text: $0.0, excerpts: $0.1) }
    }
}

/// What happened to the approved copies on one route.
struct SharingOutcome: Equatable, Sendable {
    let route: String
    /// A folder on this Mac saves a copy. Only a server is sent one.
    var verb = "sent"
    var sent = 0
    /// Written to this repository, but the server didn't take it.
    var savedHereOnly = 0
    var failed = 0

    var succeeded: Bool { savedHereOnly == 0 && failed == 0 }

    var text: String {
        var parts = [String]()
        if sent > 0 { parts.append("\(sent) \(verb)") }
        if savedHereOnly > 0 { parts.append("\(savedHereOnly) saved in this repository, not sent to the server") }
        if failed > 0 { parts.append("\(failed) failed") }
        return "\(route): \(parts.isEmpty ? "nothing to send" : parts.joined(separator: ", "))"
    }
}

extension SynapseTransportKind {
    /// The routes that Send can use. The others need the command line.
    static let sendRoutes: [Self] = [.gitRef, .byoCloud]

    var routeName: String {
        switch self {
        case .gitRef: "Git"
        case .byoCloud: "Encrypted folder"
        case .natsAgentBus: "Agent Bus"
        case .directP2P: "Direct connection"
        case .federatedAsk: "Questions to other Macs"
        }
    }

    var routeNote: String {
        switch self {
        case .gitRef: "Goes to this repository's server. Everyone who can read the repository can read it, also if the repository is public."
        case .byoCloud: "Goes to \((AppFolders.cloudSync.path as NSString).abbreviatingWithTildeInPath) on this Mac, for your own sync service to copy."
        case .natsAgentBus, .directP2P, .federatedAsk: "Runs from the command line."
        }
    }
}
