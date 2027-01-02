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

/// When the memories last slept and faded. Every process reads the same clock.
public struct SleepClock: Codable, Sendable, Equatable {
    public internal(set) var lastRun: Date?
    /// What the last sleep did. Older versions did not store it.
    public internal(set) var lastReport: SleepReport?
    var lastFaded: Date?

    public init() {}

    private static let day: TimeInterval = 86_400

    /// The days that memories must fade for, whatever the number of sleeps. Counts whole days only, and starts at the first sleep.
    mutating func daysToFade(until now: Date) -> Double {
        guard let last = lastFaded else {
            lastFaded = now
            return 0
        }
        let days = now.timeIntervalSince(last) / Self.day
        guard days >= 1 else { return 0 }
        lastFaded = now
        return days
    }
}

extension MemoryAtom {
    /// A memory goes only after this many days without use, and only when the files it cites are gone.
    public static let daysUnused = 180

    func isUnused(now: Date) -> Bool {
        !pinned && corroborationCount < 2 && freshness == .orphaned
            && now.timeIntervalSince(max(createdAt, lastRecalledAt)) > Double(Self.daysUnused) * 86_400
    }

    /// Two memories are copies only when everything a reader sees, and everyone who may read it, is the same.
    func isCopy(of other: MemoryAtom) -> Bool {
        sharesSameContent(as: other) && body == other.body && repoSlug == other.repoSlug && citedPaths == other.citedPaths && errorSig == other.errorSig
            && supersededBy == other.supersededBy
    }
}
