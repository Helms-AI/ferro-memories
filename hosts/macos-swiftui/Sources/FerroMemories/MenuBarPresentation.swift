import FerroMemoriesKit

/// The words of the menu-bar menu.
struct MenuBarPresentation: Equatable {
    let status: String
    let read: String
    let review: String

    init(memories: Int, outdated: Int, toReview: Int, isReading: Bool) {
        let total = SleepPresentation.count(memories, "memory", "memories")
        status = switch (memories, outdated) {
        case (0, _): "No memories yet"
        case (1, 0): "\(total), up to date"
        case (_, 0): "\(total), all up to date"
        default: "\(total), \(SleepPresentation.count(outdated, "needs a look", "need a look"))"
        }
        read = isReading ? "Reading agent sessions…" : "Read agent sessions now"
        review = toReview > 0 ? "Review sharing (\(toReview))" : "Review sharing"
    }
}
