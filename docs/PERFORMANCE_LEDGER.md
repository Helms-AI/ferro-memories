# FerroMemories — Performance & Verification Ledger (`v0.1.0`)

Measured on Apple Silicon (`arm64-apple-macos14.0+`, Swift 6 toolchain, external read-only `ferro 0.2.0` self-hosted pure-Ferro compiler).

## 1. Binary & Cross-Target Compilation Ledger (Live Verified)

| Artifact | Target | Budget | Measured Size | Compile Time | Format / Notes |
| :--- | :--- | :---: | :---: | :---: | :--- |
| `.build/ferro-memories-core` | `macos-arm64` | `< 250 KB` | **`116.5 KB`** (`119,312 B`) | **`541–599 ms`** | Mach-O 64-bit arm64 executable; `61/61` `stdio_ndjson` envelopes `audit_ok: true` across all 9 views × 6 `@ferro/theme@1` themes |
| `.build/ferro-memories-core-linux.o` | `linux-aarch64` | `< 250 KB` | **`129.8 KB`** (`132,928 B`) | **`540 ms`** | ELF 64-bit LSB relocatable, ARM aarch64 |
| `.build/ferro-memories-core-win64.obj` | `windows-x86_64` | `< 250 KB` | **`131.2 KB`** (`134,303 B`) | **`521 ms`** | Intel amd64 COFF object (link via WinUI 3 MSVC/LLD) |
| `dist/FerroMemories.app/Contents/MacOS/FerroMemories` | `macos-arm64` | Native SwiftUI 6 | **`2.18 MB`** (`2,290,992 B`) | **`11.26 s`** (release) | Frameless SwiftUI 6 desktop app + `NSStatusItem` Brain HUD; zero WebView, zero Electron; ad-hoc signed |
| `dist/FerroMemories.app/Contents/Resources/ferro-memories-core` | `macos-arm64` | Bundled Core | **`116.5 KB`** (`119,312 B`) | bundled | Exact match with `.build/ferro-memories-core` |
| `plugin/runtime/ferro-memories-macos-arm64` | `macos-arm64` | Unified CLI + MCP | **`914.0 KB`** (`935,904 B`) | included in release | 1:1 AI-native CLI == stdio JSON-RPC 2.0 MCP server (`20` verbs, `v0.1.0`) |

## 2. Phase Verification Gates

| Phase | Gate Command / Artifact | Status | Measured Evidence |
| :--- | :--- | :---: | :--- |
| **Phase 0 — Bootstrap** | `node .rules/sync.mjs --check`, `ferro check --json .`, `ferro test .` | **PASS** | `inSync: true`, `diagnostics: []`, local GitFlow (`main` + `develop`), zero public remote created |
| **Phase 1 — Spec Docs** | `PLAN.md`, `ARCHITECTURE.md`, `SYNAPSE_PROTOCOL.md`, `AI_AND_MCP.md`, `PERFORMANCE_LEDGER.md` | **PASS** | All 5 architecture & protocol specifications authored and committed |
| **Phase 2 — Branding** | 4 concepts in `branding/concepts/`, `AppIcon.icns`, `1024`/`512` PNGs, tray SVGs, dark/light wordmarks, `docs/BRANDING.md` | **PASS** | Concept A (`Neural Core`) promoted; `AppIcon.icns` (`1.2 MB`, `ic12`), `1024×1024` & `512×512` PNGs verified |
| **Phase 3 — Mockups** | `mockups/index.html` (9 views + 6 themes), `1440×900` dark + `ferro-light` screenshots, `docs/MOCKUPS.md` | **PASS** | All 10 `1440×900` audit frames rendered & visually verified (Knowledge Graph edge-label overlap caught & fixed) |
| **Phase 4 M1 — Pure-Ferro Core** | `ferro check --json .`, `ferro test .`, 3-target builds, 61-envelope `UiAuditVisitor`, `plugin/` JSON lockstep | **PASS** | **`7/7` pure-Ferro tests pass in `590 ms`**; **`61/61` `audit_ok: true`**; **`12/12` JSON manifests in `0.1.0` lockstep** |
| **Phase 4 M2 — macOS App & CLI/MCP** | `swift test`, `swift build -c release`, `scripts/bundle-macos.sh`, live CLI/MCP smoke | **PASS** | **`9/9` Swift 6 tests pass (`0` errors, `0` warnings)**; `FerroMemories.app` bundled & signed; `help --llms` `1,067 B`; `help --json` `20` verbs; MCP `tools/list` `20` tools |
| **Phase 4 M3 — Cross-Platform Parity** | `py_compile` + self-check on Linux GTK4 host, XML parse on WinUI 3 host | **PASS** | `ferro_memories_gtk4.py` self-check (`6` themes, `9` screens, `env_blocked: true`); `FerroMemories.csproj` & `MainWindow.xaml` valid XML (native Windows/Linux runtime builds pending target OS hosts) |

## 3. 5-Trap Adversarial Red-Team TDD & Runtime Budgets

| Invariant / Benchmark | Target | Pure-Ferro Result | Swift 6 Kit/CLI Result |
| :--- | :---: | :---: | :---: |
| **Trap 1 — Transcript Soup** | Ingest 4 failed retries + 400 stdout lines + 1 working fix -> top-1 `FixPlaybook` | **PASS** (`fm_01`, `>= 400` noise lines stripped, `>= 3` retries folded) | **PASS** (`testTrap1...`, `5 ms`) |
| **Trap 2 — Zombie / Stale Facts** | Modified/deleted cited file tagged `drifted(1)`/`orphaned`; superseding atom ranks `#1` | **PASS** (`fm_02`, `drifted(1)` -> `orphaned`, newer `#1`) | **PASS** (`testTrap2...`, `2 ms`) |
| **Trap 3 — Hybrid Code + Semantic (`< 10 ms`)** | Exact token (`G004` / `src/core/router.ferro`) AND conceptual paraphrase both hit `#1` `< 10 ms` on 1,000 atoms | **PASS** (`fm_03`, `< 10 ms` local ceiling verified) | **PASS** (`testTrap3...`, pre-tokenized O(1) term-set + 128-bit n-gram index `< 10 ms` even in Debug `-Onone`) |
| **Trap 4 — Context-Window Tax** | 1,000 large atoms, `--budget-tokens 500` -> valid `schema_version: 1` JSON, `<= 500` tok, `0` truncated cards + `<= 150`-tok priming | **PASS** (`fm_04`, verified via Node `JSON.parse`) | **PASS** (`testTrap4...` + live `briefing --budget-tokens 150` -> `128 / 150` tok) |
| **Trap 5 — Secret, Cross-Vault & Ring-0 Leak (`must_fail`)** | AWS/GitHub/Anthropic/JWT/PEM/`.env` -> `0` secret bytes; `isolated` vault -> `0` cross-vault hits; Ring-0 Synapse egress -> `E_RING_VIOLATION` | **PASS** (`fm_05`, `10` redactions, `E_SECRET_PATH_EXCLUDED`, `0` cross-vault hits, `E_RING_VIOLATION`, `vector_bytes_omitted: true`) | **PASS** (`testTrap5...` + live CLI `route-explain .env.production` + MCP `tools/call memories_synapse` `E_RING_VIOLATION`) |
| **Byte-Offset JSONL Sync & Rulebook `graduate`** | `< 50 ms` incremental cursor ingest + valid `.rules/` YAML frontmatter | **PASS** (`fm_06`) | **PASS** (`testByteOffsetJsonlSyncAndRulebookGraduation`, `11 ms`) |
