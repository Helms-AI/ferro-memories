# FerroMemories — Performance & Verification Ledger (`v0.1.0`)

Hardware baseline: Apple Silicon (`arm64-apple-macos14.0+`), read-only external `ferro` compiler (`Helms-AI/ferro v0.2.0`), Swift 6 toolchain.

> **Status:** Initialized in Phase 0/1 with target budgets; measured Phase 4 M1/M2/M3 artifacts, sizes, latencies, and test results are recorded below as each milestone is verified.

## 1. Binary & Cross-Target Compilation Ledger

| Artifact | Target | Budget | Measured Size | Measured Compile Time | Verification Status |
| :--- | :--- | :---: | :---: | :---: | :--- |
| `.build/ferro-memories-core` | `macos-arm64` | `< 250 KB` | *Pending M1* | *Pending M1* | Mach-O 64-bit arm64 executable + `UiAuditVisitor` 9 views x 6 themes |
| `.build/ferro-memories-core-linux.o` | `linux-aarch64` | `< 250 KB` | *Pending M1* | *Pending M1* | ELF 64-bit LSB relocatable, ARM aarch64 |
| `.build/ferro-memories-core-win64.obj` | `windows-x86_64` | `< 250 KB` | *Pending M1* | *Pending M1* | Intel amd64 COFF object |
| `dist/FerroMemories.app/Contents/MacOS/FerroMemories` | `macos-arm64` | Native SwiftUI 6 | *Pending M2* | *Pending M2* | Zero WebView, zero Electron, ad-hoc signed |
| `plugin/runtime/ferro-memories-macos-arm64` | `macos-arm64` | Unified CLI + MCP | *Pending M2* | *Pending M2* | 1:1 CLI == stdio JSON-RPC 2.0 MCP (`20` verbs) |

## 2. Phase Verification Gates

| Phase | Gate Command / Artifact | Status | Evidence |
| :--- | :--- | :---: | :--- |
| **Phase 0 — Bootstrap** | `node .rules/sync.mjs --check`, `ferro check --json .`, `ferro test .` | **PASS** | `inSync: true`, `diagnostics: []`, `1 passed (120 ms)` |
| **Phase 1 — Spec Docs** | `PLAN.md`, `ARCHITECTURE.md`, `SYNAPSE_PROTOCOL.md`, `AI_AND_MCP.md`, `PERFORMANCE_LEDGER.md` | **PASS** | All 5 architecture & protocol specifications authored |
| **Phase 2 — Branding** | 4 concepts in `branding/concepts/`, `AppIcon.icns`, `1024`/`512` PNGs, tray SVGs, dark/light wordmarks, `docs/BRANDING.md` | *Pending Phase 2* | — |
| **Phase 3 — Mockups** | `mockups/index.html` (9 views + 6 themes), `1440x900` dark + `ferro-light` screenshots, `docs/MOCKUPS.md` | *Pending Phase 3* | — |
| **Phase 4 M1 — Pure-Ferro Core** | 3-target builds, 5-Trap red-team TDD suite, `audit_ok: true` sweep, `plugin/` lockstep | *Pending M1* | — |
| **Phase 4 M2 — macOS App & CLI/MCP** | `swift test`, `swift build -c release`, `scripts/bundle-macos.sh`, live CLI/MCP smoke | *Pending M2* | — |
| **Phase 4 M3 — Cross-Platform Parity** | `py_compile` on GTK4 host, XML check on WinUI 3 host, final ledger update | *Pending M3* | — |

## 3. 5-Trap Adversarial TDD & Runtime Latency Budgets

| Invariant / Benchmark | Target | Measured | Notes |
| :--- | :---: | :---: | :--- |
| **Trap 1 (Transcript Soup)** | Top-1 returns verified `FixPlaybook` over 4 retries + 400-line stdout dump | *Pending M1* | Pure-Ferro + Swift tests |
| **Trap 2 (Zombie / Stale Facts)** | Modified/deleted cited path tagged `drifted`/`orphaned`, superseding atom ranks #1 | *Pending M1* | Pure-Ferro + Swift tests |
| **Trap 3 (Hybrid Code + Semantic)** | Exact token (`G004` / path) AND paraphrase both hit top-1 `< 10 ms` | *Pending M1* | 1,000-atom corpus benchmark |
| **Trap 4 (Context-Window Tax)** | `--budget-tokens 500` on 1,000 large atoms -> valid JSON, `<= 500` tokens, `0` truncated cards | *Pending M1* | Pure-Ferro + CLI/MCP gate |
| **Trap 5 (Secret & Cross-Vault/Ring Leak)** | `0` secret bytes on disk/index/wire; `0` cross-vault hits; `E_RING_VIOLATION` on Ring-0 egress | *Pending M1* | Red-team `must_fail` suite |
| **Priming Cue Budget** | `<= 150` tokens | *Pending M1* | `briefing --json` gate |
| **Incremental JSONL Cursor Ingest** | `< 50 ms` | *Pending M1* | Byte-offset cursor benchmark |
