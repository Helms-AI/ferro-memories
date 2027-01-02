import Foundation
import NaturalLanguage
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Turns a text into a list of numbers. Similar texts get similar numbers.
public protocol TextVectorizing: Sendable {
    /// Names the exact model. Vectors of different models can't be compared.
    var id: String { get }
    func vector(for text: String) -> [Float]?
}

/// Chooses the notes that answer a question, best first. Returns positions in `notes`.
public protocol MemoryPicking: Sendable {
    func pick(for question: String, from notes: [String]) async throws -> [Int]
}

/// Adds the memories that a word search misses. Word matches are always kept, so without a model,
/// or when it fails, the result is the word search.
public struct MeaningSearch: Sendable {
    /// What the picker reads for one question. More candidates find more and take longer.
    static let candidateLimit = 24
    /// New vectors per search. The rest follow with the next searches.
    static let newVectorLimit = 150

    private let vectors: any TextVectorizing
    private let picker: any MemoryPicking

    public init(vectors: any TextVectorizing, picker: any MemoryPicking) {
        self.vectors = vectors
        self.picker = picker
    }

    /// Apple's models in macOS. They run on this Mac. Nil if one of them isn't ready.
    public static func onThisMac() -> MeaningSearch? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), SystemLanguageModel.default.isAvailable, let vectors = AppleTextVectors() {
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
        let candidates = self.candidates(for: query, words: words.hits.map(\.atom), among: visible, in: store)
        guard !candidates.isEmpty, let positions = try? await picker.pick(for: query, from: candidates.map(Self.text)) else { return words }

        var seen = Set<String>()
        let picked = positions.filter(candidates.indices.contains).map { candidates[$0] }.filter { seen.insert($0.id).inserted }
        guard !picked.isEmpty else { return words }
        let known = Dictionary(words.hits.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = picked.map { known[$0.id] ?? Self.hit($0) } + words.hits.filter { !seen.contains($0.id) }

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

    /// Half the places go to the best word matches, the rest to the nearest meanings.
    private func candidates(for query: String, words: [MemoryAtom], among visible: [MemoryAtom], in store: BrainStore) -> [MemoryAtom] {
        let question = vectors.vector(for: query)
        let known = question == nil ? [:] : store.meaningVectors(of: visible, using: vectors, adding: Self.newVectorLimit)
        var mean = [Float](repeating: 0, count: question?.count ?? 0)
        for vector in known.values where vector.count == mean.count {
            for i in mean.indices { mean[i] += vector[i] / Float(known.count) }
        }
        // All texts share a large common part. Without it, the differences count.
        func closeness(_ atom: MemoryAtom) -> Float {
            guard let question, let vector = known[atom.id], vector.count == question.count else { return -1 }
            var dot: Float = 0, a: Float = 0, b: Float = 0
            for i in mean.indices {
                let x = question[i] - mean[i], y = vector[i] - mean[i]
                dot += x * y; a += x * x; b += y * y
            }
            return dot / max(1e-9, (a * b).squareRoot())
        }
        let nearest = visible.map { (atom: $0, closeness: closeness($0)) }.sorted { $0.closeness > $1.closeness }.map(\.atom)
        var seen = Set<String>()
        return Array((words.prefix(Self.candidateLimit / 2) + nearest).filter { seen.insert($0.id).inserted }.prefix(Self.candidateLimit))
    }
}

/// The text model that macOS contains for English and 19 other languages in Latin script.
final class AppleTextVectors: TextVectorizing, @unchecked Sendable {
    let id: String
    private let model: NLContextualEmbedding
    private let lock = NSLock()

    init?() {
        guard let model = NLContextualEmbedding(language: .english), model.hasAvailableAssets, (try? model.load()) != nil else { return nil }
        self.model = model
        id = "apple-nl-contextual/\(model.modelIdentifier)"
    }

    func vector(for text: String) -> [Float]? {
        lock.withLock {
            guard let result = try? model.embeddingResult(for: text, language: nil) else { return nil }
            var sum = [Double](repeating: 0, count: model.dimension)
            var count = 0.0
            result.enumerateTokenVectors(in: text.startIndex..<text.endIndex) { vector, _ in
                for i in 0..<min(sum.count, vector.count) { sum[i] += vector[i] }
                count += 1
                return true
            }
            return count == 0 ? nil : sum.map { Float($0 / count) }
        }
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
        let list = notes.enumerated().map { "\($0.offset + 1). \($0.element.prefix(300))" }.joined(separator: "\n")
        let answer = try await session.respond(
            to: "Notes:\n\(list)\n\nQuestion: \(question.prefix(500))", generating: Choice.self, options: GenerationOptions(sampling: .greedy)
        )
        return answer.content.notes.map { $0 - 1 }
    }
}
#endif
