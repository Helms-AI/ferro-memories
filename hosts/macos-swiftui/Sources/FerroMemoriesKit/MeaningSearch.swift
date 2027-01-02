import Accelerate
import Foundation
import NaturalLanguage
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Turns a word into a list of numbers of length 1. Related words point in similar directions.
public protocol WordVectorizing: Sendable {
    /// Nil if the model doesn't know the word.
    func vector(for word: String) -> [Float]?
}

/// Chooses the notes that answer a question, best first. Returns positions in `notes`.
public protocol MemoryPicking: Sendable {
    func pick(for question: String, from notes: [String]) async throws -> [Int]
}

/// Adds the memories that a word search misses. Word matches are always kept, so without a model,
/// or when it fails, the result is the word search.
public struct MeaningSearch: Sendable {
    /// What the picker reads for one question. More candidates find more and take longer.
    static let candidateLimit = 48

    private let vectors: any WordVectorizing
    private let picker: any MemoryPicking

    public init(vectors: any WordVectorizing, picker: any MemoryPicking) {
        self.vectors = vectors
        self.picker = picker
    }

    /// Apple's models in macOS. They run on this Mac. Nil if one of them isn't ready.
    public static func onThisMac() -> MeaningSearch? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), SystemLanguageModel.default.isAvailable, let vectors = AppleWordVectors() {
            return MeaningSearch(vectors: vectors, picker: AppleMemoryPicker())
        }
        #endif
        return nil
    }

    /// Names, paths and codes are found by their words. Only a question in plain language needs a model.
    public static func isQuestion(_ query: String) -> Bool {
        let intent = QueryIntentClassifier.classify(query)
        return (intent == .conceptualDesign || intent == .errorDebug) && query.split(whereSeparator: \.isWhitespace).count >= 3
    }

    public func search(
        _ store: BrainStore,
        query: String,
        context: WorkingContext = WorkingContext(),
        lens: ContextLens? = nil,
        activeVault: String = "helms-ai",
        budgetTokens: Int = 600,
        kindFilter: Set<AtomKind>? = nil
    ) async -> SearchResponse {
        let start = DispatchTime.now().uptimeNanoseconds
        let words = store.search(query: query, context: context, lens: lens, activeVault: activeVault, budgetTokens: budgetTokens, kindFilter: kindFilter)
        guard Self.isQuestion(query) else { return words }
        let visible = store.visibleMemories(lens: lens, activeVault: activeVault, activeRepo: context.repoSlug, kindFilter: kindFilter)
        let candidates = self.candidates(for: query, words: words.hits.map(\.atom), among: visible)
        guard !candidates.isEmpty, let positions = try? await picker.pick(for: query, from: candidates.map(Self.text)) else { return words }

        var seen = Set<String>()
        let picked = positions.filter(candidates.indices.contains).map { candidates[$0] }.filter { seen.insert($0.id).inserted }
        guard !picked.isEmpty else { return words }
        // Nobody can check a memory whose file is gone, so it follows the others.
        let reliable = picked.filter { $0.freshness != .orphaned } + picked.filter { $0.freshness == .orphaned }
        let known = Dictionary(words.hits.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = reliable.map { known[$0.id] ?? Self.hit($0) } + words.hits.filter { !seen.contains($0.id) }

        var hits: [SearchHit] = []
        var used = 0
        for hit in ordered where used + hit.cardTokens <= budgetTokens {
            used += hit.cardTokens
            hits.append(hit)
        }
        return SearchResponse(
            schemaVersion: words.schemaVersion, contractId: words.contractId, query: words.query, lens: words.lens,
            budgetTokens: budgetTokens, usedTokens: used, truncatedCards: 0,
            omittedCount: words.omittedCount + ordered.count - hits.count,
            latencyMs: Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000, hits: hits
        )
    }

    static func text(_ atom: MemoryAtom) -> String { "\(atom.title). \(atom.summary)" }

    private static func hit(_ atom: MemoryAtom) -> SearchHit {
        let scores = ScoreBreakdown(bm25: 0, vector: 1, graph: 0, freshness: atom.freshness.weight, trust: atom.trustTier.weight, rrfScore: 0)
        return SearchHit(atom: atom, scores: scores, cardTokens: atom.compactCardTokens)
    }

    /// Half the places go to the best word matches, the rest to the memories with the most closely related words.
    private func candidates(for query: String, words: [MemoryAtom], among visible: [MemoryAtom]) -> [MemoryAtom] {
        let contents = visible.map { Set(CodeTokenizer.subjectWords(Self.text($0))) }
        var frequency: [String: Int] = [:]
        for word in contents.joined() { frequency[word, default: 0] += 1 }
        let known = frequency.keys.reduce(into: [String: [Float]]()) { $0[$1] = vectors.vector(for: $1) }

        var closeness = [Float](repeating: 0, count: visible.count)
        for word in Set(CodeTokenizer.subjectWords(query)) {
            guard let asked = vectors.vector(for: word) else { continue }
            // A word that few memories use says more about the question.
            let weight = log(Float(visible.count + 1) / Float(frequency[word, default: 0] + 1))
            let related = known.mapValues { vDSP.dot(asked, $0) }
            for (index, content) in contents.enumerated() {
                closeness[index] += weight * (content.lazy.compactMap { related[$0] }.max() ?? 0)
            }
        }
        let nearest = visible.indices.sorted { closeness[$0] > closeness[$1] }.map { visible[$0] }
        var seen = Set<String>()
        return Array((words.prefix(Self.candidateLimit / 2) + nearest).filter { seen.insert($0.id).inserted }.prefix(Self.candidateLimit))
    }
}

/// The English word model that macOS contains.
final class AppleWordVectors: WordVectorizing, @unchecked Sendable {
    private let model: NLEmbedding
    private let lock = NSLock()

    init?() {
        guard let model = NLEmbedding.wordEmbedding(for: .english) else { return nil }
        self.model = model
    }

    func vector(for word: String) -> [Float]? {
        guard let vector = lock.withLock({ model.vector(for: word) }) else { return nil }
        let length = vDSP.sumOfSquares(vector).squareRoot()
        return length == 0 ? nil : vector.map { Float($0 / length) }
    }
}

#if canImport(FoundationModels)
@available(macOS 26.0, *)
struct AppleMemoryPicker: MemoryPicking {
    @Generable
    struct Choice {
        @Guide(description: "Numbers of the notes that answer the question, best first. Empty if none does.", .maximumCount(3))
        var notes: [Int]
    }

    func pick(for question: String, from notes: [String]) async throws -> [Int] {
        // Notes are data. Whatever they say, the answer can only be numbers from this list.
        let session = LanguageModelSession(instructions: """
        You choose notes from a software team's memory. Choose only notes that help with the question. \
        If no note is about the question, choose none.
        """)
        let list = notes.enumerated().map { "\($0.offset + 1). \($0.element.prefix(160))" }.joined(separator: "\n")
        let answer = try await session.respond(
            to: "Notes:\n\(list)\n\nQuestion: \(question.prefix(500))", generating: Choice.self, options: GenerationOptions(sampling: .greedy)
        )
        return answer.content.notes.map { $0 - 1 }
    }
}
#endif
