import CryptoKit
import Foundation
import NaturalLanguage
import os

// MARK: - Hybrid Code-Aware BM25F + Dense + 1-Hop Graph RRF Retriever & SQLite WAL BrainStore

public struct BrainStatusSnapshot: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let contractId: String
    public let version: String
    public let atomsCount: Int
    public let episodesCount: Int
    public let redactionsApplied: Int
    public let deadLettersCount: Int
    public let airlockPendingCount: Int
    public let freshCount: Int
    public let agedCount: Int
    public let driftedCount: Int
    public let orphanedCount: Int
    public let activeLens: String
    public let activeEmbedder: String

    enum CodingKeys: String, CodingKey {
        case version
        case schemaVersion = "schema_version"
        case contractId = "contract_id"
        case atomsCount = "atoms_count"
        case episodesCount = "episodes_count"
        case redactionsApplied = "redactions_applied"
        case deadLettersCount = "dead_letters_count"
        case airlockPendingCount = "airlock_pending_count"
        case freshCount = "fresh_count"
        case agedCount = "aged_count"
        case driftedCount = "drifted_count"
        case orphanedCount = "orphaned_count"
        case activeLens = "active_lens"
        case activeEmbedder = "active_embedder"
    }
}

public enum CodeTokenizer {
    public static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        let rawWords = text.split { $0.isWhitespace }
        for rawSub in rawWords {
            let raw = String(rawSub)
            let low = raw.lowercased()
            if low.count >= 2 { tokens.append(low) }

            var cur = ""
            let chars = Array(raw)
            for (idx, ch) in chars.enumerated() {
                if !ch.isLetter && !ch.isNumber {
                    if cur.count >= 2 && cur != low { tokens.append(cur) }
                    cur = ""
                } else {
                    if idx > 0 && ch.isUppercase && chars[idx - 1].isLowercase {
                        if cur.count >= 2 { tokens.append(cur) }
                        cur = ""
                    }
                    cur.append(ch.lowercased())
                }
            }
            if cur.count >= 2 && cur != low { tokens.append(cur) }
        }
        return tokens
    }

    /// Words that carry a sentence and say nothing about its subject.
    private static let fillers: Set<String> = Set("""
    a about all also am an and any are as at be been but by can could did do does for from get had has have how i if in into is it its
    just like may me might my need not of off on or our out please shall should so some than that the their them then there these they
    this those to too up us very was we were what when where which while who why will with would you your
    """.split(whereSeparator: \.isWhitespace).map(String.init))

    /// The words of a question that say what it is about, each once, without punctuation around them.
    public static func subjectWords(_ question: String) -> [String] {
        let plain = question.split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "?!.,;:\"'()[]{}<>`")) }
            .joined(separator: " ")
        var seen = Set<String>()
        return tokenize(plain).filter { !fillers.contains($0) && seen.insert($0).inserted }
    }

    /// One form for singular and plural, so "refund" finds "refunds".
    static func singular(_ word: String) -> String {
        guard word.count > 3, word.hasSuffix("s"), !["ss", "us", "is"].contains(where: word.hasSuffix) else { return word }
        return word.count > 4 && word.hasSuffix("ies") ? word.dropLast(3) + "y" : String(word.dropLast())
    }

    /// Terms to index: each word as written, and in its singular form.
    static func terms(_ text: String) -> Set<String> {
        let words = tokenize(text)
        return Set(words).union(words.map(singular))
    }

    /// The words of `question` that `text` contains, as the person typed them.
    public static func sharedWords(_ question: String, in text: String) -> [String] {
        let found = terms(text)
        return subjectWords(question).filter { word in
            found.contains(singular(word)) || expandAlias(word).map(found.contains) == true
        }
    }

    public static func expandAlias(_ token: String) -> String? {
        switch token {
        case "stop", "prevent": return "prevents"
        case "leaving", "upload", "exfiltrate": return "egress"
        case "host", "device", "workstation": return "machine"
        case "logs", "sessions": return "transcripts"
        case "private", "confidential": return "privacy"
        case "repair", "resolve": return "fix"
        default: return nil
        }
    }

    /// Quad 64-bit (256-bit) char 3-gram binary vector signature for non-saturating fast similarity.
    public static func ngramSignature(_ text: String, maxChars: Int = 96) -> (UInt64, UInt64, UInt64, UInt64) {
        let bytes = Array(text.lowercased().utf8.prefix(maxChars))
        guard bytes.count >= 3 else { return (0, 0, 0, 0) }
        var m0: UInt64 = 0
        var m1: UInt64 = 0
        var m2: UInt64 = 0
        var m3: UInt64 = 0
        for i in 0..<(bytes.count - 2) {
            let a = UInt64(bytes[i])
            let b = UInt64(bytes[i + 1])
            let c = UInt64(bytes[i + 2])
            let h = (a &* 31 ^ b &* 131 ^ c &* 257) & 255
            let bit: UInt64 = 1 << (h & 63)
            switch h >> 6 {
            case 0: m0 |= bit
            case 1: m1 |= bit
            case 2: m2 |= bit
            default: m3 |= bit
            }
        }
        return (m0, m1, m2, m3)
    }

    public static func jaccard256(_ a: (UInt64, UInt64, UInt64, UInt64), _ b: (UInt64, UInt64, UInt64, UInt64)) -> Double {
        let inter = (a.0 & b.0).nonzeroBitCount
            + (a.1 & b.1).nonzeroBitCount
            + (a.2 & b.2).nonzeroBitCount
            + (a.3 & b.3).nonzeroBitCount
        let uni = (a.0 | b.0).nonzeroBitCount
            + (a.1 | b.1).nonzeroBitCount
            + (a.2 | b.2).nonzeroBitCount
            + (a.3 | b.3).nonzeroBitCount
        guard uni > 0 else { return 0.0 }
        return Double(inter) / Double(uni)
    }

    public static func jaccard128(_ a: (UInt64, UInt64), _ b: (UInt64, UInt64)) -> Double {
        let inter = (a.0 & b.0).nonzeroBitCount + (a.1 & b.1).nonzeroBitCount
        let uni = (a.0 | b.0).nonzeroBitCount + (a.1 | b.1).nonzeroBitCount
        guard uni > 0 else { return 0.0 }
        return Double(inter) / Double(uni)
    }
}

public final class BrainStore: @unchecked Sendable {
    private struct AtomIndexEntry: Sendable {
        let titleTerms: Set<String>
        let summaryTerms: Set<String>
        let errTerms: Set<String>
        let pathTerms: Set<String>
        let normTokenSet: Set<String>
        let cardTokens: Int
        let ngramSig: (UInt64, UInt64, UInt64, UInt64)

        init(atom: MemoryAtom) {
            self.titleTerms = CodeTokenizer.terms(atom.title)
            self.summaryTerms = CodeTokenizer.terms(atom.summary)
            self.errTerms = CodeTokenizer.terms(atom.errorSig)
            self.pathTerms = CodeTokenizer.terms(atom.citedPaths.joined(separator: " "))
            self.normTokenSet = MemoryAdmissionClassifier.normalizedTokenSet("\(atom.title) \(atom.summary)")
            self.cardTokens = atom.compactCardTokens
            let tSig = CodeTokenizer.ngramSignature(atom.title, maxChars: 64)
            let sSig = CodeTokenizer.ngramSignature(atom.summary, maxChars: 64)
            self.ngramSig = (tSig.0 | sSig.0, tSig.1 | sSig.1, tSig.2 | sSig.2, tSig.3 | sSig.3)
        }
    }

    private struct LegacyState: Codable {
        var atoms: [MemoryAtom]
        var episodes: [EpisodicTurn]
        var deadLetters: [DeadLetterEntry]
        var airlock: [SynapseEnvelope]
        var redactionsApplied: Int
        var jsonlCursors: [String: UInt64]
        var router: MemoryRouter
        var activeLens: ContextLens
        var activeEmbedderId: String
    }

    private struct RuntimeCache {
        var atoms: [MemoryAtom]
        var atomPos: [String: Int]
        var entries: [AtomIndexEntry]
        var postings: [String: [Int]]
        var postingsDirty: Bool
        var deadLetters: [DeadLetterEntry]
        var airlock: [SynapseEnvelope]
        var episodesCount: Int
        var redactionsApplied: Int
        var router: MemoryRouter
        var activeLens: ContextLens
        var activeEmbedderId: String
        var tuningPolicy: EngineTuningPolicy
        var vectorsByAtomId: [String: (quantized: [Int8], scale: Float)]
        var graphAdjacency: [String: [(targetId: String, weight: Double)]]
        var lastDataVersion: Int

        mutating func appendToPostings(index idx: Int, entry: AtomIndexEntry) {
            @inline(__always)
            func record(_ tk: String) {
                if var list = postings[tk] {
                    if list.last != idx {
                        list.append(idx)
                        postings[tk] = list
                    }
                } else {
                    postings[tk] = [idx]
                }
            }
            for tk in entry.errTerms { record(tk) }
            for tk in entry.pathTerms { record(tk) }
            for tk in entry.titleTerms { record(tk) }
            for tk in entry.summaryTerms { record(tk) }
        }

        mutating func ensurePostings() {
            guard postingsDirty else { return }
            postings.removeAll(keepingCapacity: true)
            for i in entries.indices {
                appendToPostings(index: i, entry: entries[i])
            }
            postingsDirty = false
        }
    }

    private let lock: OSAllocatedUnfairLock<RuntimeCache>
    private let sqlite: SQLiteBrainStore
    private let persistenceURL: URL?

    public var databaseURL: URL? { sqlite.databaseURL }

    public init(persistenceURL: URL? = nil, seedDemoData: Bool = false) {
        let resolvedDBURL = persistenceURL.map { Self.resolveDatabaseURL(from: $0) }
        self.persistenceURL = resolvedDBURL

        var openedDB: SQLiteBrainStore?
        var lastOpenError: Error?
        for attempt in 0..<6 {
            do {
                openedDB = try SQLiteBrainStore(databaseURL: resolvedDBURL)
                break
            } catch {
                lastOpenError = error
                usleep(UInt32(15_000 * (attempt + 1)))
            }
        }
        let db: SQLiteBrainStore
        if let openedDB {
            db = openedDB
        } else {
            _ = lastOpenError
            db = try! SQLiteBrainStore(databaseURL: nil, postsNotifications: false)
        }
        self.sqlite = db

        let isFresh = db.listAtoms().isEmpty
            && db.getMeta(key: "initialized") == nil

        // One-time lossless migration if a legacy .json persistence file was passed and .db is fresh
        if isFresh,
           let origURL = persistenceURL,
           origURL.pathExtension.lowercased() == "json",
           let legacyData = try? Data(contentsOf: origURL),
           let legacy = try? JSONDecoder().decode(LegacyState.self, from: legacyData) {
            try? db.upsertAtoms(legacy.atoms, notify: false)
            try? db.appendEpisodes(legacy.episodes, notify: false)
            for dl in legacy.deadLetters { try? db.appendDeadLetter(dl, notify: false) }
            for env in legacy.airlock { try? db.upsertAirlock(env, notify: false) }
            for (p, off) in legacy.jsonlCursors {
                try? db.setCursor(path: p, offset: off, harnessId: "legacy", repoSlug: "", notify: false)
            }
            try? db.saveRouteRules(legacy.router.userRules, notify: false)
            for pol in legacy.router.repoPolicies { try? db.upsertRepoPolicy(pol, notify: false) }
            try? db.setMeta(key: "redactions_applied", value: String(legacy.redactionsApplied), notify: false)
            try? db.setMeta(key: "active_lens", value: legacy.activeLens.rawValue, notify: false)
            try? db.setMeta(key: "active_embedder_id", value: legacy.activeEmbedderId, notify: false)
            try? db.setMeta(key: "initialized", value: "1", notify: false)
        } else if isFresh {
            if seedDemoData {
                let seededAtoms = Self.demoAtoms()
                let seededAirlock = Self.demoAirlock(from: seededAtoms)
                try? db.upsertAtoms(seededAtoms, notify: false)
                for env in seededAirlock { try? db.upsertAirlock(env, notify: false) }
                try? db.setMeta(key: "redactions_applied", value: "3", notify: false)
            } else {
                try? db.setMeta(key: "redactions_applied", value: "0", notify: false)
            }
            try? db.saveRouteRules(MemoryRouter.default.userRules, notify: false)
            for pol in MemoryRouter.default.repoPolicies {
                try? db.upsertRepoPolicy(pol, notify: false)
            }
            try? db.setMeta(key: "active_lens", value: ContextLens.auto.rawValue, notify: false)
            try? db.setMeta(key: "active_embedder_id", value: SmartAutoDetect.recommendedEmbedderId(), notify: false)
            try? db.setMeta(key: "initialized", value: "1", notify: false)
        }

        let initialCache = Self.buildCache(from: db)
        self.lock = OSAllocatedUnfairLock(initialState: initialCache)
    }

    public static func defaultPersistenceURL() -> URL {
        SQLiteBrainStore.defaultDatabaseURL()
    }

    private static func resolveDatabaseURL(from url: URL) -> URL {
        if url.pathExtension.lowercased() == "json" {
            return url.deletingPathExtension().appendingPathExtension("db")
        }
        return url
    }

    private static func buildCache(from db: SQLiteBrainStore) -> RuntimeCache {
        let atoms = db.listAtoms()
        var pos: [String: Int] = [:]
        var entries: [AtomIndexEntry] = []
        var postings: [String: [Int]] = [:]
        pos.reserveCapacity(atoms.count)
        entries.reserveCapacity(atoms.count)
        for (i, a) in atoms.enumerated() {
            pos[a.id] = i
            let entry = AtomIndexEntry(atom: a)
            entries.append(entry)
            for tk in entry.errTerms { if postings[tk]?.last != i { postings[tk, default: []].append(i) } }
            for tk in entry.pathTerms { if postings[tk]?.last != i { postings[tk, default: []].append(i) } }
            for tk in entry.titleTerms { if postings[tk]?.last != i { postings[tk, default: []].append(i) } }
            for tk in entry.summaryTerms { if postings[tk]?.last != i { postings[tk, default: []].append(i) } }
        }
        let storedRules = db.loadRouteRules()
        let storedPolicies = db.loadRepoPolicies()
        let router = MemoryRouter(
            repoPolicies: storedPolicies.isEmpty ? MemoryRouter.default.repoPolicies : storedPolicies,
            userRules: storedRules.isEmpty ? MemoryRouter.default.userRules : storedRules
        )
        let redCount = Int(db.getMeta(key: "redactions_applied") ?? "") ?? 0
        let lensRaw = db.getMeta(key: "active_lens") ?? ContextLens.auto.rawValue
        let lens = ContextLens(rawValue: lensRaw) ?? .auto
        let embedder = db.getMeta(key: "active_embedder_id") ?? SmartAutoDetect.recommendedEmbedderId()
        let policy = db.activePolicyRevision()?.policy ?? .baseline
        var vectors: [String: (quantized: [Int8], scale: Float)] = [:]
        for rec in db.listVectors(embedderId: embedder) where !rec.blob.isEmpty {
            let q = rec.blob.map { Int8(bitPattern: $0) }
            vectors[rec.atomId] = (quantized: q, scale: Float(rec.scale))
        }
        var adj: [String: [(targetId: String, weight: Double)]] = [:]
        for edge in db.listGraphEdges(for: nil) {
            adj[edge.fromId, default: []].append((targetId: edge.toId, weight: max(0.05, min(1.0, edge.weight))))
            adj[edge.toId, default: []].append((targetId: edge.fromId, weight: max(0.05, min(1.0, edge.weight * 0.85))))
        }

        return RuntimeCache(
            atoms: atoms,
            atomPos: pos,
            entries: entries,
            postings: postings,
            postingsDirty: false,
            deadLetters: db.listDeadLetters(),
            airlock: db.listAirlock(),
            episodesCount: db.episodesCount(),
            redactionsApplied: redCount,
            router: router,
            activeLens: lens,
            activeEmbedderId: embedder,
            tuningPolicy: policy.clamped(),
            vectorsByAtomId: vectors,
            graphAdjacency: adj,
            lastDataVersion: db.dataVersion()
        )
    }

    /// Reloads the in-memory index and cached state from SQLite WAL (safe for cross-process sync).
    public func reloadFromStore() {
        let fresh = Self.buildCache(from: sqlite)
        lock.withLock { $0 = fresh }
    }

    /// Registers a Darwin notification observer that reloads from SQLite WAL ONLY when
    /// an external connection modified the database (`PRAGMA data_version` changed).
    public func observeDatabaseChanges(_ handler: @escaping @Sendable () -> Void) -> DarwinNotificationToken {
        DarwinNotify.observe(FerroMemoriesConstants.dbChangedNotification) { [weak self] in
            guard let self else { return }
            let currentVer = self.sqlite.dataVersion()
            let changed = self.lock.withLock { cache -> Bool in
                if cache.lastDataVersion == currentVer { return false }
                cache.lastDataVersion = currentVer
                return true
            }
            guard changed else { return }
            self.reloadFromStore()
            handler()
        }
    }

    // MARK: - Snapshots & Mutations

    public var atoms: [MemoryAtom] { lock.withLock { $0.atoms } }
    public var episodes: [EpisodicTurn] { sqlite.listEpisodes() }
    public var deadLetters: [DeadLetterEntry] { lock.withLock { $0.deadLetters } }
    public var airlockQueue: [SynapseEnvelope] { lock.withLock { $0.airlock } }
    public var redactionsApplied: Int { lock.withLock { $0.redactionsApplied } }
    public var router: MemoryRouter { lock.withLock { $0.router } }

    public var activeLens: ContextLens {
        get { lock.withLock { $0.activeLens } }
        set {
            lock.withLock { $0.activeLens = newValue }
            try? sqlite.setMeta(key: "active_lens", value: newValue.rawValue, notify: true)
        }
    }

    public var activeEmbedderId: String {
        get { lock.withLock { $0.activeEmbedderId } }
        set {
            lock.withLock { $0.activeEmbedderId = newValue }
            try? sqlite.setMeta(key: "active_embedder_id", value: newValue, notify: true)
        }
    }

    public func statusSnapshot() -> BrainStatusSnapshot {
        lock.withLock { cache in
            var fresh = 0, aged = 0, drifted = 0, orphaned = 0
            for a in cache.atoms {
                switch a.freshness {
                case .fresh: fresh += 1
                case .aged: aged += 1
                case .drifted: drifted += 1
                case .orphaned: orphaned += 1
                }
            }
            return BrainStatusSnapshot(
                schemaVersion: 1,
                contractId: FerroMemoriesConstants.contractId,
                version: FerroMemoriesConstants.version,
                atomsCount: cache.atoms.count,
                episodesCount: cache.episodesCount,
                redactionsApplied: cache.redactionsApplied,
                deadLettersCount: cache.deadLetters.count,
                airlockPendingCount: cache.airlock.filter { !$0.approved }.count,
                freshCount: fresh,
                agedCount: aged,
                driftedCount: drifted,
                orphanedCount: orphaned,
                activeLens: cache.activeLens.rawValue,
                activeEmbedder: cache.activeEmbedderId
            )
        }
    }

    @discardableResult
    public func remember(_ atom: MemoryAtom, repoRoot: URL? = nil, notify: Bool = true, unchosen: Set<PlacementField> = []) throws -> MemoryAtom {
        var rawAtom = atom
        for p in rawAtom.citedPaths where MemoryRouter.isHardExcludedPath(p) {
            let dlq = DeadLetterEntry(reason: "E_SECRET_PATH_EXCLUDED", atomId: rawAtom.id, detail: p)
            try? sqlite.appendDeadLetter(dlq, notify: notify)
            lock.withLock { $0.deadLetters.insert(dlq, at: 0) }
            throw GuardedPipelineError.secretPathExcluded(p)
        }
        let placement = try rules(for: repoRoot).placement(of: rawAtom, branch: branch(for: repoRoot))
        if unchosen.contains(.vault) { rawAtom.vaultId = placement.vaultId }
        if unchosen.contains(.ring) { rawAtom.ring = placement.ring }
        rawAtom = placement.limiting(rawAtom)

        let rTitle = RedactorChain.shared.redact(rawAtom.title)
        let rSummary = RedactorChain.shared.redact(rawAtom.summary)
        let rBody = RedactorChain.shared.redact(rawAtom.body)
        let rErr = RedactorChain.shared.redact(rawAtom.errorSig)
        let totalRed = rTitle.redactionCount + rSummary.redactionCount + rBody.redactionCount + rErr.redactionCount

        var clean = rawAtom
        clean.title = rTitle.text
        clean.summary = rSummary.text
        clean.body = rBody.text
        clean.errorSig = rErr.text
        if clean.validAsOfCommit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let root = repoRoot {
                clean.validAsOfCommit = GitFreshnessEngine.currentHeadCommit(repoRoot: root) ?? "HEAD"
            } else {
                clean.validAsOfCommit = GitFreshnessEngine.currentHeadCommitFast() ?? "HEAD"
            }
        }
        clean.contentHash = MemoryAtom.computeHash(kind: clean.kind, title: clean.title, summary: clean.summary)

        let finalClean = clean
        let entry = AtomIndexEntry(atom: finalClean)
        try sqlite.upsertAtom(finalClean, notify: notify)

        let (newRedactions, needsNewReview) = lock.withLock { cache -> (Int, Bool) in
            cache.redactionsApplied += totalRed
            var changed = false
            if let idx = cache.atomPos[finalClean.id] {
                changed = !finalClean.sharesSameContent(as: cache.atoms[idx])
                cache.atoms[idx] = finalClean
                cache.entries[idx] = entry
                cache.postingsDirty = true
            } else {
                let newIdx = cache.atoms.count
                cache.atomPos[finalClean.id] = newIdx
                cache.atoms.append(finalClean)
                cache.entries.append(entry)
                if !cache.postingsDirty {
                    cache.appendToPostings(index: newIdx, entry: entry)
                }
            }
            return (cache.redactionsApplied, changed)
        }
        if needsNewReview { withdrawCopies(ofAtoms: [finalClean.id]) }
        if totalRed > 0 {
            try? sqlite.setMeta(key: "redactions_applied", value: String(newRedactions), notify: false)
        }
        return finalClean
    }

    private func rules(for repoRoot: URL?) -> MemoryRouter {
        repoRoot.map { MemoryRouter.loadWithRepoPolicy(repoRoot: $0, base: router) } ?? router
    }

    /// Reading the branch starts Git, so only when a rule asks for it.
    private func branch(for repoRoot: URL?) -> String {
        guard let repoRoot, rules(for: repoRoot).userRules.contains(where: { !$0.branch.isEmpty }) else { return "" }
        return GitFreshnessEngine.detectLiveWorkingContext(repoRoot: repoRoot).branch
    }

    /// Memories that were saved before a rule existed, and go further than it allows.
    public func memoriesOutsideRules(repoRoot: URL? = nil) -> [MemoryAtom] {
        let rules = rules(for: repoRoot)
        return atoms.filter { atom in
            guard let placement = try? rules.placement(of: atom) else { return false }
            return placement.limiting(atom) != atom
        }
    }

    /// Moves those memories closer. Copies that wait in the sharing queue are withdrawn.
    @discardableResult
    public func applyRules(repoRoot: URL? = nil) -> Int {
        let rules = rules(for: repoRoot)
        let moved = memoriesOutsideRules(repoRoot: repoRoot).compactMap { atom in (try? rules.placement(of: atom))?.limiting(atom) }
        guard !moved.isEmpty, (try? sqlite.upsertAtoms(moved, notify: true)) != nil else { return 0 }
        lock.withLock { cache in
            for atom in moved { if let index = cache.atomPos[atom.id] { cache.atoms[index] = atom } }
        }
        withdrawCopies(ofAtoms: Set(moved.map(\.id)))
        return moved.count
    }

    @discardableResult
    public func updateAtom(_ rawAtom: MemoryAtom, repoRoot: URL? = nil) throws -> MemoryAtom {
        try remember(rawAtom, repoRoot: repoRoot)
    }

    /// Reads a memory without counting it as use. For screens; agents fetch with `getAtom`.
    public func atom(id: String) -> MemoryAtom? {
        lock.withLock { cache in cache.atomPos[id].map { cache.atoms[$0] } }
    }

    /// Fetches a memory for an agent: counts the use and raises its weight.
    public func getAtom(id: String) -> MemoryAtom? {
        reinforceAtom(id: id, factor: nil)
    }

    @discardableResult
    public func reinforceAtom(id: String, factor: Double? = nil) -> MemoryAtom? {
        let updated: MemoryAtom? = lock.withLock { cache in
            guard let idx = cache.atomPos[id] else { return nil }
            let rate = factor ?? cache.tuningPolicy.hebbianLearningRate
            cache.atoms[idx].recallCount += 1
            let w = cache.atoms[idx].synapticWeight
            cache.atoms[idx].synapticWeight = min(1.0, w + rate * (1.0 - w))
            cache.atoms[idx].lastRecalledAt = Date()
            return cache.atoms[idx]
        }
        if let updated {
            try? sqlite.upsertAtom(updated, notify: false)
        }
        return updated
    }

    /// Marks a memory as checked by a person at `headCommit`. Nil when it doesn't exist or a newer memory replaced it.
    @discardableResult
    public func confirmStillCorrect(id: String, headCommit: String) -> MemoryAtom? {
        let updated: MemoryAtom? = lock.withLock { cache in
            guard let idx = cache.atomPos[id], cache.atoms[idx].supersededBy == nil else { return nil }
            cache.atoms[idx].freshness = .fresh
            cache.atoms[idx].driftedFileCount = 0
            if !headCommit.isEmpty { cache.atoms[idx].validAsOfCommit = headCommit }
            return cache.atoms[idx]
        }
        if let updated {
            try? sqlite.upsertAtom(updated, notify: true)
        }
        return updated
    }

    @discardableResult
    public func penalizeAtom(id: String, factor: Double = 0.45) -> MemoryAtom? {
        let clampedFactor = max(0.05, min(0.95, factor))
        let updated: MemoryAtom? = lock.withLock { cache in
            guard let idx = cache.atomPos[id] else { return nil }
            cache.atoms[idx].synapticWeight = max(0.01, cache.atoms[idx].synapticWeight * clampedFactor)
            return cache.atoms[idx]
        }
        if let updated {
            try? sqlite.upsertAtom(updated, notify: false)
        }
        return updated
    }

    @discardableResult
    public func pin(id: String, pinned: Bool) -> MemoryAtom? {
        let updated: MemoryAtom? = lock.withLock { cache in
            guard let idx = cache.atomPos[id] else { return nil }
            cache.atoms[idx].pinned = pinned
            return cache.atoms[idx]
        }
        if let updated {
            try? sqlite.upsertAtom(updated, notify: true)
        }
        return updated
    }

    @discardableResult
    public func forget(id: String) -> Bool {
        let removed: Bool = lock.withLock { cache in
            guard let idx = cache.atomPos.removeValue(forKey: id) else { return false }
            cache.atoms.remove(at: idx)
            cache.entries.remove(at: idx)
            cache.postingsDirty = true
            for i in idx..<cache.atoms.count {
                cache.atomPos[cache.atoms[i].id] = i
            }
            return true
        }
        _ = try? sqlite.deleteAtom(id: id, notify: true)
        withdrawCopies(ofAtoms: [id])
        return removed
    }

    @discardableResult
    public func supersede(oldId: String, with newAtom: MemoryAtom) throws -> MemoryAtom {
        let storedNew = try remember(newAtom)
        let oldUpdated: MemoryAtom? = lock.withLock { cache in
            guard let idx = cache.atomPos[oldId] else { return nil }
            cache.atoms[idx].supersededBy = storedNew.id
            cache.atoms[idx].freshness = .orphaned
            return cache.atoms[idx]
        }
        if let oldUpdated {
            withdrawCopies(ofAtoms: [oldId])
            try? sqlite.upsertAtom(oldUpdated, notify: true)
            let edge = GraphEdge(fromId: storedNew.id, toId: oldId, relation: "supersedes", weight: 1.0)
            try? sqlite.upsertGraphEdge(edge, notify: false)
        }
        return storedNew
    }

    public func evaluateGitFreshness(headCommit: String, modifiedPaths: Set<String>, deletedPaths: Set<String>) {
        let changed: [MemoryAtom] = lock.withLock { cache in
            var out: [MemoryAtom] = []
            for idx in cache.atoms.indices {
                if cache.atoms[idx].supersededBy != nil {
                    if cache.atoms[idx].freshness != .orphaned {
                        cache.atoms[idx].freshness = .orphaned
                        out.append(cache.atoms[idx])
                    }
                    continue
                }
                guard cache.atoms[idx].validAsOfCommit != headCommit else { continue }
                let cited = cache.atoms[idx].citedPaths
                if cited.contains(where: { deletedPaths.contains($0) }) {
                    cache.atoms[idx].freshness = .orphaned
                    cache.atoms[idx].driftedFileCount = cited.filter { deletedPaths.contains($0) }.count
                    out.append(cache.atoms[idx])
                } else {
                    let modCount = cited.filter { modifiedPaths.contains($0) }.count
                    if modCount > 0 {
                        cache.atoms[idx].freshness = .drifted
                        cache.atoms[idx].driftedFileCount = modCount
                        out.append(cache.atoms[idx])
                    }
                }
            }
            return out
        }
        try? sqlite.upsertAtoms(changed, notify: !changed.isEmpty)
    }

    public func applyAtomFreshness(
        atomId: String,
        headCommit: String,
        modifiedPaths: Set<String>,
        deletedPaths: Set<String>,
        isCodeowned: Bool
    ) {
        let updated: MemoryAtom? = lock.withLock { cache in
            guard let idx = cache.atomPos[atomId] else { return nil }
            var atom = cache.atoms[idx]
            var dirty = false

            if isCodeowned && atom.trustTier == .singlePeer {
                atom.trustTier = .codeowners
                dirty = true
            }

            if atom.supersededBy != nil {
                if atom.freshness != .orphaned {
                    atom.freshness = .orphaned
                    dirty = true
                }
            } else {
                let cited = atom.citedPaths
                let delCount = cited.filter { deletedPaths.contains($0) }.count
                let modCount = cited.filter { modifiedPaths.contains($0) }.count
                if delCount > 0 {
                    if atom.freshness != .orphaned || atom.driftedFileCount != delCount {
                        atom.freshness = .orphaned
                        atom.driftedFileCount = delCount
                        dirty = true
                    }
                } else if modCount > 0 {
                    if atom.freshness != .drifted || atom.driftedFileCount != modCount {
                        atom.freshness = .drifted
                        atom.driftedFileCount = modCount
                        dirty = true
                    }
                } else if atom.validAsOfCommit != headCommit && (atom.freshness == .drifted || atom.freshness == .orphaned) {
                    atom.freshness = .fresh
                    atom.driftedFileCount = 0
                    dirty = true
                }
            }

            if dirty {
                cache.atoms[idx] = atom
                return atom
            }
            return nil
        }
        if let updated {
            try? sqlite.upsertAtom(updated, notify: true)
        }
    }

    // MARK: - Graph Edges, Ingest Events, Peers, Vectors, Cursors & Metadata CRUD

    public func upsertGraphEdge(_ edge: GraphEdge) throws {
        try sqlite.upsertGraphEdge(edge, notify: true)
        let w = max(0.05, min(1.0, edge.weight))
        lock.withLock { cache in
            cache.graphAdjacency[edge.fromId, default: []].removeAll { $0.targetId == edge.toId }
            cache.graphAdjacency[edge.fromId, default: []].append((targetId: edge.toId, weight: w))
            cache.graphAdjacency[edge.toId, default: []].removeAll { $0.targetId == edge.fromId }
            cache.graphAdjacency[edge.toId, default: []].append((targetId: edge.fromId, weight: w * 0.85))
        }
    }

    public func storeAtomVector(atomId: String, embedderId: String? = nil, vector: [Float]) throws {
        let targetEmbedder = embedderId ?? activeEmbedderId
        let (q, scale) = SIMDVectorMath.quantizeInt8(vector)
        let blob = Data(q.map { UInt8(bitPattern: $0) })
        try sqlite.upsertVector(AtomVectorRecord(
            atomId: atomId,
            embedderId: targetEmbedder,
            dims: vector.count,
            quantization: "int8",
            blob: blob,
            scale: scale
        ), notify: false)
        lock.withLock { cache in
            if targetEmbedder == cache.activeEmbedderId {
                cache.vectorsByAtomId[atomId] = (quantized: q, scale: scale)
            }
        }
    }

    /// The current memories that this lens may show.
    func visibleMemories(lens: ContextLens?, activeVault: String, activeRepo: String, kindFilter: Set<AtomKind>?) -> [MemoryAtom] {
        let lens = lens ?? activeLens
        return lock.withLock { $0.atoms }.filter { atom in
            atom.supersededBy == nil && kindFilter?.contains(atom.kind) != false
                && MemoryRouter.isAtomVisible(atom, lens: lens, activeVault: activeVault, activeRepo: activeRepo)
        }
    }

    /// Reads the stored vectors and calculates at most `limit` missing ones. An edited memory gets a new one.
    func meaningVectors(of atoms: [MemoryAtom], using model: any TextVectorizing, adding limit: Int) -> [String: [Float]] {
        func key(_ atom: MemoryAtom) -> String {
            let digest = SHA256.hash(data: Data(MeaningSearch.text(atom).utf8)).prefix(8)
            return "\(model.id)#" + digest.map { String(format: "%02x", $0) }.joined()
        }
        let stored = Dictionary(sqlite.listVectors().map { ($0.atomId + $0.embedderId, $0) }, uniquingKeysWith: { first, _ in first })
        var vectors: [String: [Float]] = [:]
        var added = 0
        for atom in atoms {
            let key = key(atom)
            if let record = stored[atom.id + key] {
                vectors[atom.id] = record.blob.map { Float(Int8(bitPattern: $0)) * record.scale }
            } else if added < limit, let vector = model.vector(for: MeaningSearch.text(atom)) {
                added += 1
                vectors[atom.id] = vector
                try? sqlite.deleteVectors(atomId: atom.id)
                try? storeAtomVector(atomId: atom.id, embedderId: key, vector: vector)
            }
        }
        return vectors
    }

    public func graphEdges(for nodeId: String) -> [GraphEdge] {
        sqlite.listGraphEdges(for: nodeId)
    }

    public func allGraphEdges() -> [GraphEdge] {
        sqlite.listGraphEdges(for: nil)
    }

    @discardableResult
    public func deleteGraphEdge(id: String) throws -> Bool {
        try sqlite.deleteGraphEdge(id: id, notify: true)
    }

    public func recordIngestEvent(_ event: IngestEvent) throws {
        try sqlite.recordIngestEvent(event, notify: true)
    }

    public func ingestEvents(limit: Int = 200) -> [IngestEvent] {
        sqlite.listIngestEvents(limit: limit)
    }

    public func upsertPeer(_ peer: StoredPeerRecord) throws {
        try sqlite.upsertPeer(peer, notify: true)
    }

    public func peers() -> [StoredPeerRecord] {
        sqlite.listPeers()
    }

    @discardableResult
    public func removePeer(id: String) throws -> Bool {
        try sqlite.deletePeer(id: id, notify: true)
    }

    public func upsertAtomVector(_ record: AtomVectorRecord) throws {
        try sqlite.upsertVector(record, notify: false)
    }

    public func atomVector(atomId: String, embedderId: String) -> AtomVectorRecord? {
        sqlite.getVector(atomId: atomId, embedderId: embedderId)
    }

    public func atomVectors(embedderId: String? = nil) -> [AtomVectorRecord] {
        sqlite.listVectors(embedderId: embedderId)
    }

    public func deleteAtomVectors(atomId: String) throws {
        try sqlite.deleteVectors(atomId: atomId)
    }

    public func getCursor(for path: String) -> UInt64 {
        let canonical = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
        return sqlite.getCursor(path: canonical)
    }

    public func setCursor(_ offset: UInt64, for path: String, harnessId: String = "", repoSlug: String = "") throws {
        let canonical = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
        try sqlite.setCursor(path: canonical, offset: offset, harnessId: harnessId, repoSlug: repoSlug, notify: false)
    }

    public func repoPolicies() -> [RepoPolicy] {
        lock.withLock { $0.router.repoPolicies }
    }

    public func upsertRepoPolicy(_ policy: RepoPolicy) throws {
        try sqlite.upsertRepoPolicy(policy, notify: true)
        lock.withLock { cache in
            cache.router.repoPolicies.removeAll { $0.repoMatch == policy.repoMatch }
            cache.router.repoPolicies.insert(policy, at: 0)
        }
    }

    public func kvValue(for key: String) -> String? {
        sqlite.getMeta(key: key)
    }

    public func setKvValue(_ value: String, for key: String) throws {
        try sqlite.setMeta(key: key, value: value, notify: false)
    }

    // MARK: - Intelligence, Telemetry, Quarantine & Adaptive Tuning APIs

    public func activeTuningPolicy() -> EngineTuningPolicy {
        lock.withLock { $0.tuningPolicy }
    }

    public func setTuningPolicy(_ policy: EngineTuningPolicy) {
        let clamped = policy.clamped()
        lock.withLock { $0.tuningPolicy = clamped }
    }

    @discardableResult
    public func savePolicyRevision(_ record: PolicyRevisionRecord, notify: Bool = true) throws -> Int {
        let rev = try sqlite.savePolicyRevision(record, notify: notify)
        let clamped = record.policy.clamped()
        lock.withLock { $0.tuningPolicy = clamped }
        return rev
    }

    public func activePolicyRevision() -> PolicyRevisionRecord? {
        sqlite.activePolicyRevision()
    }

    public func policyRevisionHistory(limit: Int = 30) -> [PolicyRevisionRecord] {
        sqlite.policyRevisionHistory(limit: limit)
    }

    @discardableResult
    public func activatePolicyRevision(revision: Int, notify: Bool = true) throws -> PolicyRevisionRecord? {
        let activated = try sqlite.activatePolicyRevision(revision: revision, notify: notify)
        if let policy = activated?.policy {
            lock.withLock { $0.tuningPolicy = policy.clamped() }
        }
        return activated
    }

    public func setPolicyFrozen(_ frozen: Bool, notify: Bool = true) throws {
        try sqlite.setPolicyFrozen(frozen, notify: notify)
        lock.withLock { $0.tuningPolicy.frozen = frozen }
    }

    public func recordUsageSignal(_ signal: UsageSignalRecord) {
        try? sqlite.recordUsageSignal(signal, notify: false)
    }

    public func recentUsageSignals(limit: Int = 500) -> [UsageSignalRecord] {
        sqlite.recentUsageSignals(limit: limit)
    }

    @discardableResult
    public func quarantineAtom(id: String, reason: String, noiseScore: Double, patternSignature: String = "manual") -> Bool {
        let target: MemoryAtom? = lock.withLock { cache in
            guard let idx = cache.atomPos.removeValue(forKey: id) else { return nil }
            let atom = cache.atoms.remove(at: idx)
            cache.entries.remove(at: idx)
            cache.postingsDirty = true
            for i in idx..<cache.atoms.count { cache.atomPos[cache.atoms[i].id] = i }
            return atom
        }
        guard let target else { return false }
        let rec = QuarantinedAtomRecord(atom: target, reason: reason, noiseScore: noiseScore, patternSignature: patternSignature)
        try? sqlite.quarantineAtom(rec, notify: true)
        withdrawCopies(ofAtoms: [id])
        return true
    }

    public func listQuarantinedAtoms(limit: Int = 200) -> [QuarantinedAtomRecord] {
        sqlite.listQuarantinedAtoms(limit: limit)
    }

    @discardableResult
    public func restoreQuarantinedAtom(atomId: String) -> MemoryAtom? {
        guard let atom = try? sqlite.restoreQuarantinedAtom(atomId: atomId, notify: true) else { return nil }
        let entry = AtomIndexEntry(atom: atom)
        lock.withLock { cache in
            if let idx = cache.atomPos[atom.id] {
                cache.atoms[idx] = atom
                cache.entries[idx] = entry
                cache.postingsDirty = true
            } else {
                let newIdx = cache.atoms.count
                cache.atomPos[atom.id] = newIdx
                cache.atoms.append(atom)
                cache.entries.append(entry)
                if !cache.postingsDirty {
                    cache.appendToPostings(index: newIdx, entry: entry)
                }
            }
        }
        return atom
    }

    @discardableResult
    public func pruneQuarantinedAtom(atomId: String) -> Bool {
        (try? sqlite.pruneQuarantinedAtom(atomId: atomId, notify: true)) ?? false
    }

    @discardableResult
    public func pruneAllQuarantined() -> Int {
        (try? sqlite.pruneAllQuarantined(notify: true)) ?? 0
    }

    public func learnNoisePattern(_ pattern: LearnedNoisePattern) {
        try? sqlite.upsertLearnedNoisePattern(pattern, notify: false)
    }

    public func listLearnedNoisePatterns(activeOnly: Bool = true) -> [LearnedNoisePattern] {
        sqlite.listLearnedNoisePatterns(activeOnly: activeOnly)
    }

    public func salience(for atomId: String) -> SalienceSnapshot? {
        guard let atom = lock.withLock({ cache in cache.atomPos[atomId].map { cache.atoms[$0] } }) else {
            return nil
        }
        let signals = sqlite.recentUsageSignals(limit: 500)
        return MemorySalienceEvaluator.evaluate(atom: atom, signals: signals)
    }

    public func auditHygiene() -> HygieneAuditReport {
        MemoryHygieneEngine.audit(store: self)
    }

    public func storageTelemetry() -> StorageTelemetrySnapshot {
        sqlite.storageTelemetry()
    }

    public func runMaintenance(optimizeFts: Bool = true, checkpointWal: Bool = true) -> MaintenanceReport {
        sqlite.runMaintenance(optimizeFts: optimizeFts, checkpointWal: checkpointWal)
    }

    // MARK: - Trap 1: Deterministic Signal Extractor & Byte-Offset JSONL Ingestion

    public func ingestSession(_ turns: [EpisodicTurn], headCommit: String = "", notify: Bool = true) -> SleepReport {
        let t0 = DispatchTime.now().uptimeNanoseconds
        // Never spawn `git` subprocesses during session ingestion (prevents main/watcher stalls)
        let resolvedHead = headCommit.isEmpty ? (GitFreshnessEngine.currentHeadCommitFast() ?? "HEAD") : headCommit
        var seenRetries = Set<String>()
        var stripped = 0
        var folded = 0
        var promoted = 0
        var cleanEpisodes: [EpisodicTurn] = []
        cleanEpisodes.reserveCapacity(turns.count)

        for t in turns {
            // Redact episodic raw outputs before persisting to SQLite so raw DB contains zero secrets.
            let safeOutput = RedactorChain.shared.redact(t.rawOutput).text
            let safeTitle = RedactorChain.shared.redact(t.title).text
            let safeErr = RedactorChain.shared.redact(t.errorSig).text
            let checked = t.verifiedFix && t.evidence?.success.revision == resolvedHead
            cleanEpisodes.append(EpisodicTurn(
                id: t.id,
                harnessId: t.harnessId,
                repoSlug: t.repoSlug,
                title: safeTitle,
                rawOutput: safeOutput,
                verifiedFix: checked,
                errorSig: safeErr,
                citedPath: t.citedPath,
                byteOffset: t.byteOffset,
                timestamp: t.timestamp,
                evidence: t.evidence
            ))

            if !checked && !t.teaches {
                stripped += max(1, t.rawOutput.split(separator: "\n", omittingEmptySubsequences: false).count)
                let sigKey = "\(t.repoSlug)|\(t.errorSig)|\(t.citedPath)"
                if !seenRetries.insert(sigKey).inserted {
                    folded += 1
                }
            } else {
                let compactSummary = String(safeOutput.prefix(220))
                let inferredKind = HarnessWatcherService.inferPromotedKind(title: safeTitle, text: safeOutput, errorSig: safeErr)
                let activePolicy = lock.withLock { $0.tuningPolicy }
                let existingSnapshot = lock.withLock { $0.atoms }
                let learnedPatterns = sqlite.listLearnedNoisePatterns(activeOnly: true)
                let adm = MemoryAdmissionClassifier.evaluate(
                    title: safeTitle,
                    summary: compactSummary,
                    body: safeOutput,
                    kind: inferredKind,
                    repoSlug: t.repoSlug,
                    errorSig: safeErr,
                    citedPaths: t.citedPath.isEmpty ? [] : [t.citedPath],
                    learnedPatterns: learnedPatterns,
                    existingAtoms: existingSnapshot,
                    policy: activePolicy
                )
                // A matching receipt is proof, so only observations must pass the noise filter.
                if !checked && !adm.admitted {
                    if adm.matchedPattern == "near_duplicate" {
                        folded += 1
                    } else {
                        stripped += max(1, safeOutput.split(separator: "\n", omittingEmptySubsequences: false).count)
                    }
                    continue
                }
                let atom = MemoryAtom(
                    id: "\(inferredKind == .fixPlaybook ? "fix" : inferredKind.rawValue.lowercased())_\(t.id)",
                    kind: inferredKind,
                    title: checked ? safeTitle : safeTitle.replacingOccurrences(of: "VERIFIED FIX", with: "Fix seen"),
                    summary: compactSummary,
                    body: safeOutput,
                    vaultId: "helms-ai",
                    ring: .ring2Team,
                    harnessId: t.harnessId,
                    repoSlug: t.repoSlug,
                    validAsOfCommit: resolvedHead,
                    citedPaths: t.citedPath.isEmpty ? [] : [t.citedPath],
                    errorSig: safeErr,
                    trustTier: checked ? .selfAuthored : .observed
                )
                if (try? remember(atom, notify: false)) != nil {
                    promoted += 1
                }
            }
        }

        try? sqlite.appendEpisodes(cleanEpisodes, notify: false)
        let addedCount = cleanEpisodes.count
        lock.withLock { $0.episodesCount += addedCount }
        if notify && (promoted > 0 || addedCount > 0) {
            sqlite.postChangedNotification()
        }

        let dtMs = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
        return SleepReport(
            episodesIngested: turns.count,
            noiseLinesStripped: stripped,
            duplicatesFolded: folded,
            atomsPromoted: promoted,
            atomsPruned: 0,
            airlockStaged: 0,
            durationMs: dtMs
        )
    }

    /// Incremental bounded byte-offset JSONL ingestion (< 50 ms) for live harness transcript files.
    public func syncJsonlFile(
        at url: URL,
        harnessId: String,
        repoSlug: String,
        maxBytes: Int = 512 * 1024,
        notify: Bool = true
    ) -> Int {
        let t0 = DispatchTime.now().uptimeNanoseconds
        let canonicalURL = url.standardizedFileURL.resolvingSymlinksInPath()
        guard let handle = try? FileHandle(forReadingFrom: canonicalURL) else { return 0 }
        defer { try? handle.close() }
        let key = canonicalURL.path
        let cursor = sqlite.getCursor(path: key)
        do {
            let fileSize = (try? FileManager.default.attributesOfItem(atPath: key)[.size] as? UInt64) ?? 0
            if fileSize > 0 && cursor >= fileSize { return 0 }
            try handle.seek(toOffset: cursor)
            let cap = max(4096, maxBytes)
            guard let rawChunk = try handle.read(upToCount: cap), !rawChunk.isEmpty else { return 0 }

            // Align chunk boundary to the last newline so we never split a JSONL record mid-line.
            let isEOF = fileSize > 0 && (cursor + UInt64(rawChunk.count) >= fileSize)
            let usableChunk: Data
            if !isEOF, let lastNewlineIdx = rawChunk.lastIndex(of: 0x0A) {
                usableChunk = rawChunk[rawChunk.startIndex...lastNewlineIdx]
            } else if !isEOF && rawChunk.count >= cap {
                // Single giant line exceeding maxBytes: advance past it without OOMing.
                let nextOffset = cursor + UInt64(rawChunk.count)
                try? sqlite.setCursor(path: key, offset: nextOffset, harnessId: harnessId, repoSlug: repoSlug, notify: false)
                return 0
            } else {
                usableChunk = rawChunk
            }

            let text = String(decoding: usableChunk, as: UTF8.self)
            guard !text.isEmpty else { return 0 }
            let newOffset = cursor + UInt64(usableChunk.count)
            let lines = text.split(separator: "\n").map(String.init)
            let effectiveRepo = repoSlug.isEmpty
                ? HarnessWatcherService.inferRepoSlugFromSessionHeader(at: canonicalURL, harnessId: harnessId)
                : repoSlug
            let turns = HarnessWatcherService.extractTurns(
                fromLines: lines,
                harnessId: harnessId,
                repoSlug: effectiveRepo,
                startOffset: cursor
            )
            let report = ingestSession(turns, notify: false)
            try? sqlite.setCursor(path: key, offset: newOffset, harnessId: harnessId, repoSlug: effectiveRepo, notify: false)
            let dtMs = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
            try? sqlite.recordIngestEvent(IngestEvent(
                harnessId: harnessId,
                sourcePath: key,
                repoSlug: effectiveRepo,
                linesRead: lines.count,
                bytesRead: usableChunk.count,
                episodesCount: turns.count,
                fixesPromoted: report.atomsPromoted,
                noiseStripped: report.noiseLinesStripped,
                duplicatesFolded: report.duplicatesFolded,
                byteOffset: newOffset,
                latencyMs: dtMs
            ), notify: notify)
            return lines.count
        } catch {
            return 0
        }
    }

    /// Folds exact copies, sets aside memories that nobody used, fades the rest and offers team memories for review.
    /// Everything it takes away goes to the quarantine, so a person can bring it back.
    @discardableResult
    public func runRemSleep(options: SleepOptions = SleepOptions(), now: Date = Date()) -> SleepReport {
        let t0 = DispatchTime.now().uptimeNanoseconds
        // The app or an agent may have changed the memories since this process read them.
        reloadFromStore()
        var clock = sleepClock
        let days = clock.daysToFade(until: now)

        let (changed, folded, unused, offered) = lock.withLock { cache -> ([MemoryAtom], [(id: String, into: String)], [String], [SynapseEnvelope]) in
            var folded: [(id: String, into: String)] = []
            var unused: [String] = []
            var offered: [SynapseEnvelope] = []
            var changed = Set<String>()
            var copies: [String: [Int]] = [:]
            // Of two copies the first one stays, so the most trusted come first.
            let byTrust = cache.atoms.indices.sorted { (-cache.atoms[$0].trustTier.weight, $0) < (-cache.atoms[$1].trustTier.weight, $1) }
            for i in byTrust {
                let atom = cache.atoms[i]
                if let first = copies[atom.contentHash]?.first(where: { cache.atoms[$0].isCopy(of: atom) }) {
                    if atom.pinned && !cache.atoms[first].pinned {
                        cache.atoms[first].pinned = true
                        changed.insert(cache.atoms[first].id)
                    }
                    folded.append((atom.id, cache.atoms[first].id))
                    continue
                }
                if options.removesUnused && atom.isUnused(now: now) {
                    unused.append(atom.id)
                    continue
                }
                copies[atom.contentHash, default: []].append(i)
                if days > 0 && !atom.pinned && atom.corroborationCount < 2 {
                    cache.atoms[i].synapticWeight *= pow(0.5, days / max(7.0, cache.tuningPolicy.halfLifeDays(for: atom.kind)))
                    changed.insert(atom.id)
                }
                // Copies in the queue are found by their text, so the same words from another project wait for the next sleep.
                if options.offersToShare && atom.ring == .ring2Team && atom.freshness == .fresh && !cache.airlock.contains(where: { $0.atomId == atom.id }),
                   let placement = try? cache.router.placement(of: atom), placement.limiting(atom) == atom,
                   let envelope = try? SynapseAirlock.prepareEnvelope(atom: atom, channel: atom.repoSlug),
                   !cache.airlock.contains(where: { $0.atomHash == envelope.atomHash }) {
                    cache.airlock.insert(envelope, at: 0)
                    offered.append(envelope)
                }
            }
            return (cache.atoms.filter { changed.contains($0.id) }, folded, unused, offered)
        }

        try? sqlite.upsertAtoms(changed, notify: false)
        for copy in folded { quarantineAtom(id: copy.id, reason: "Exact copy of \(copy.into)", noiseScore: 0.5, patternSignature: "exact_copy") }
        for id in unused {
            quarantineAtom(id: id, reason: "Its files are gone and nobody used it for \(MemoryAtom.daysUnused) days", noiseScore: 0, patternSignature: "unused")
        }
        for envelope in offered { try? sqlite.upsertAirlock(envelope, notify: false) }
        let report = SleepReport(
            episodesIngested: 0,
            noiseLinesStripped: 0,
            duplicatesFolded: folded.count,
            atomsPromoted: 0,
            atomsPruned: unused.count,
            airlockStaged: offered.count,
            durationMs: Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
        )
        clock.lastRun = now
        clock.lastReport = report
        saveSleepClock(clock)
        sqlite.postChangedNotification()
        return report
    }

    public var sleepClock: SleepClock {
        guard let text = sqlite.getMeta(key: Self.sleepClockKey) else { return SleepClock() }
        return (try? JSONDecoder().decode(SleepClock.self, from: Data(text.utf8))) ?? SleepClock()
    }

    private func saveSleepClock(_ clock: SleepClock) {
        guard let data = try? JSONEncoder().encode(clock) else { return }
        try? sqlite.setMeta(key: Self.sleepClockKey, value: String(decoding: data, as: UTF8.self), notify: false)
    }

    private static let sleepClockKey = "sleep_clock"

    // MARK: - Trap 3 & 4: Hybrid Search + Bounded Whole-Card Packer + <= 150-Token Priming

    public func search(
        query: String,
        context: WorkingContext = WorkingContext(),
        lens: ContextLens? = nil,
        activeVault: String = "helms-ai",
        budgetTokens: Int = 600,
        kindFilter: Set<AtomKind>? = nil,
        queryVector: [Float]? = nil
    ) -> SearchResponse {
        let t0 = DispatchTime.now().uptimeNanoseconds
        let effectiveLens = lens ?? activeLens
        let subject = CodeTokenizer.subjectWords(query)
        let qTokens = subject.map(CodeTokenizer.singular)
        let qAliases = subject.compactMap { CodeTokenizer.expandAlias($0) }
        let isListing = query.allSatisfy(\.isWhitespace)
        let qSig = CodeTokenizer.ngramSignature(query, maxChars: 128)
        let queryIntent = QueryIntentClassifier.classify(query)
        let quantizedQuery = queryVector.map { SIMDVectorMath.quantizeInt8($0) }
        let lowActiveFile = context.activeFile.lowercased()
        let lowActiveErr = context.activeErrorSig.lowercased()
        let now = Date()
        let (snapshotAtoms, snapshotAtomPos, snapshotEntries, snapshotPostings, policy, vectors, adjacency) = lock.withLock { cache -> (
            [MemoryAtom],
            [String: Int],
            [AtomIndexEntry],
            [String: [Int]],
            EngineTuningPolicy,
            [String: (quantized: [Int8], scale: Float)],
            [String: [(targetId: String, weight: Double)]]
        ) in
            cache.ensurePostings()
            return (cache.atoms, cache.atomPos, cache.entries, cache.postings, cache.tuningPolicy, cache.vectorsByAtomId, cache.graphAdjacency)
        }
        let weights = policy.weights(for: queryIntent)
        let fieldWeights = policy.bm25FieldWeights.clamped()

        // Adaptive 1-hop / 2-hop spreading activation when graph edges exist
        var graphBoost: [String: Double] = [:]
        if !adjacency.isEmpty {
            var frontier: [String] = []
            for i in snapshotAtoms.indices {
                let entry = snapshotEntries[i]
                var seedMatch = false
                if !lowActiveFile.isEmpty && entry.pathTerms.contains(lowActiveFile) { seedMatch = true }
                if !lowActiveErr.isEmpty && entry.errTerms.contains(lowActiveErr) { seedMatch = true }
                if !seedMatch && !qTokens.isEmpty {
                    for tk in qTokens where entry.errTerms.contains(tk) || entry.titleTerms.contains(tk) {
                        seedMatch = true
                        break
                    }
                }
                if seedMatch { frontier.append(snapshotAtoms[i].id) }
            }
            let maxHops = max(1, min(2, policy.spreadingActivationMaxHops))
            var visited = Set(frontier)
            for hop in 1...maxHops {
                let hopFactor = hop == 1 ? 0.60 : 0.30
                var nextFrontier: [String] = []
                for srcId in frontier {
                    guard let neighbors = adjacency[srcId] else { continue }
                    for n in neighbors {
                        let boost = min(1.0, n.weight * hopFactor)
                        if boost > (graphBoost[n.targetId] ?? 0.0) {
                            graphBoost[n.targetId] = boost
                        }
                        if visited.insert(n.targetId).inserted {
                            nextFrontier.append(n.targetId)
                        }
                    }
                }
                frontier = nextFrontier
                if frontier.isEmpty { break }
            }
        }

        var scored: [(MemoryAtom, AtomIndexEntry, ScoreBreakdown)] = []
        scored.reserveCapacity(64)

        @inline(__always)
        func evaluateCandidate(at i: Int) {
            let atom = snapshotAtoms[i]
            if let kf = kindFilter, !kf.contains(atom.kind) { return }
            guard MemoryRouter.isAtomVisible(atom, lens: effectiveLens, activeVault: activeVault, activeRepo: context.repoSlug) else { return }

            let idxEntry = snapshotEntries[i]
            let sb = scoreAtom(
                atom,
                entry: idxEntry,
                repoSlug: context.repoSlug,
                lowActiveFile: lowActiveFile,
                lowActiveErr: lowActiveErr,
                qTokens: qTokens,
                qAliases: qAliases,
                qSig: qSig,
                quantizedQuery: quantizedQuery,
                atomVector: vectors[atom.id],
                spreadBoost: graphBoost[atom.id] ?? 0.0,
                weights: weights,
                fieldWeights: fieldWeights,
                now: now
            )
            // Similar letters only help to order memories that share a word. Long texts all look alike.
            let sameMeaning = quantizedQuery != nil && sb.vector >= 0.35
            let matches = isListing ? sb.graph >= 0.35 : (sb.bm25 > 0 || sameMeaning || (graphBoost[atom.id] ?? 0) >= 0.25)
            if matches {
                scored.append((atom, idxEntry, sb))
            }
        }

        if !qTokens.isEmpty && quantizedQuery == nil {
            var candidateFlags = [Bool](repeating: false, count: snapshotAtoms.count)
            for tk in qTokens {
                if let list = snapshotPostings[tk] {
                    for i in list { candidateFlags[i] = true }
                }
            }
            for tk in qAliases {
                if let list = snapshotPostings[tk] {
                    for i in list { candidateFlags[i] = true }
                }
            }
            for atomId in graphBoost.keys {
                if let i = snapshotAtomPos[atomId] { candidateFlags[i] = true }
            }
            for i in snapshotAtoms.indices where candidateFlags[i] {
                evaluateCandidate(at: i)
            }
        } else {
            for i in snapshotAtoms.indices {
                evaluateCandidate(at: i)
            }
        }

        scored.sort { $0.2.rrfScore > $1.2.rrfScore }

        // Diversity-aware MMR whole-card packing under strict `--budget-tokens` (zero truncation)
        let lambda = policy.mmrDiversityLambda
        var remaining = scored
        var selectedTokenSets: [Set<String>] = []
        var hits: [SearchHit] = []
        var used = 0
        while !remaining.isEmpty && used < budgetTokens {
            var bestIdx = 0
            var bestMmr = -Double.infinity
            let scanCap = min(remaining.count, 16)
            for i in 0..<scanCap {
                let (_, candEntry, candScore) = remaining[i]
                let tok = candEntry.cardTokens
                if used + tok > budgetTokens { continue }
                var maxSim = 0.0
                if !selectedTokenSets.isEmpty {
                    let candSet = candEntry.normTokenSet
                    for prevSet in selectedTokenSets {
                        let sim = MemoryAdmissionClassifier.tokenJaccard(candSet, prevSet)
                        if sim > maxSim { maxSim = sim }
                    }
                }
                let mmr = lambda * candScore.rrfScore - (1.0 - lambda) * maxSim * candScore.rrfScore * 1.4
                if mmr > bestMmr {
                    bestMmr = mmr
                    bestIdx = i
                }
            }
            if bestMmr == -Double.infinity { break }
            let (chosenAtom, chosenEntry, chosenScore) = remaining.remove(at: bestIdx)
            let tok = chosenEntry.cardTokens
            if used + tok <= budgetTokens {
                used += tok
                selectedTokenSets.append(chosenEntry.normTokenSet)
                hits.append(SearchHit(atom: chosenAtom, scores: chosenScore, cardTokens: tok))
            }
        }

        let omitted = max(0, scored.count - hits.count)
        let dtMs = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
        return SearchResponse(
            schemaVersion: 1,
            contractId: FerroMemoriesConstants.contractId,
            query: query,
            lens: effectiveLens.rawValue,
            budgetTokens: budgetTokens,
            usedTokens: used,
            truncatedCards: 0,
            omittedCount: omitted,
            latencyMs: dtMs,
            hits: hits
        )
    }

    /// Executes native SQLite FTS5 BM25F lookup directly against `atoms_fts`.
    public func ftsSearch(query: String, limit: Int = 50) -> [(id: String, score: Double)] {
        sqlite.ftsSearch(query: query, limit: limit)
    }

    public func buildPrimingCue(context: WorkingContext, budgetTokens: Int = 150) -> PrimingCue {
        let cap = min(150, max(32, budgetTokens))
        let q = [context.activeErrorSig, context.activeFile].filter { !$0.isEmpty }.joined(separator: " ")
        let res = search(query: q, context: context, lens: .auto, budgetTokens: 4096)
        var cards: [String] = []
        var used = 12
        for hit in res.hits {
            let line = "[\(hit.atom.kind.rawValue) · \(hit.freshnessText)] \(hit.atom.title)"
            let lineTok = max(1, (line.utf8.count + 3) / 4)
            if used + lineTok <= cap {
                used += lineTok
                cards.append(line)
            }
        }
        return PrimingCue(schemaVersion: 1, repoSlug: context.repoSlug, budgetTokens: cap, usedTokens: used, cards: cards)
    }

    public func explainRanking(query: String, atomId: String, context: WorkingContext = WorkingContext()) -> RankingExplanation? {
        guard let atom = lock.withLock({ cache in cache.atomPos[atomId].map { cache.atoms[$0] } }) else {
            return nil
        }
        let sr = search(query: query, context: context, lens: .allWork, budgetTokens: 16_000)
        guard let hit = sr.hits.first(where: { $0.id == atomId }) else { return nil }
        let intent = QueryIntentClassifier.classify(query)
        let policy = activeTuningPolicy()
        let rev = activePolicyRevision()?.revision ?? 0
        let sal = salience(for: atom.id)
        return RankingExplanation(
            query: query,
            queryIntent: intent.rawValue,
            atomId: atom.id,
            policyRevision: rev,
            policyVersion: policy.version,
            weights: policy.weights(for: intent),
            scores: hit.scores,
            salience: sal?.salience ?? atom.synapticWeight,
            salienceTier: sal?.tier ?? "warm"
        )
    }

    private func scoreAtom(
        _ atom: MemoryAtom,
        entry: AtomIndexEntry,
        repoSlug: String,
        lowActiveFile: String,
        lowActiveErr: String,
        qTokens: [String],
        qAliases: [String],
        qSig: (UInt64, UInt64, UInt64, UInt64),
        quantizedQuery: (quantized: [Int8], scale: Float)?,
        atomVector: (quantized: [Int8], scale: Float)?,
        spreadBoost: Double,
        weights: RrfWeightVector,
        fieldWeights: Bm25FieldWeights,
        now: Date
    ) -> ScoreBreakdown {
        var hits = 0.0
        let perTokenCap = max(1.0, fieldWeights.errorSig + fieldWeights.title)
        let maxHits = Double(max(1, qTokens.count)) * perTokenCap

        for tk in qTokens {
            if entry.errTerms.contains(tk) { hits += fieldWeights.errorSig }
            if entry.pathTerms.contains(tk) { hits += fieldWeights.citedPath }
            if entry.titleTerms.contains(tk) { hits += fieldWeights.title }
            if entry.summaryTerms.contains(tk) { hits += fieldWeights.summary }
        }
        for alias in qAliases {
            if entry.titleTerms.contains(alias) || entry.summaryTerms.contains(alias) { hits += fieldWeights.summary }
        }
        let bm25 = min(1.0, hits / maxHits)
        let ngramScore = CodeTokenizer.jaccard256(qSig, entry.ngramSig)
        let vector: Double
        if let qv = quantizedQuery, let av = atomVector {
            let denseCos = max(0.0, SIMDVectorMath.cosineSimilarityInt8(qv.quantized, scaleA: qv.scale, av.quantized, scaleB: av.scale))
            vector = min(1.0, 0.65 * denseCos + 0.35 * ngramScore)
        } else {
            vector = ngramScore
        }

        var graph = spreadBoost
        if !repoSlug.isEmpty && atom.repoSlug == repoSlug { graph += 0.35 }
        if !lowActiveFile.isEmpty && entry.pathTerms.contains(lowActiveFile) { graph += 0.35 }
        if !lowActiveErr.isEmpty && entry.errTerms.contains(lowActiveErr) { graph += 0.25 }
        if atom.kind == .fixPlaybook { graph += 0.12 }
        graph = min(1.0, graph)

        let fresh = atom.freshness.weight
        let trust = atom.trustTier.weight
        let hebbian = max(0.0, min(1.0, atom.synapticWeight))
        let ageDays = max(0.0, now.timeIntervalSince(atom.lastRecalledAt) / 86_400.0)
        let recency = exp(-ageDays / 90.0)

        let rawScore = (weights.bm25 * bm25)
            + (weights.dense * vector)
            + (weights.graph * graph)
            + (weights.trust * trust)
            + (weights.hebbian * hebbian)
            + (weights.recency * recency)
        // Freshness floor guaranteed >= 0.70 by RrfWeightVector.clamped() so stale/orphaned atoms always demote.
        let freshScale = (1.0 - weights.freshness) + weights.freshness * fresh
        let rrf = rawScore * freshScale
        return ScoreBreakdown(bm25: bm25, vector: vector, graph: graph, freshness: fresh, trust: trust, rrfScore: rrf)
    }

    // MARK: - Synapse Airlock & Rulebook Graduation

    @discardableResult
    public func stageSynapseEnvelope(atomId: String, channel: String) throws -> SynapseEnvelope {
        guard let atom = lock.withLock({ cache in cache.atomPos[atomId].map { cache.atoms[$0] } }) else {
            throw GuardedPipelineError.ringViolation(atomId)
        }
        do {
            guard try router.placement(of: atom).limiting(atom) == atom else { throw GuardedPipelineError.ringViolation(atomId) }
            let env = try SynapseAirlock.prepareEnvelope(atom: atom, channel: channel)
            withdrawCopies(ofAtoms: [atomId])
            try sqlite.upsertAirlock(env, notify: true)
            lock.withLock { $0.airlock.insert(env, at: 0) }
            return env
        } catch let err as GuardedPipelineError {
            let dlq = DeadLetterEntry(reason: err.code, atomId: atom.id, detail: err.localizedDescription)
            try? sqlite.appendDeadLetter(dlq, notify: true)
            lock.withLock { $0.deadLetters.insert(dlq, at: 0) }
            throw err
        }
    }

    @discardableResult
    public func approveAirlock(atomHash: String) -> Bool {
        let ok: Bool = lock.withLock { cache in
            guard let idx = cache.airlock.firstIndex(where: { $0.atomHash == atomHash }) else { return false }
            cache.airlock[idx].approved = true
            return true
        }
        if ok { _ = try? sqlite.setAirlockApproved(atomHash: atomHash, approved: true, notify: true) }
        return ok
    }

    /// The copies that may leave this Mac: approved by a person, and still backed by a memory that holds.
    public var approvedToShare: [SynapseEnvelope] {
        lock.withLock { cache in
            cache.airlock.filter { copy in
                guard copy.approved, let idx = cache.atomPos[copy.atomId] else { return false }
                return cache.atoms[idx].supersededBy == nil
            }
        }
    }

    /// The copies that reached every route they were sent on, by envelope hash. An edited memory gets a new hash.
    public var sentCopies: Set<String> {
        guard let text = sqlite.getMeta(key: Self.sentCopiesKey) else { return [] }
        return Set(text.split(separator: "\n").map(String.init))
    }

    public func markSent(_ copies: [SynapseEnvelope]) throws {
        let hashes = sentCopies.union(copies.map(\.envelopeHash))
        try sqlite.setMeta(key: Self.sentCopiesKey, value: hashes.sorted().joined(separator: "\n"), notify: true)
    }

    private static let sentCopiesKey = "sent_copies"

    /// Takes an approval back. The copy waits for review again.
    @discardableResult
    public func withdrawApproval(atomHash: String) -> Bool {
        let found: Bool = lock.withLock { cache in
            guard let idx = cache.airlock.firstIndex(where: { $0.atomHash == atomHash }) else { return false }
            cache.airlock[idx].approved = false
            return true
        }
        if found { _ = try? sqlite.setAirlockApproved(atomHash: atomHash, approved: false, notify: true) }
        return found
    }

    /// Removes the waiting and approved copies of memories that changed or are gone.
    private func withdrawCopies(ofAtoms ids: Set<String>) {
        let hashes: [String] = lock.withLock { cache in
            let gone = cache.airlock.filter { ids.contains($0.atomId) }.map(\.atomHash)
            cache.airlock.removeAll { ids.contains($0.atomId) }
            return gone
        }
        for hash in hashes { try? sqlite.deleteAirlock(atomHash: hash, notify: true) }
    }

    public func rejectAirlock(atomHash: String) {
        lock.withLock { cache in
            cache.airlock.removeAll { $0.atomHash == atomHash }
        }
        try? sqlite.deleteAirlock(atomHash: atomHash, notify: true)
    }

    public func graduateToRulebookMarkdown(atomId: String) -> String? {
        guard let atom = lock.withLock({ cache in cache.atomPos[atomId].map { cache.atoms[$0] } }) else { return nil }
        let pathSection: String
        if let firstPath = atom.citedPaths.first, !firstPath.isEmpty {
            pathSection = "mode: glob\npaths:\n  - \"\(firstPath)\""
        } else {
            pathSection = "mode: always"
        }
        return """
        ---
        description: "Graduated from FerroMemories \(atom.kind.rawValue) (\(atom.id)): \(atom.title)"
        \(pathSection)
        priority: 60
        ---

        # \(atom.title)

        - \(atom.summary)
        - **Source Atom:** `\(atom.id)` (`\(atom.contentHash)`, commit `\(atom.validAsOfCommit)`)
        """
    }

    // MARK: - Route Rules CRUD & Reorder (Persisted in SQLite)

    public func addRouteRule(_ rule: RouteRule) {
        let rules = lock.withLock { cache -> [RouteRule] in
            cache.router.addRule(rule, at: 0)
            return cache.router.userRules
        }
        try? sqlite.saveRouteRules(rules, notify: true)
    }

    @discardableResult
    public func updateRouteRule(_ rule: RouteRule) -> Bool {
        let result: (Bool, [RouteRule]) = lock.withLock { cache in
            let ok = cache.router.updateRule(rule)
            return (ok, cache.router.userRules)
        }
        if result.0 { try? sqlite.saveRouteRules(result.1, notify: true) }
        return result.0
    }

    @discardableResult
    public func moveRouteRule(from sourceIndex: Int, to destinationIndex: Int) -> Bool {
        let result: (Bool, [RouteRule]) = lock.withLock { cache in
            let ok = cache.router.moveRule(from: sourceIndex, to: destinationIndex)
            return (ok, cache.router.userRules)
        }
        if result.0 { try? sqlite.saveRouteRules(result.1, notify: true) }
        return result.0
    }

    public func removeRouteRule(id: String) {
        let rules = lock.withLock { cache -> [RouteRule] in
            _ = cache.router.removeRule(id: id)
            return cache.router.userRules
        }
        try? sqlite.saveRouteRules(rules, notify: true)
    }

    // MARK: - Optional Explicit Test Fixtures (Never Seeded by Default)

    private static func demoAtoms() -> [MemoryAtom] {
        [
            MemoryAtom(
                id: "atom_g004_sha256",
                kind: .fixPlaybook,
                title: "Recompute FIPS 180-4 SHA-256 digests in plugger.lock on provider edits",
                summary: "Resolves G004 lockfile governance verification failure across macOS, Linux, and Windows targets without loosening link_flags allowlists.",
                body: "Whenever files under providers/ or src/core/ change, recompute FIPS 180-4 SHA-256 digests in plugger.lock, verify zero shell metacharacters in link_flags, and run `ferro-architect governance --json` + `ferro-architect verify --json`.",
                vaultId: "helms-ai",
                ring: .ring2Team,
                harnessId: "claude",
                repoSlug: "helms-ai/ferro-memories",
                validAsOfCommit: "8233b1b",
                citedPaths: ["plugger.lock", "src/core/router.ferro"],
                errorSig: "G004",
                confidence: 0.98,
                synapticWeight: 0.94,
                recallCount: 19,
                pinned: true,
                corroborationCount: 3,
                trustTier: .selfAuthored
            ),
            MemoryAtom(
                id: "atom_ferro_pubfn",
                kind: .gotcha,
                title: "Export cross-namespace string constants as pub fn in Ferro v0.2.0",
                summary: "Avoids self-host add %Buf 0, 0 codegen pitfall when sharing version or contract IDs across namespaces.",
                body: "In self-hosted Ferro v0.2.0, always export cross-namespace string constants as `pub fn name() -> str { \"...\" }` rather than `pub const NAME: str`. Validated across ferro-ui, ferro-plugger, and ferro-memories.",
                vaultId: "helms-ai",
                ring: .ring2Team,
                harnessId: "codex",
                repoSlug: "helms-ai/ferro-memories",
                validAsOfCommit: "8233b1b",
                citedPaths: ["src/core/version.ferro"],
                errorSig: "CODEGEN_BUF",
                confidence: 0.96,
                synapticWeight: 0.91,
                recallCount: 14,
                pinned: true,
                corroborationCount: 3,
                trustTier: .corroborated
            ),
            MemoryAtom(
                id: "atom_synapse_novec",
                kind: .architecture,
                title: "Sync signed Merkle-DAG atoms across Synapse, never raw embedding vectors",
                summary: "Prevents embedding-inversion leaks and allows each node to embed locally using Apple NaturalLanguage, CoreML, or Ollama.",
                body: "All Ring 1–3 Synapse envelopes carry Ed25519-signed, BLAKE3 content-addressed redacted atoms (`vector_bytes_omitted: true`). Receiving peers decrypt and embed into their own local vector space; Ring 0 episodes trigger hard `E_RING_VIOLATION`.",
                vaultId: "helms-ai",
                ring: .ring2Team,
                harnessId: "antigravity",
                repoSlug: "helms-ai/ferro-memories",
                validAsOfCommit: "8233b1b",
                citedPaths: ["src/core/synapse.ferro"],
                errorSig: "E_RING_VIOLATION",
                confidence: 0.97,
                synapticWeight: 0.89,
                recallCount: 11,
                pinned: true,
                corroborationCount: 2,
                trustTier: .codeowners
            ),
            MemoryAtom(
                id: "atom_mcp_boundary",
                kind: .decision,
                title: "Keep MCP server strictly on stdio JSON-RPC 2.0 -> CLI dispatcher boundary",
                summary: "Guarantees 1:1 GUI == CLI == MCP parity and enforces GuardedPipeline fail-closed rules in one process.",
                body: "Every MCP tool in `McpServer.swift` maps 1:1 onto `CommandDispatcher`, sharing identical `--budget-tokens` whole-card packing, `RedactorChain`, and JSONL audit logging.",
                vaultId: "helms-ai",
                ring: .ring2Team,
                harnessId: "antigravity",
                repoSlug: "helms-ai/ferro-memories",
                validAsOfCommit: "1855165",
                citedPaths: ["hosts/macos-swiftui/Sources/FerroMemoriesCli/McpServer.swift"],
                confidence: 0.95,
                synapticWeight: 0.88,
                recallCount: 9,
                trustTier: .selfAuthored
            ),
            MemoryAtom(
                id: "atom_termset_index",
                kind: .fixPlaybook,
                title: "Pre-tokenize code terms into O(1) Set index for < 10 ms Swift retrieval",
                summary: "Replaces per-query ICU String.contains scans with precomputed camelCase/snake_case term sets and 128-bit char 3-gram bitmasks.",
                body: "Dropped 1,000-atom Debug `-Onone` hybrid search from 20 ms to < 3 ms while maintaining exact token (`G004`) and conceptual paraphrase top-1 recall.",
                vaultId: "helms-ai",
                ring: .ring2Team,
                harnessId: "claude",
                repoSlug: "helms-ai/ferro-memories",
                validAsOfCommit: "8543346",
                citedPaths: ["hosts/macos-swiftui/Sources/FerroMemoriesKit/CognitiveEngine.swift"],
                errorSig: "PERF_BUDGET",
                confidence: 0.96,
                synapticWeight: 0.86,
                recallCount: 7,
                corroborationCount: 2,
                trustTier: .selfAuthored
            ),
            MemoryAtom(
                id: "atom_pref_tokens",
                kind: .preference,
                title: "Cap priming hooks at <= 150 tokens and search cards at 600 whole tokens",
                summary: "Never inject full transcripts into system prompts; use 2-step progressive disclosure (`search` -> `get`) to eliminate context-window tax.",
                body: "Agents receive a compact 1-hop cue (`<= 150` tokens) on SessionStart and query whole compact cards (`--budget-tokens 600`, `truncated_cards == 0`) on demand.",
                vaultId: "personal",
                ring: .ring1Personal,
                harnessId: "claude",
                repoSlug: "helms-ai/ferro-memories",
                validAsOfCommit: "1855165",
                citedPaths: ["plugin/skills/ferro-memories/SKILL.md"],
                confidence: 0.99,
                synapticWeight: 0.92,
                recallCount: 16,
                pinned: true,
                trustTier: .selfAuthored
            ),
            MemoryAtom(
                id: "atom_legacy_v01",
                kind: .architecture,
                title: "Legacy vector blob replication replaced by signed Merkle-DAG",
                summary: "Deprecated v0.1 approach; 2 cited files modified since commit 4a91c02 and superseded by atom_synapse_novec.",
                body: "Historical design superseded after Trap 5 audit identified embedding-inversion risk and cross-model incompatibility when shipping raw float vectors.",
                vaultId: "helms-ai",
                ring: .ring2Team,
                harnessId: "claude",
                repoSlug: "helms-ai/ferro-memories",
                validAsOfCommit: "4a91c02",
                citedPaths: ["src/core/synapse.ferro"],
                confidence: 0.61,
                synapticWeight: 0.34,
                recallCount: 3,
                trustTier: .singlePeer,
                supersededBy: "atom_synapse_novec",
                freshness: .drifted,
                driftedFileCount: 2
            ),
            MemoryAtom(
                id: "atom_open_winui",
                kind: .openThread,
                title: "Run native WinUI 3 & Wayland integration tests on target OS runners",
                summary: "Cross-compiled core objects and typed hosts are complete; schedule native Windows 11 and Linux Wayland runtime smoke tests.",
                body: "Verify `dotnet build FerroMemories.csproj -c Release -r win-x64` on Windows 11 and `meson setup build` on Ubuntu Wayland with live `ferro-memories-core`.",
                vaultId: "helms-ai",
                ring: .ring2Team,
                harnessId: "codex",
                repoSlug: "helms-ai/ferro-memories",
                validAsOfCommit: "0a48b1f",
                citedPaths: ["hosts/windows-winui3/FerroMemories.csproj", "hosts/linux-gtk4-wayland/ferro_memories_gtk4.py"],
                confidence: 0.89,
                synapticWeight: 0.72,
                recallCount: 2,
                trustTier: .codeowners,
                freshness: .aged
            ),
            MemoryAtom(
                id: "atom_iso_canary",
                kind: .decision,
                title: "Client NDA billing architecture codename XENON_ISOLATED_9942",
                summary: "Strictly isolated Ring-0 client workspace note; zero visibility in Auto, Personal, or All Work lenses.",
                body: "Demonstrates Trap 5 cross-vault boundary isolation. Only visible when the Retrieval Context Lens is explicitly switched to Isolated Vault (`isolated-client`).",
                vaultId: "isolated-client",
                ring: .ring0Subconscious,
                harnessId: "claude",
                repoSlug: "client-acme/billing-core",
                validAsOfCommit: "9f11a02",
                citedPaths: ["clients/acme/billing.swift"],
                confidence: 0.95,
                synapticWeight: 0.84,
                recallCount: 1,
                trustTier: .selfAuthored
            ),
        ]
    }

    private static func demoAirlock(from atoms: [MemoryAtom]) -> [SynapseEnvelope] {
        atoms.prefix(2).compactMap { try? SynapseAirlock.prepareEnvelope(atom: $0, channel: "helms-ai/ferro-memories") }
    }
}
