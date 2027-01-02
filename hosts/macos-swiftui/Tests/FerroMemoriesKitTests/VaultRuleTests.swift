import FerroMemoriesKit
import Foundation
import XCTest

/// The rules that the Vaults screen shows must decide where a memory is saved.
final class VaultRuleTests: XCTestCase {
    private var store = BrainStore(persistenceURL: nil)

    override func setUp() { store = BrainStore(persistenceURL: nil) }

    private func memory(_ paths: [String], ring: TrustRing = .ring2Team, vault: String = "helms-ai", repo: String = "acme/shop") -> MemoryAtom {
        MemoryAtom(kind: .decision, title: "Acme pays in 60 days", summary: "Others have 30 days.", vaultId: vault, ring: ring, repoSlug: repo, validAsOfCommit: "aaa", citedPaths: paths)
    }

    private func project(_ files: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("rules-\(UUID().uuidString)/shop")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
        for (name, text) in files { try text.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        return root
    }

    func testAnIsolatedRuleKeepsTheMemoryOnThisMac() throws {
        let saved = try store.remember(memory(["clients/acme/billing.ferro"]))
        XCTAssertEqual(saved.ring, .ring0Subconscious)
        XCTAssertEqual(saved.vaultId, "isolated-client")
    }

    func testTheStrictestOfSeveralFilesDecides() throws {
        XCTAssertEqual(try store.remember(memory(["src/cart.ferro", "clients/acme/billing.ferro"])).ring, .ring0Subconscious)
        XCTAssertEqual(try store.remember(memory(["clients/acme/billing.ferro", "src/cart.ferro"])).ring, .ring0Subconscious)
    }

    func testARuleIsALimitAndNeverSendsAMemoryFurther() throws {
        store.addRouteRule(RouteRule(id: "drafts", pathContains: "drafts/", vaultId: "helms-ai", ring: .ring1Personal))
        XCTAssertEqual(try store.remember(memory(["drafts/a.md"])).ring, .ring1Personal)
        XCTAssertEqual(try store.remember(memory(["drafts/a.md"], ring: .ring0Subconscious)).ring, .ring0Subconscious)
    }

    func testTheRuleForEverythingElseIsOnlyADefault() throws {
        let chosen = try store.remember(memory(["src/cart.ferro"]))
        XCTAssertEqual([chosen.ring.rawValue, chosen.vaultId == "helms-ai" ? 1 : 0], [2, 1], "the person chose this")
        let unchosen = try store.remember(memory(["src/cart.ferro"]), unchosen: [.vault, .ring])
        XCTAssertEqual(unchosen.ring, .ring1Personal)
        XCTAssertEqual(unchosen.vaultId, "personal")
        XCTAssertEqual(try store.remember(memory(["src/a.ferro"], repo: "Helms-AI/workshop"), unchosen: [.vault, .ring]).ring, .ring2Team)
    }

    func testTheProjectsOwnFileCounts() throws {
        let root = try project([
            ".ferro-memories.toml": "default_vault = \"shop\"\nmax_ring = 1\n\n[[rules]]\nid = \"bank\"\npath_glob = \"src/bank/**\"\nvault_id = \"bank\"\nring = 2\nisolated = true\n",
            ".memoriesignore": "scratch/**\n",
        ])
        let usual = try store.remember(memory(["src/cart.ferro"]), repoRoot: root, unchosen: [.vault])
        XCTAssertEqual(usual.vaultId, "shop", "the project's own default beats the rule for everything else")
        XCTAssertEqual(usual.ring, .ring1Personal)
        let isolated = try store.remember(memory(["src/bank/api.ferro"]), repoRoot: root)
        XCTAssertEqual(isolated.ring, .ring0Subconscious)
        XCTAssertTrue(MemoryRouter.isIsolatedVault(isolated.vaultId), isolated.vaultId)
        XCTAssertFalse(MemoryRouter.isAtomVisible(isolated, lens: .auto, activeVault: "helms-ai", activeRepo: "acme/shop"))
        XCTAssertThrowsError(try store.remember(memory(["scratch/idea.md"]), repoRoot: root)) {
            XCTAssertEqual(($0 as? GuardedPipelineError)?.code, "E_PATH_IGNORED")
        }
    }

    func testSleepDoesNotOfferAnOldMemoryThatARuleKeepsHere() throws {
        store.removeRouteRule(id: "rule_clients_isolated")
        let old = try store.remember(memory(["clients/acme/billing.ferro"]))
        XCTAssertEqual(old.ring, .ring2Team)
        store.addRouteRule(RouteRule(id: "clients", pathContains: "clients/", vaultId: "isolated-client", ring: .ring0Subconscious, isolated: true))
        store.runRemSleep(options: SleepOptions(removesUnused: false, offersToShare: true))
        XCTAssertTrue(store.airlockQueue.isEmpty)
        XCTAssertEqual(store.memoriesOutsideRules().map(\.id), [old.id])
        XCTAssertEqual(store.applyRules(), 1)
        XCTAssertEqual(store.atoms.first?.ring, .ring0Subconscious)
        XCTAssertTrue(store.memoriesOutsideRules().isEmpty)
    }

    func testTheSimulatorSaysWhatRememberDoes() throws {
        store.addRouteRule(RouteRule(id: "bank", pathContains: "bank/", vaultId: "bank", ring: .ring2Team, isolated: true))
        let trace = store.router.routeExplain(path: "bank/api.ferro", gitOrg: "acme")
        let saved = try store.remember(memory(["bank/api.ferro"]), unchosen: [.vault, .ring])
        XCTAssertEqual(trace.vaultId, saved.vaultId)
        XCTAssertEqual(trace.ring, saved.ring.rawValue)
    }
}
