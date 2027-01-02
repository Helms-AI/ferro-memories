import Foundation

/// What a sleep may do. Both follow the person's settings.
public struct SleepOptions: Sendable, Equatable {
    public let removesUnused: Bool
    public let offersToShare: Bool

    public init(removesUnused: Bool = true, offersToShare: Bool = true) {
        self.removesUnused = removesUnused
        self.offersToShare = offersToShare
    }
}

/// What the last sleep did, and what can still be brought back. Every process reads the same log.
public struct SleepLog: Codable, Sendable, Equatable {
    public struct Removed: Codable, Sendable, Equatable, Identifiable {
        public var id: String { atom.id }
        public let atom: MemoryAtom
        public let removedAt: Date
    }

    public internal(set) var lastRun: Date?
    /// Titles of the memories that the last sleep offered for sharing.
    public internal(set) var offered: [String] = []
    /// Titles that were stored twice, and are now stored once.
    public internal(set) var folded: [String] = []
    /// Removed in the last `daysKept` days, newest first.
    public internal(set) var removed: [Removed] = []
    var lastFaded: Date?

    public init() {}

    public static let daysKept = 30
    /// A memory goes only after this many days without use, and only when the files it cites are gone.
    public static let daysUnused = 180

    private static let day: TimeInterval = 86_400

    static func isUnused(_ atom: MemoryAtom, now: Date) -> Bool {
        !atom.pinned && atom.corroborationCount < 2 && atom.freshness == .orphaned
            && now.timeIntervalSince(max(atom.createdAt, atom.lastRecalledAt)) > Double(daysUnused) * day
    }

    /// How much a memory's weight fades until `now`: a quarter in 30 days, whatever the number of sleeps.
    mutating func fade(until now: Date) -> Double {
        guard let last = lastFaded else {
            lastFaded = now
            return 1
        }
        let days = now.timeIntervalSince(last) / Self.day
        guard days >= 1 else { return 1 }
        lastFaded = now
        return pow(0.75, days / 30)
    }

    mutating func forgetOldRemovals(now: Date) {
        removed.removeAll { now.timeIntervalSince($0.removedAt) > Double(Self.daysKept) * Self.day }
    }
}

extension MemoryAtom {
    /// Two memories are copies only when everything a reader sees, and everyone who may read it, is the same.
    func isCopy(of other: MemoryAtom) -> Bool {
        sharesSameContent(as: other) && body == other.body && citedPaths == other.citedPaths && errorSig == other.errorSig && repoSlug == other.repoSlug
            && supersededBy == other.supersededBy
    }
}
