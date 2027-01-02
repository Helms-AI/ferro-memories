@testable import FerroMemories
import FerroMemoriesKit
import SwiftUI
import XCTest

final class VaultsPresentationTests: XCTestCase {
    private func memory(_ title: String, _ path: String, repo: String = "acme/shop", ring: TrustRing = .ring2Team, vault: String = "helms-ai") -> MemoryAtom {
        MemoryAtom(id: title, kind: .decision, title: title, summary: "S", vaultId: vault, ring: ring, repoSlug: repo, validAsOfCommit: "a", citedPaths: [path])
    }

    private func screen(_ atoms: [MemoryAtom], router: MemoryRouter = .default, outside: Int = 0) -> VaultsPresentation {
        VaultsPresentation(router: router, atoms: atoms, outsideRules: outside)
    }

    func testRulesReadAsSentencesInTheirOrder() {
        let rows = screen([]).rules
        XCTAssertEqual(rows.map(\.condition), ["Files under clients/", "Projects of Helms-AI", "Everything else"])
        XCTAssertEqual(rows.map(\.result), ["This Mac only, hidden until you choose its vault", "At most your team", "Your own devices, unless someone chooses otherwise"])
        XCTAssertEqual(rows.map(\.vault), ["isolated-client", "helms-ai", "personal"])
    }

    func testEveryConditionOfARuleIsNamed() {
        let rule = RouteRule(id: "x", gitOrg: "acme", branch: "release", harness: "codex", vaultId: "v", ring: .ring1Personal, pathGlob: "**/*.sql", atomKind: "Gotcha", tag: "db")
        XCTAssertEqual(
            VaultsPresentation.condition(of: rule),
            "Files that match **/*.sql, projects of acme, branch release, memories from codex, kind Trap, tag db"
        )
    }

    func testEachRuleCountsTheMemoriesItDecides() {
        let shown = screen([memory("A", "clients/a.md"), memory("B", "src/b.md"), memory("C", "src/c.md"), memory("D", "src/d.md", repo: "Helms-AI/x")])
        XCTAssertEqual(shown.rules.map(\.memories), [1, 1, 2])
    }

    func testTheHeadlineSaysWhetherTheRulesHold() {
        XCTAssertEqual(screen([]).headline, "Every memory follows your rules")
        XCTAssertEqual(screen([], outside: 1).headline, "1 memory goes further than your rules allow")
        XCTAssertEqual(screen([], outside: 3).headline, "3 memories go further than your rules allow")
    }

    func testVaultsAreListedWithTheirMemories() {
        let vaults = screen([memory("A", "a", vault: "personal"), memory("B", "b"), memory("C", "c")]).vaults
        XCTAssertEqual(vaults.map(\.name), ["helms-ai", "personal", "isolated-client"])
        XCTAssertEqual(vaults.map(\.memories), [2, 1, 0])
    }

    func testTheAnswerForAFileIsASentence() {
        let router = MemoryRouter.default
        func answer(_ path: String) -> String { VaultsPresentation.answer(router.routeExplain(path: path, gitOrg: "acme"), router: router).text }
        XCTAssertEqual(answer("clients/acme/bill.md"), "This Mac only, hidden until you choose its vault. Rule 1 decides: files under clients/.")
        XCTAssertEqual(answer("src/cart.md"), "Your own devices, unless someone chooses otherwise. Rule 3 decides: everything else.")
        XCTAssertEqual(answer(".env.production"), "Never saved. Files like this hold secrets.")
        XCTAssertEqual(VaultsPresentation.answer(router.routeExplain(path: "tmp/a", ignoreGlobs: ["tmp/**"]), router: router).text, "Never saved. The project's own file excludes this path.")
    }

    func testEditingARuleKeepsTheConditionsTheFormDoesNotShow() {
        let old = RouteRule(id: "org", gitOrg: "acme", branch: "main", vaultId: "work", ring: .ring2Team, retentionTtlDays: 90, tag: "db")
        var draft = RuleDraft(old)
        draft.reach = .devices
        let new = draft.rule
        XCTAssertEqual([new.id, new.gitOrg, new.branch, new.tag, new.vaultId], ["org", "acme", "main", "db", "work"])
        XCTAssertEqual(new.ring, .ring1Personal)
        XCTAssertEqual(new.retentionTtlDays, 90)
    }

    func testAnIsolatedRuleNamesItsVaultSo() {
        var draft = RuleDraft()
        draft.folder = " clients/acme "
        draft.vault = "acme"
        draft.reach = .isolated
        XCTAssertEqual([draft.rule.pathContains, draft.rule.vaultId], ["clients/acme", "isolated-acme"])
        XCTAssertEqual(draft.rule.ring, .ring0Subconscious)
        draft.reach = .mac
        XCTAssertFalse(draft.rule.isolated)
        XCTAssertEqual(draft.rule.vaultId, "acme")
    }

    func testTheFormSaysWhatIsMissing() {
        var draft = RuleDraft()
        XCTAssertEqual(draft.problem, "Enter a folder, a pattern or an organisation.")
        draft.folder = "drafts/"
        draft.vault = " "
        XCTAssertEqual(draft.problem, "Enter a vault.")
        draft.vault = "personal"
        XCTAssertNil(draft.problem)
        XCTAssertNil(RuleDraft(RouteRule(id: "all", vaultId: "personal", ring: .ring1Personal)).problem, "the rule for everything else has no condition")
    }

    @MainActor
    func testTypingAPathAsksForItsAnswer() throws {
        var asked: [String] = []
        let host = NSHostingView(rootView: TryAFile { path in
            asked.append(path)
            return VaultsPresentation.answer(MemoryRouter.default.routeExplain(path: path), router: .default)
        })
        let window = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 380, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        let before = host.fittingSize.height
        let field = try XCTUnwrap(Self.textField(in: host))
        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.insertText(" clients/acme/invoice.md", replacementRange: NSRange(location: 0, length: 0))
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(asked.last, "clients/acme/invoice.md")
        XCTAssertGreaterThan(host.fittingSize.height, before, "the answer takes its place below the field")
    }

    @MainActor
    private static func textField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        return view.subviews.lazy.compactMap { textField(in: $0) }.first
    }
}
