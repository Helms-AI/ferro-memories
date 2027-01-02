import FerroMemoriesKit
import Foundation

/// What an agent gets for a question, and why.
struct SearchPresentation: Equatable {
    struct Result: Equatable, Identifiable {
        var id: String { atom.id }
        let atom: MemoryAtom
        let tokens: Int
        /// Where the words of the question were found, one sentence each.
        let reasons: [String]
    }

    let question: String
    let given: [Result]
    let leftOut: [Result]
    let selected: Result?
    /// Words of the question that no memory contains.
    let missing: [String]
    private let usedTokens: Int
    private let budgetTokens: Int
    private let elsewhere: Int
    private let isLooking: Bool

    var isAsking: Bool { !question.isEmpty }

    /// - Parameters:
    ///   - given: the answer that fits in `budget` tokens
    ///   - matches: every memory that matches, without a budget
    ///   - elsewhere: how many more match outside the chosen lens
    ///   - isLooking: whether memories with the same meaning may still arrive
    init(question: String, given: [SearchHit], budget: Int, matches: [SearchHit], elsewhere: Int, selectedID: String?, isLooking: Bool = false) {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        func result(_ hit: SearchHit) -> Result {
            Result(atom: hit.atom, tokens: hit.cardTokens, reasons: Self.reasons(question, for: hit.atom))
        }
        let givenIDs = Set(given.map(\.id))
        self.question = question
        self.given = given.map(result)
        leftOut = matches.filter { !givenIDs.contains($0.id) }.map(result)
        let all = self.given + leftOut
        selected = all.first { $0.id == selectedID } ?? all.first
        let text = all.map { Self.places($0.atom).map(\.text).joined(separator: " ") }.joined(separator: " ")
        let found = Set(CodeTokenizer.sharedWords(question, in: text))
        missing = CodeTokenizer.subjectWords(question).filter { !found.contains($0) }
        usedTokens = given.reduce(0) { $0 + $1.cardTokens }
        budgetTokens = budget
        self.elsewhere = elsewhere
        self.isLooking = isLooking
    }

    var headline: String {
        guard isAsking else { return "Ask what an agent would ask" }
        switch given.count {
        case 0: return "An agent that asks this gets nothing"
        case 1: return "An agent that asks this gets 1 memory"
        default: return "An agent that asks this gets \(given.count) memories"
        }
    }

    var note: String {
        guard isAsking else { return "You see the same memories, in the same order, as your agents." }
        return isLooking ? wordNote + " Looking for the same meaning…" : wordNote
    }

    private var wordNote: String {
        if given.isEmpty, leftOut.isEmpty {
            return elsewhere == 0
                ? "No memory matches this question\(isLooking ? " yet" : "")."
                : elsewhere == 1 ? "1 memory outside this lens matches." : "\(elsewhere) memories outside this lens match."
        }
        let used = "\(usedTokens) of \(budgetTokens) tokens used."
        switch leftOut.count {
        case 0: return used
        case 1: return used + " 1 more matches, but doesn't fit."
        default: return used + " \(leftOut.count) more match, but don't fit."
        }
    }

    var canWiden: Bool { given.isEmpty && leftOut.isEmpty && elsewhere > 0 }

    private static func places(_ atom: MemoryAtom) -> [(name: String, text: String)] {
        [("title", atom.title), ("summary", atom.summary), ("error", atom.errorSig), ("file name", atom.citedPaths.joined(separator: " "))]
    }

    private static func reasons(_ question: String, for atom: MemoryAtom) -> [String] {
        let found = places(atom).compactMap { place -> String? in
            let words = CodeTokenizer.sharedWords(question, in: place.text).map { "“\($0)”" }
            guard !words.isEmpty else { return nil }
            return "\(words.formatted(.list(type: .and).locale(Locale(identifier: "en_GB")))) \(words.count == 1 ? "is" : "are") in the \(place.name)"
        }
        guard found.isEmpty, MeaningSearch.isQuestion(question) else { return found }
        return ["It shares no word with the question. Apple's model on this Mac chose it for its meaning."]
    }

    /// The words of `text` that answer the question.
    static func marks(_ question: String, in text: String) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .byWords) { word, range, _, _ in
            if let word, !CodeTokenizer.sharedWords(question, in: word).isEmpty { found.append(range) }
        }
        return found
    }

    /// The same question on the command line.
    static func command(question: String, budget: Int, lens: ContextLens) -> String {
        "ferro-memories search --query '\(question.replacingOccurrences(of: "'", with: #"'\''"#))' --lens \(lens.rawValue) --budget-tokens \(budget)"
    }
}
