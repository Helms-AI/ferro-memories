# FerroMemories — Product Plan & Roadmap

## Vision

**FerroMemories** (`Helms-AI/ferro-memories`) is a local-first, cross-harness **Cognitive Memory Engine & Collective Brain Mesh** built on **Ferro**, **Ferro UI**, **Ferro Plugger**, and **Ferro Harness Detection**.

Instead of dumping noisy transcripts into bloated vector stores or leaking credentials across workspaces, every FerroMemories node operates as a **living cognitive brain** with 4 biological strata (Working Memory, Hippocampus, Neocortex, REM Sleep Consolidation), Hebbian synaptic plasticity, git-anchored freshness, deterministic dynamic compartmentalization (`MemoryRouter`), and an optional cryptographically signed **Synapse Mesh** that shares distilled knowledge atoms across devices and teams—**never raw transcripts and never raw embedding vectors**.

Zero proprietary SaaS lock-in. Zero cloud subscriptions. Zero Electron. Zero silent secret leakage.

## Locked Decisions

| Decision | Locked Choice |
| :--- | :--- |
| **Product Name** | `FerroMemories` |
| **Repository** | `/Users/ryan/GitHub/helms-ai/ferro-memories` (local GitFlow `main` + `develop`; public remote creation gated on explicit user approval) |
| **Three Distinct Binaries** | **`ferro`** (external read-only compiler toolchain, never modified); **`ferro-memories-core`** (compiled pure-Ferro MVU + cognitive engine, `< 250 KB`, 3-target: `macos-arm64`, `linux-aarch64`, `windows-x86_64`); **`ferro-memories`** / **`FerroMemories.app`** (native desktop shell + persistent menu-bar/tray Brain HUD + 1:1 CLI & stdio MCP launcher) |
| **4 Cognitive Strata** | **1. Working Memory** (ephemeral 10–20 min cross-harness repo/branch/files/errors), **2. Hippocampus** (`< 50 ms` byte-offset JSONL ingestion buffer), **3. Neocortex** (typed associative graph: `Decision`, `Gotcha`, `FixPlaybook`, `Architecture`, `Preference`, `OpenThread`), **4. REM Sleep Consolidation** (always-on zero-LLM deterministic extractor + configurable idle/AC local LLM consolidation) |
| **Synaptic Plasticity & Priming** | Hebbian strengthening on helpful recall, exponential decay/pruning of unrecalled low-value episodes (`pinned` and corroborated atoms resist decay), 1-hop spreading-activation priming cue (`<= 150` tokens), calibrated confidence & git-anchored freshness (`fresh`, `aged`, `drifted(N)`, `orphaned`) |
| **Smart Auto-Detect `@ferro/embedder@1`** | Hardware/OS/runtime discovery via `ferro-harness-detection` offering all tiers with smart recommended defaults: **Tier 0** (built-in 0 MB pure-Ferro code-aware BM25F + char/token n-gram sparse vectors), **Tier 1a** (macOS `NaturalLanguage` / Apple Silicon `CoreML`/`MLX`), **Tier 1b** (local Ollama, Magnitude, LM Studio), **Tier 2** (opt-in BYO OpenAI/Voyage/Gemini/Cohere in OS Keychain). Same auto-detect for Sleep Consolidation LLM (Apple `FoundationModels`, Ollama/Magnitude, ACP harnesses, or pure deterministic-only) |
| **Unified Compartmentalization (`MemoryRouter`)** | 4-layer deterministic EIP Content-Based Router: (1) immovable Hard Security Floor (`GuardedPipeline` + `RedactorChain`), (2) in-repo `.ferro-memories.toml`, (3) ordered visual/declarative user rules, (4) 1-click Retrieval-Time Context Lenses (`Auto: Repo + Global`, `This Repo Only`, `All Work`, `Isolated Vault`, custom), plus shared `route-explain` `RouteTrace` simulator |
| **Collective Brain Mesh (`@ferro/synapse-transport@1`)** | 4 concentric Trust Rings (**Ring 0** Subconscious local-only, **Ring 1** Personal Cortex E2EE, **Ring 2** Team/Repo Synapse, **Ring 3** Ecosystem Packs); Ed25519-signed BLAKE3 Merkle-DAG atoms (never raw vectors); 5 pluggable transports (Git `refs/ferro/memories`, NATS/`agent-bus`, P2P/LAN/Tailscale, BYO E2EE Cloud, Federated "Ask the Mesh"); 3-Gate Outbound Airlock with Daily Sleep Review approval by default |
| **Universal Plugin & 1:1 CLI == MCP** | `ferro-memories@ferro` (`Helms-AI/ferro-marketplace`, `plugin/`) in strict `0.1.0` lockstep across Antigravity, Claude Code, Codex, and Cursor; guided 1-click per-harness installation with config diff preview; 1:1 GUI == CLI == stdio MCP (`20` verbs including `memories graduate` for Rulebook synergy) |
| **Cross-Platform Hosts & Themes** | macOS SwiftUI 6 first + Windows WinUI 3 + Linux GTK4/Wayland parity + Menu-Bar/Tray Brain HUD + TUI; all 6 official `@ferro/theme@1` themes (`ferro`, `ferro-light`, `obsidian`, `paper`, `helms`, `high-contrast`); user-selectable default landing view & pin-able pillars across 9 views |
| **Brand Family** | FerroDisk / FerroCapture visual family: dark brushed forged-steel rounded squircle, machined bezel, heavy sculptural beveled **`F`** monogram with glowing `#dc2626` crimson neural synapse nodes & circuit filaments inside the steel body |

## 5-Trap Hard Invariants (Adversarial Red-Team TDD Gates)

Every build of FerroMemories MUST pass all five adversarial `must_fail` / invariant test gates:

1. **Trap 1 — Transcript Soup:** Pre-index signal extractor + tiered Neocortex-over-Episodic ranking + BLAKE3/near-duplicate folding.
   - *Gate:* Ingest a noisy session (4 failed retries, 400 lines of stdout dumps, 1 working fix) -> assert top-1 returns the verified `FixPlaybook`.
2. **Trap 2 — Zombie / Stale Facts:** Git-anchored `valid_as_of_commit`, `cited_paths[]`, live `fresh` / `aged` / `drifted(N)` / `orphaned` tagging + causal `supersedes` Merkle-DAG + decay.
   - *Gate:* Modify/delete a cited file and add a superseding atom -> assert old atom is tagged `drifted`/`orphaned`, demoted, and newer atom ranks #1.
3. **Trap 3 — Pure Vector Misses Code:** Code-aware BM25F (`camelCase`/`snake_case`/`kebab-case` + exact raw tokens) + quantized int8/binary dense vectors + graph spreading activation + workspace context prior fused via RRF `< 10 ms`.
   - *Gate:* Exact code token (`G004` / file path) AND conceptual paraphrase both hit top-1 `< 10 ms`.
4. **Trap 4 — Context-Window Tax:** Hard `--budget-tokens` (default `600`) whole-card cap + 2-step progressive disclosure (`search` compact cards -> `get` expand) + `<= 150`-token priming cue + skill rubric.
   - *Gate:* Query 1,000 large atoms with `--budget-tokens 500` -> valid `schema_version: 1` JSON, `<= 500` tokens, zero truncated cards.
5. **Trap 5 — Secret & Cross-Vault/Ring Leakage:** Fail-closed `GuardedPipeline` + `RedactorChain` + isolated Vaults + Ring-0 sovereignty + zero raw vectors on wire.
   - *Gate (red-team `must_fail`):* Synthetic AWS/GitHub/JWT/PEM/`.env` secrets -> 0 secret bytes on disk, index, or outbound wire; query `vault:personal` for `vault:isolated` token -> 0 hits; attempt to emit Ring-0 episodic turn on `@ferro/synapse-transport@1` -> hard `E_RING_VIOLATION`.

## Phased Delivery Cadence

- **Phase 0 — Local Repo Bootstrap:** Local GitFlow (`main` + `develop`), `VERSION` (`0.1.0`), `CHANGELOG.md`, `workspace.ferro`, Rulebook `ferro-hub` (`base`, `plugger`, `app`), `.rules/core.md`, checksum-pinned `.github/workflows/ci.yml`.
- **Phase 1 — Spec Docs:** `docs/PLAN.md`, `docs/ARCHITECTURE.md`, `docs/SYNAPSE_PROTOCOL.md`, `docs/AI_AND_MCP.md`, `docs/PERFORMANCE_LEDGER.md`.
- **Phase 2 — Logo & Branding:** 4 icon concepts (`branding/concepts/`), promoted `AppIcon.icns` + `1024`/`512` PNGs, monochrome + active/pulsing tray SVGs, dark/light `Syne` wordmarks, `docs/BRANDING.md`.
- **Phase 3 — Interactive Mockups:** `mockups/index.html` covering all 9 views + customizable landing modes + all 6 `@ferro/theme@1` themes, `1440x900` audit screenshots (dark + `ferro-light`), `docs/MOCKUPS.md`.
- **Phase 4 — Implementation (`v0.1.0`):**
  - **M1:** `ferro-memories-core` 3-target pure-Ferro build (`macos-arm64`, `linux-aarch64`, `windows-x86_64`), `ferro check --json .`, `ferro test .`, 5-Trap red-team TDD suite, universal `plugin/` manifests in `0.1.0` lockstep + 1:1 CLI == stdio MCP.
  - **M2:** macOS SwiftUI 6 `FerroMemories.app` with `swift test` + `swift build -c release` passing (Tray Brain HUD, Interactive Knowledge Graph, Hybrid Search & Retrieval Debugger, Brain Activity & Sleep UI, Synapse Mesh & Outbound Airlock, Vaults & Routing Studio + Rule Simulator, Harness & Smart Embedding Wizard, Settings / CLI & MCP).
  - **M3:** Windows WinUI 3 (`hosts/windows-winui3/`) & Linux GTK4/Wayland (`hosts/linux-gtk4-wayland/`) parity hosts + updated `docs/PERFORMANCE_LEDGER.md` with measured build/size/latency evidence.

## Performance Budgets

| Metric | Budget | Verification Method |
| :--- | :--- | :--- |
| `ferro-memories-core` binary size | `< 250 KB` across all 3 targets | `ls -lh` + `file` on `macos-arm64`, `linux-aarch64`, `windows-x86_64` |
| Cold `ferro build` compile time | `< 2.0 s` local | Wall-clock timing in ledger |
| Real-time JSONL cursor ingest | `< 50 ms` per incremental turn | Pure-Ferro benchmark test |
| Hybrid BM25F + dense + graph RRF search | `< 10 ms` (1,000-atom corpus) | Pure-Ferro + Swift benchmark tests |
| Priming cue size | `<= 150` tokens | Unit + CLI `briefing --json` gate |
| Compact card budget | `<= --budget-tokens` (default `600`), 0 truncated cards | Trap 4 TDD gate |
| `UiAuditVisitor` anti-AI-slop check | `100%` envelopes `audit_ok: true` across all 9 views x 6 themes | `ferro-memories-core --stdio` sweep |

## Anti-AI-Slop UX Invariants

- **Badge cap:** At most `1` semantic status indicator + `1` category tag per list/table/card row; render secondary metadata as quiet supporting text or inside a detail inspector.
- **Single primary CTA:** Solid primary accent fill reserved for at most one action per surface; repeating row actions use quiet/secondary button styles.
- **Chrome ceiling:** At most `2` stacked horizontal toolbars above primary content; single dismiss/back and single refresh control per surface.
- **Custom themed controls:** All dropdowns, segmented pickers, toggles, and modals hydrate directly from `@ferro/theme@1` tokens.
- **Non-occluding overlays & clean typography:** Persistent labels on every form field, placeholders `< 40` chars, technical casing preserved verbatim for contract IDs, file paths, Git refs, and CLI flags, and truthful lock states (`On · Protected` with inline explanation for the Hard Security Floor).
