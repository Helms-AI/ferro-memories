import Foundation
import NaturalLanguage
import os

// MARK: - Hybrid Code-Aware BM25F + Dense + 1-Hop Graph RRF Retriever & Thread-Safe BrainStore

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

            // Split on punctuation and camelCase transitions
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

    /// Dual 64-bit (128-bit) char 3-gram binary vector signature for fast zero-download dense similarity.
    public static func ngramSignature(_ text: String, maxChars: Int = 96) -> (UInt64, UInt64) {
        let bytes = Array(text.lowercased().utf8.prefix(maxChars))
        guard bytes.count >= 3 else { return (0, 0) }
        var m1: UInt64 = 0
        var m2: UInt64 = 0
        for i in 0..<(bytes.count - 2) {
            let a = UInt64(bytes[i])
            let b = UInt64(bytes[i + 1])
            let c = UInt64(bytes[i + 2])
            let h1 = (a &* 31 ^ b &* 131 ^ c &* 257) & 63
            let h2 = (a &* 59 ^ b &* 193 ^ c &* 311) & 63
            m1 |= (1 << h1)
            m2 |= (1 << h2)
        }
        return (m1, m2)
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
        let ngramSig: (UInt64, UInt64)

        init(atom: MemoryAtom) {
            self.titleTerms = Set(CodeTokenizer.tokenize(atom.title))
            self.summaryTerms = Set(CodeTokenizer.tokenize(atom.summary))
            self.errTerms = Set(CodeTokenizer.tokenize(atom.errorSig))
            self.pathTerms = Set(CodeTokenizer.tokenize(atom.citedPaths.joined(separator: " ")))
            let tSig = CodeTokenizer.ngramSignature(atom.title, maxChars: 96)
            let sSig = CodeTokenizer.ngramSignature(atom.summary, maxChars: 96)
            self.ngramSig = (tSig.0 | sSig.0, tSig.1 | sSig.1)
        }
    }

    private struct State: Codable {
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

    private struct RuntimeState {
        var persisted: State
        var index: [String: AtomIndexEntry]
    }

    private let lock: OSAllocatedUnfairLock<RuntimeState>
    private let persistenceURL: URL?

    public init(persistenceURL: URL? = nil, seedDemoData: Bool = false) {
        self.persistenceURL = persistenceURL
        let initial: State
        if let url = persistenceURL,
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(State.self, from: data) {
            initial = decoded
        } else {
            let seededAtoms = seedDemoData ? Self.demoAtoms() : []
            let seededAirlock = seedDemoData ? Self.demoAirlock(from: seededAtoms) : []
            initial = State(
                atoms: seededAtoms,
                episodes: [],
                deadLetters: [],
                airlock: seededAirlock,
                redactionsApplied: seedDemoData ? 3 : 0,
                jsonlCursors: [:],
                router: .default,
                activeLens: .auto,
                activeEmbedderId: SmartAutoDetect.recommendedEmbedderId()
            )
        }
        var idxMap: [String: AtomIndexEntry] = [:]
        idxMap.reserveCapacity(initial.atoms.count)
        for a in initial.atoms { idxMap[a.id] = AtomIndexEntry(atom: a) }
        self.lock = OSAllocatedUnfairLock(initialState: RuntimeState(persisted: initial, index: idxMap))
    }

    public static func defaultPersistenceURL() -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent(".config/ferro-memories/brain_store.json")
    }

    // MARK: - Snapshots & Mutations

    public var atoms: [MemoryAtom] { lock.withLock { $0.persisted.atoms } }
    public var deadLetters: [DeadLetterEntry] { lock.withLock { $0.persisted.deadLetters } }
    public var airlockQueue: [SynapseEnvelope] { lock.withLock { $0.persisted.airlock } }
    public var redactionsApplied: Int { lock.withLock { $0.persisted.redactionsApplied } }
    public var router: MemoryRouter { lock.withLock { $0.persisted.router } }
    public var activeLens: ContextLens {
        get { lock.withLock { $0.persisted.activeLens } }
        set { lock.withLock { $0.persisted.activeLens = newValue }; save() }
    }
    public var activeEmbedderId: String {
        get { lock.withLock { $0.persisted.activeEmbedderId } }
        set { lock.withLock { $0.persisted.activeEmbedderId = newValue }; save() }
    }

    public func statusSnapshot() -> BrainStatusSnapshot {
        lock.withLock { rs in
            let s = rs.persisted
            var fresh = 0, aged = 0, drifted = 0, orphaned = 0
            for a in s.atoms {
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
                atomsCount: s.atoms.count,
                episodesCount: s.episodes.count,
                redactionsApplied: s.redactionsApplied,
                deadLettersCount: s.deadLetters.count,
                airlockPendingCount: s.airlock.filter { !$0.approved }.count,
                freshCount: fresh,
                agedCount: aged,
                driftedCount: drifted,
                orphanedCount: orphaned,
                activeLens: s.activeLens.rawValue,
                activeEmbedder: s.activeEmbedderId
            )
        }
    }

    @discardableResult
    public func remember(_ rawAtom: MemoryAtom) throws -> MemoryAtom {
        for p in rawAtom.citedPaths where MemoryRouter.isHardExcludedPath(p) {
            lock.withLock {
                $0.persisted.deadLetters.append(DeadLetterEntry(reason: "E_SECRET_PATH_EXCLUDED", atomId: rawAtom.id, detail: p))
            }
            save()
            throw GuardedPipelineError.secretPathExcluded(p)
        }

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
        clean.contentHash = MemoryAtom.computeHash(kind: clean.kind, title: clean.title, summary: clean.summary)

        let finalClean = clean
        let entry = AtomIndexEntry(atom: finalClean)
        lock.withLock { rs in
            rs.persisted.redactionsApplied += totalRed
            if let idx = rs.persisted.atoms.firstIndex(where: { $0.id == finalClean.id }) {
                rs.persisted.atoms[idx] = finalClean
            } else {
                rs.persisted.atoms.append(finalClean)
            }
            rs.index[finalClean.id] = entry
        }
        save()
        return finalClean
    }

    public func getAtom(id: String) -> MemoryAtom? {
        lock.withLock { rs in
            guard let idx = rs.persisted.atoms.firstIndex(where: { $0.id == id }) else { return nil }
            // Hebbian reinforcement on direct recall
            rs.persisted.atoms[idx].recallCount += 1
            let w = rs.persisted.atoms[idx].synapticWeight
            rs.persisted.atoms[idx].synapticWeight = min(1.0, w + 0.12 * (1.0 - w))
            rs.persisted.atoms[idx].lastRecalledAt = Date()
            return rs.persisted.atoms[idx]
        }
    }

    @discardableResult
    public func pin(id: String, pinned: Bool) -> MemoryAtom? {
        let updated: MemoryAtom? = lock.withLock { rs in
            guard let idx = rs.persisted.atoms.firstIndex(where: { $0.id == id }) else { return nil }
            rs.persisted.atoms[idx].pinned = pinned
            return rs.persisted.atoms[idx]
        }
        save()
        return updated
    }

    @discardableResult
    public func forget(id: String) -> Bool {
        let removed: Bool = lock.withLock { rs in
            let before = rs.persisted.atoms.count
            rs.persisted.atoms.removeAll { $0.id == id }
            rs.index.removeValue(forKey: id)
            return rs.persisted.atoms.count < before
        }
        save()
        return removed
    }

    @discardableResult
    public func supersede(oldId: String, with newAtom: MemoryAtom) throws -> MemoryAtom {
        let storedNew = try remember(newAtom)
        lock.withLock { rs in
            if let idx = rs.persisted.atoms.firstIndex(where: { $0.id == oldId }) {
                rs.persisted.atoms[idx].supersededBy = storedNew.id
                rs.persisted.atoms[idx].freshness = .orphaned
            }
        }
        save()
        return storedNew
    }

    public func evaluateGitFreshness(headCommit: String, modifiedPaths: Set<String>, deletedPaths: Set<String>) {
        lock.withLock { rs in
            for idx in rs.persisted.atoms.indices {
                if rs.persisted.atoms[idx].supersededBy != nil {
                    rs.persisted.atoms[idx].freshness = .orphaned
                    continue
                }
                guard rs.persisted.atoms[idx].validAsOfCommit != headCommit else { continue }
                let cited = rs.persisted.atoms[idx].citedPaths
                if cited.contains(where: { deletedPaths.contains($0) }) {
                    rs.persisted.atoms[idx].freshness = .orphaned
                    rs.persisted.atoms[idx].driftedFileCount = cited.filter { deletedPaths.contains($0) }.count
                } else {
                    let modCount = cited.filter { modifiedPaths.contains($0) }.count
                    if modCount > 0 {
                        rs.persisted.atoms[idx].freshness = .drifted
                        rs.persisted.atoms[idx].driftedFileCount = modCount
                    }
                }
            }
        }
        save()
    }

    // MARK: - Trap 1: Deterministic Signal Extractor & Byte-Offset JSONL Ingestion

    public func ingestSession(_ turns: [EpisodicTurn], headCommit: String = "8233b1b") -> SleepReport {
        let t0 = DispatchTime.now().uptimeNanoseconds
        var seenRetries = Set<String>()
        var stripped = 0
        var folded = 0
        var promoted = 0

        for t in turns {
            lock.withLock { $0.persisted.episodes.append(t) }
            if !t.verifiedFix {
                stripped += max(1, t.rawOutput.split(separator: "\n", omittingEmptySubsequences: false).count)
                let sigKey = "\(t.repoSlug)|\(t.errorSig)|\(t.citedPath)"
                if !seenRetries.insert(sigKey).inserted {
                    folded += 1
                }
            } else {
                let compactSummary = String(t.rawOutput.prefix(220))
                let atom = MemoryAtom(
                    id: "fix_\(t.id)",
                    kind: .fixPlaybook,
                    title: t.title,
                    summary: compactSummary,
                    body: t.rawOutput,
                    vaultId: "helms-ai",
                    ring: .ring2Team,
                    harnessId: t.harnessId,
                    repoSlug: t.repoSlug,
                    validAsOfCommit: headCommit,
                    citedPaths: t.citedPath.isEmpty ? [] : [t.citedPath],
                    errorSig: t.errorSig,
                    trustTier: .selfAuthored
                )
                if (try? remember(atom)) != nil {
                    promoted += 1
                }
            }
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

    /// Incremental byte-offset JSONL ingestion (< 50 ms) for live harness transcript files.
    public func syncJsonlFile(at url: URL, harnessId: String, repoSlug: String) -> Int {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return 0 }
        defer { try? handle.close() }
        let key = url.path
        let cursor = lock.withLock { $0.persisted.jsonlCursors[key] ?? 0 }
        do {
            try handle.seek(toOffset: cursor)
            guard let chunk = try handle.readToEnd(), !chunk.isEmpty,
                  let text = String(data: chunk, encoding: .utf8) else { return 0 }
            let newOffset = cursor + UInt64(chunk.count)
            let lines = text.split(separator: "\n")
            var turns: [EpisodicTurn] = []
            for (idx, line) in lines.enumerated() {
                let s = String(line)
                let verified = s.contains("VERIFIED FIX") || s.contains("\"verified\":true")
                turns.append(EpisodicTurn(
                    id: "\(harnessId)_\(newOffset)_\(idx)",
                    harnessId: harnessId,
                    repoSlug: repoSlug,
                    title: String(s.prefix(90)),
                    rawOutput: s,
                    verifiedFix: verified,
                    byteOffset: newOffset
                ))
            }
            _ = ingestSession(turns)
            lock.withLock { $0.persisted.jsonlCursors[key] = newOffset }
            save()
            return lines.count
        } catch {
            return 0
        }
    }

    /// REM Sleep Consolidation: dedupes, applies decay to unpinned/uncorroborated items, stages Ring 2 candidates into Airlock.
    public func runRemSleep(elapsedDays: Int = 30) -> SleepReport {
        let t0 = DispatchTime.now().uptimeNanoseconds
        let (duplicatesFolded, pruned, staged): (Int, Int, Int) = lock.withLock { rs in
            var dupCount = 0
            var pruneCount = 0
            var stageCount = 0
            var seenHashes = Set<String>()
            var kept: [MemoryAtom] = []
            for var atom in rs.persisted.atoms {
                if !seenHashes.insert(atom.contentHash).inserted {
                    dupCount += 1
                    continue
                }
                if !atom.pinned && atom.corroborationCount < 2 {
                    let steps = max(0, elapsedDays / 30)
                    for _ in 0..<steps {
                        atom.synapticWeight *= 0.75
                    }
                    if atom.synapticWeight < 0.15 && atom.freshness == .orphaned {
                        pruneCount += 1
                        continue
                    }
                }
                kept.append(atom)
                if atom.ring == .ring2Team && atom.freshness == .fresh && !rs.persisted.airlock.contains(where: { $0.atomHash == atom.contentHash }) {
                    if let env = try? SynapseAirlock.prepareEnvelope(atom: atom, channel: atom.repoSlug) {
                        rs.persisted.airlock.append(env)
                        stageCount += 1
                    }
                }
            }
            rs.persisted.atoms = kept
            return (dupCount, pruneCount, stageCount)
        }
        save()
        let dtMs = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
        return SleepReport(
            episodesIngested: 0,
            noiseLinesStripped: 0,
            duplicatesFolded: duplicatesFolded,
            atomsPromoted: 0,
            atomsPruned: pruned,
            airlockStaged: staged,
            durationMs: dtMs
        )
    }

    // MARK: - Trap 3 & 4: Hybrid Search + Bounded Whole-Card Packer + <= 150-Token Priming

    public func search(
        query: String,
        context: WorkingContext = WorkingContext(),
        lens: ContextLens? = nil,
        activeVault: String = "helms-ai",
        budgetTokens: Int = 600,
        kindFilter: Set<AtomKind>? = nil
    ) -> SearchResponse {
        let t0 = DispatchTime.now().uptimeNanoseconds
        let effectiveLens = lens ?? activeLens
        let qTokens = CodeTokenizer.tokenize(query)
        let qAliases = qTokens.compactMap { CodeTokenizer.expandAlias($0) }
        let qSig = CodeTokenizer.ngramSignature(query, maxChars: 128)
        let lowActiveFile = context.activeFile.lowercased()
        let lowActiveErr = context.activeErrorSig.lowercased()
        let (snapshotAtoms, snapshotIndex) = lock.withLock { ($0.persisted.atoms, $0.index) }

        var scored: [(MemoryAtom, ScoreBreakdown)] = []
        scored.reserveCapacity(64)

        for atom in snapshotAtoms {
            if let kf = kindFilter, !kf.contains(atom.kind) { continue }
            guard MemoryRouter.isAtomVisible(atom, lens: effectiveLens, activeVault: activeVault, activeRepo: context.repoSlug) else { continue }

            let idxEntry = snapshotIndex[atom.id] ?? AtomIndexEntry(atom: atom)
            let sb = scoreAtom(atom, entry: idxEntry, repoSlug: context.repoSlug, lowActiveFile: lowActiveFile, lowActiveErr: lowActiveErr, qTokens: qTokens, qAliases: qAliases, qSig: qSig)
            let matches = qTokens.isEmpty ? (sb.graph >= 0.35) : (sb.bm25 > 0.0 || sb.vector >= 0.35)
            if matches {
                scored.append((atom, sb))
            }
        }

        scored.sort { $0.1.rrfScore > $1.1.rrfScore }

        var hits: [SearchHit] = []
        var used = 0
        for (atom, sb) in scored {
            let tok = atom.compactCardTokens
            if used + tok <= budgetTokens {
                used += tok
                hits.append(SearchHit(atom: atom, scores: sb, cardTokens: tok))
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

    private func scoreAtom(
        _ atom: MemoryAtom,
        entry: AtomIndexEntry,
        repoSlug: String,
        lowActiveFile: String,
        lowActiveErr: String,
        qTokens: [String],
        qAliases: [String],
        qSig: (UInt64, UInt64)
    ) -> ScoreBreakdown {
        var hits = 0.0
        let maxHits = Double(max(1, qTokens.count * 6))

        for tk in qTokens {
            if entry.errTerms.contains(tk) { hits += 4.0 }
            if entry.pathTerms.contains(tk) { hits += 3.0 }
            if entry.titleTerms.contains(tk) { hits += 3.0 }
            if entry.summaryTerms.contains(tk) { hits += 2.0 }
        }
        for alias in qAliases {
            if entry.titleTerms.contains(alias) || entry.summaryTerms.contains(alias) { hits += 2.0 }
        }
        let bm25 = min(1.0, hits / maxHits)
        let vector = CodeTokenizer.jaccard128(qSig, entry.ngramSig)

        var graph = 0.0
        if !repoSlug.isEmpty && atom.repoSlug == repoSlug { graph += 0.35 }
        if !lowActiveFile.isEmpty && entry.pathTerms.contains(lowActiveFile) { graph += 0.35 }
        if !lowActiveErr.isEmpty && entry.errTerms.contains(lowActiveErr) { graph += 0.25 }
        if atom.kind == .fixPlaybook { graph += 0.12 }
        graph = min(1.0, graph)

        let fresh = atom.freshness.weight
        let trust = atom.trustTier.weight
        let rrf = (0.48 * bm25 + 0.22 * vector + 0.18 * graph + 0.12 * trust) * fresh
        return ScoreBreakdown(bm25: bm25, vector: vector, graph: graph, freshness: fresh, trust: trust, rrfScore: rrf)
    }

    // MARK: - Synapse Airlock & Rulebook Graduation

    @discardableResult
    public func stageSynapseEnvelope(atomId: String, channel: String) throws -> SynapseEnvelope {
        guard let atom = lock.withLock({ $0.persisted.atoms.first(where: { $0.id == atomId }) }) else {
            throw GuardedPipelineError.ringViolation(atomId)
        }
        do {
            let env = try SynapseAirlock.prepareEnvelope(atom: atom, channel: channel)
            lock.withLock { $0.persisted.airlock.append(env) }
            save()
            return env
        } catch let err as GuardedPipelineError {
            lock.withLock {
                $0.persisted.deadLetters.append(DeadLetterEntry(reason: err.code, atomId: atom.id, detail: err.localizedDescription))
            }
            save()
            throw err
        }
    }

    @discardableResult
    public func approveAirlock(atomHash: String) -> Bool {
        let ok: Bool = lock.withLock { rs in
            guard let idx = rs.persisted.airlock.firstIndex(where: { $0.atomHash == atomHash }) else { return false }
            rs.persisted.airlock[idx].approved = true
            return true
        }
        save()
        return ok
    }

    public func rejectAirlock(atomHash: String) {
        lock.withLock { rs in
            rs.persisted.airlock.removeAll { $0.atomHash == atomHash }
        }
        save()
    }

    public func graduateToRulebookMarkdown(atomId: String) -> String? {
        guard let atom = lock.withLock({ $0.persisted.atoms.first(where: { $0.id == atomId }) }) else { return nil }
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

    // MARK: - Persistence & Seeded Demo Corpus

    private func save() {
        guard let url = persistenceURL else { return }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = lock.withLock { try? JSONEncoder().encode($0.persisted) }
        if let data { try? data.write(to: url, options: .atomic) }
    }

    public func addRouteRule(_ rule: RouteRule) {
        lock.withLock { rs in
            rs.persisted.router.userRules.insert(rule, at: 0)
        }
        save()
    }

    public func removeRouteRule(id: String) {
        lock.withLock { rs in
            rs.persisted.router.userRules.removeAll { $0.id == id }
        }
        save()
    }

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
