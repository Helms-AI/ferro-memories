# FerroMemories — Technical Architecture

FerroMemories uses the zero-GC, zero-vtable, zero-Electron architecture shared by **FerroDisk**, **FerroCapture**, **Ferro UI**, **Ferro Plugger**, and **Ferro Harness Detection**.

## 1. System Topology & Three Distinct Binaries

```text
┌──────────────────────────────────────────────────────────────────────────────┐
│                           Native OS Host Shell                               │
│  macOS: SwiftUI 6 (M2)   |   Windows: WinUI 3 (M3)   |   Linux: GTK4 (M3)    │
│  - Persistent Menu-Bar / System-Tray Brain HUD + customizable landing view   │
│  - Project Map, Search, Vault Rule Simulator                                 │
│  - OS AI Embedder bridges (NaturalLanguage / CoreML / Ollama / Keychain)     │
│  - 1:1 AI-native CLI (`ferro-memories`) & stdio JSON-RPC 2.0 MCP server      │
└────────────────────────────────────┬─────────────────────────────────────────┘
                                     │ stdio_ndjson (audited swiftui-ir + RPC)
┌────────────────────────────────────▼─────────────────────────────────────────┐
│          Pure-Ferro Cognitive & MVU Core: `ferro-memories-core`              │
│   Compiled via: ferro build --plugger plugger.lock --target <t>              │
│                 src/app/main.ferro -o .build/ferro-memories-core             │
│   (External read-only compiler: `ferro` from Helms-AI/ferro)                 │
│                                                                              │
│  - 4-Strata Cognitive Engine: Working -> Hippocampus -> Neocortex -> Sleep   │
│  - EIP 9-Stage GuardedPipeline + RedactorChain + DeadLetterSink              │
│  - Unified MemoryRouter (4-layer precedence + deterministic RouteTrace)      │
│  - Hybrid Retriever: Code-Aware BM25F + Int8 Dense + 1-Hop Graph + RRF       │
│  - Bounded-Token Whole-Card Packer (`--budget-tokens`) + Priming (`<=150`)   │
│  - Git-Anchored Freshness Evaluator (`fresh`/`aged`/`drifted(N)`/`orphaned`) │
│  - Cryptographic Ring 0-3 Synapse Merkle-DAG + 3-Gate Outbound Airlock       │
│  - @ferro/theme@1 (6 themes) + UiAuditVisitor across all 9 views             │
└──────────────────────────────────────────────────────────────────────────────┘
```

| Binary | Role | Edited in This Repo? |
| :--- | :--- | :---: |
| **`ferro`** | External Ferro language compiler toolchain (`Helms-AI/ferro`) | **No** (read-only toolchain) |
| **`ferro-memories-core`** | Pure-Ferro MVU + cognitive engine (`< 250 KB`; `macos-arm64`, `linux-aarch64`, `windows-x86_64`) | **Yes** (`src/core/`, `src/app/main.ferro`) |
| **`ferro-memories`** / **`FerroMemories.app`** | Native desktop app + Tray Brain HUD + 1:1 CLI & stdio MCP launcher (`plugin/runtime/ferro-memories`) | **Yes** (`hosts/`, `plugin/`) |

## 2. Four Cognitive Strata (1 Node = Living Brain)

| Stratum | Retention | Update Latency | Contents & Responsibilities |
| :--- | :--- | :---: | :--- |
| **1. Working Memory** | 10–20 min sliding window | Real-time (`< 5 ms`) | Active repo, Git branch, modified files, active terminal/compiler error signature, current cross-harness task intent. Feeds 1-hop spreading activation priming (`<= 150` tokens). |
| **2. Hippocampus (Episodic Buffer)** | Ring 0 local-only, TTL decay | `< 50 ms` | Byte-offset JSONL cursor ingestion across detected harnesses (Claude Code, Codex, Antigravity, Cursor, OpenCode). Strips raw stdout dumps and retry noise before buffering. **Never leaves Ring 0.** |
| **3. Neocortex (Semantic & Procedural Graph)** | Long-term Hebbian graph | On extraction / Sleep | Compressed typed atoms (`Decision`, `Gotcha`, `FixPlaybook`, `Architecture`, `Preference`, `OpenThread`) linked to entity nodes (`File`, `Symbol`, `ErrorSig`, `Commit`, `Harness`) via typed causal edges (`corroborates`, `supersedes`, `disputes`, `applies_to`). |
| **4. REM Sleep Consolidation** | Always-on deterministic + idle/AC LLM | Continuous / Scheduled | **Deterministic Pass (zero LLM):** extracts verified `error -> fix` pairs, user corrections, pinned notes, and native harness artifacts (`CLAUDE.md`, `.rules/`). **Idle/AC LLM Pass (optional):** clusters episodes, merges near-duplicates, distills architectural narratives, prunes decayed episodes, stages Ring 1–2 candidates into the Daily Sleep Review queue. |

### Synaptic Plasticity & Freshness Model
- **Hebbian Strengthening:** Each helpful recall increments `recall_count` and reinforces synaptic weight `w = min(1.0, w + 0.12 * (1.0 - w))` while refreshing `last_recalled_epoch`.
- **Exponential Decay:** Unrecalled low-value episodic items decay with half-life `H` (default 14 days for episodes, 90 days for unpinned Neocortex atoms). `pinned == true` and `corroborations >= 2` atoms are decay-protected.
- **Git-Anchored Freshness:** Every code-linked atom records `valid_as_of_commit` and `cited_paths[]`:
  - `fresh`: all cited paths exist and unchanged since `valid_as_of_commit`, age <= 30d.
  - `aged`: paths unchanged, age > 30d without re-verification.
  - `drifted(N)`: `N >= 1` cited paths modified in commits after `valid_as_of_commit`.
  - `orphaned`: `>= 1` cited paths deleted/renamed away, or atom superseded by a newer causal Merkle-DAG descendant.

## 3. Canonical Data Model (`src/core/model.ferro`)

All public contracts use explicit named structs and enums (zero vtables, zero untyped maps):
- `AtomKind`: `Decision | Gotcha | FixPlaybook | Architecture | Preference | OpenThread`
- `TrustRing`: `Ring0Subconscious | Ring1Personal | Ring2Team | Ring3Ecosystem`
- `FreshnessState`: `Fresh | Aged | Drifted | Orphaned`
- `AirlockMode`: `LocalOnly | DailyReview | AutoVerifiedFix | Blocked`
- `MemoryAtom`: `id`, `blake3_hash`, `kind`, `title`, `summary`, `body`, `vault_id`, `ring`, `harness_id`, `repo_slug`, `valid_as_of_commit`, `cited_paths`, `error_sig`, `confidence_bp` (basis points `0..10000`), `synaptic_weight_bp`, `pinned`, `corroboration_count`, `trust_tier`, `superseded_by`, `freshness`, `drifted_file_count`, `token_estimate`, `created_epoch`, `last_recalled_epoch`.
- `RouteRule` & `RouteTrace`: ordered rule matcher over `(git_org, remote_url, path_glob, branch, harness, atom_kind, tag)` emitting `(vault_id, ring, retention_ttl_days, airlock_mode, matched_layer, matched_rule_id, blocked_reason, steps[])`.
- `ScoreBreakdown` & `SearchHit`: explicit `bm25_bp`, `vector_bp`, `graph_bp`, `freshness_bp`, `trust_bp`, `rrf_score_bp`, `freshness_label`, `source_attribution`.

## 4. Unified Dynamic Compartmentalization (`MemoryRouter` — EIP Content-Based Router)

Every ingest, query, and outbound Synapse candidate passes through one deterministic pure-Ferro `MemoryRouter` with strict 4-layer precedence:

1. **Layer 1 — Hard Security Floor (Immovable, `On · Protected`):**
   - `GuardedPipeline` + `RedactorChain` fail-closed secret/PII scanner (AWS `AKIA*`/`ASIA*`, GitHub `ghp_`/`gho_`/`github_pat_`, OpenAI/Anthropic `sk-`/`sk-ant-`, JWTs `eyJ*.*.*`, PEM private keys `-----BEGIN * PRIVATE KEY-----`, Bearer tokens, database URLs with credentials).
   - Hard path exclusions: `.env`, `.env.*`, `*.pem`, `*.key`, `id_rsa`, `id_ed25519`, `.git/`, generated Rulebook projections (`AGENTS.md`, `CLAUDE.md`, `.claude/rules/`, `.agents/rules/`).
   - Cannot be weakened by in-repo configs, user rules, or CLI flags.
2. **Layer 2 — In-Repo Policy (`.ferro-memories.toml`):**
   - Version-controlled team defaults: `default_vault`, `ignore_globs`, `synapse_channel`, `max_ring`.
   - Clamps maximum allowable ring (e.g., `max_ring = 0` locks a sensitive repo strictly local).
3. **Layer 3 — Visual & Declarative User Routing Rules:**
   - Ordered first-match rules matching `(git_org, remote_url, path_glob, branch, harness, atom_kind, tag)` -> `(vault, ring, retention_ttl, airlock_mode)`.
   - On macOS, `BrainStore.remember` applies them through `MemoryRouter.placement(of:)`. A rule with a condition is a limit. The rule for everything else gives defaults only, and a `default_vault` in Layer 2 comes before it.
   - `retention_ttl` and `airlock_mode` are shown by `route-explain`, but nothing enforces them yet.
   - The Linux and Windows hosts don't apply the rules on save yet.
4. **Layer 4 — Retrieval-Time Context Lenses:**
   - Dynamic query scope (`Auto: Repo + Global`, `This Repo Only`, `All Work`, `Isolated Vault`, custom).
   - Hard isolation invariant: an `isolated` vault NEVER appears in `Auto` or cross-vault queries unless explicitly selected as the sole active lens.
5. **Shared Rule Simulator (`route-explain`):**
   - Both CLI `ferro-memories route-explain <path>` and the UI Vaults & Routing Studio call the exact same pure-Ferro `route_explain(...) -> RouteTrace` engine.

## 5. Hybrid Retrieval & Bounded Context Packing

```text
Query ──┬─► Code-Aware Tokenizer (exact raw + camelCase/snake_case/kebab-case splits)
        │      └─► BM25F Scorer (title x3, error_sig x3, cited_paths x2.5, summary/body x1)
        ├─► Dense Vector Scorer (@ferro/embedder@1 quantized int8/binary cosine similarity)
        ├─► 1-Hop Graph Spreading Activation (active repo / file / symbol / error_sig)
        └─► Workspace Prior + Freshness Penalty + Trust Tier Weight
                       │
                       ▼
           Reciprocal Rank Fusion (RRF, k = 60)  ──► < 10 ms on 1,000 atoms
                       │
                       ▼
     Whole-Card Token Budget Packer (--budget-tokens, default 600)
     - Never splits or truncates a card mid-body
     - Emits `omitted_count` + `used_tokens` + `budget_tokens` in `schema_version: 1` JSON
     - 2-step progressive disclosure: `search` (compact cards) -> `get <id>` (full body)
```

## 6. Smart Auto-Detect Embeddings & Sleep Consolidation (`@ferro/embedder@1`)

On startup (and on refresh), FerroMemories consumes `@ferro/harness-discovery@1` and local OS probes to surface **every available embedding and consolidation backend** with a recommended default and full user override:

| Tier | Provider | Footprint | Platform | Notes |
| :--- | :--- | :---: | :--- | :--- |
| **Tier 0** | Built-in Pure-Ferro BM25F + N-Gram Sparse | `0 MB` | macOS / Linux / Windows | Always available offline fallback; zero dependencies |
| **Tier 1a** | Apple `NaturalLanguage` (`NLContextualEmbedding` / `NLEmbedding`) | `0 MB` | macOS 14+ | Recommended zero-download macOS default |
| **Tier 1a+** | Apple Silicon `CoreML` / `MLX` (`bge-small`, `nomic-embed-text`, `snowflake-arctic-embed2`) | `45–270 MB` | macOS Apple Silicon | High-recall local dense vectors |
| **Tier 1b** | Local Runtimes (`Ollama`, `Magnitude`, `LM Studio`) | Local runtime | All OS | Auto-discovered via localhost/CLI probe; recommends small embed models |
| **Tier 2** | Opt-in BYO APIs (`OpenAI`, `Voyage`, `Gemini`, `Cohere`) | Cloud API | All OS | Explicit opt-in; keys stored exclusively in OS Keychain / Credential Locker / `libsecret` |

**Sleep Consolidation LLM Auto-Detect:**
1. Apple Intelligence `FoundationModels` (macOS 26+ Apple Silicon, on-device)
2. Local `Ollama` / `Magnitude` small instruct models (`qwen3.8`, `qwen2.5:7b`)
3. Detected ACP harnesses via `@ferro/harness-discovery@1` (`opencode`, `claude`, `codex`)
4. Pure Deterministic-Only mode (zero LLM required; always active as baseline)

## 7. Cross-Platform Native Host Matrix

| Capability | macOS (`hosts/macos-swiftui/`, M2) | Windows (`hosts/windows-winui3/`, M3) | Linux (`hosts/linux-gtk4-wayland/`, M3) |
| :--- | :--- | :--- | :--- |
| **Desktop Shell** | SwiftUI 6 frameless FerroDisk/FerroCapture shell | WinUI 3 / Windows App SDK | GTK4 / Wayland-native (X11 fallback) |
| **Persistent Tray HUD** | `NSStatusItem` Brain HUD + quick lens switcher + search + sleep trigger | Win32 NotifyIcon + flyout Brain HUD | StatusNotifierItem + GTK4 popover HUD |
| **Theme Engine** | All 6 `@ferro/theme@1` themes hydrated from `ferro-memories-core` IR | Same 6 `@ferro/theme@1` tokens | Same 6 `@ferro/theme@1` tokens |
| **OS Secret Store** | macOS Keychain (`SecItem*`) | Windows Credential Locker (`PasswordVault`) | Secret Service (`libsecret`) |
| **On-Device AI** | `NaturalLanguage` / `CoreML` / `FoundationModels` | DirectML / ONNX / Ollama | ONNX / Ollama / Magnitude |
| **Core Transport** | `stdio_ndjson` bridge to `ferro-memories-core` | `stdio_ndjson` bridge to `ferro-memories-core.exe` | `stdio_ndjson` bridge to `ferro-memories-core` |

## 8. Repository Layout

```text
ferro-memories/
├── VERSION                          # 0.1.0 (strict lockstep with version.ferro, CHANGELOG.md, plugin/)
├── CHANGELOG.md
├── workspace.ferro                  # members = ["src/core", "tests"]
├── plugger.lock.example             # Compile-time wiring to ferro-ui + src/core
├── .github/workflows/ci.yml         # Thin SHA-256-pinned Ferro v0.2.0 CI
├── .rules/                          # Canonical Rulebook (ferro-hub: base, plugger, app + core.md)
├── docs/                            # PLAN, ARCHITECTURE, SYNAPSE_PROTOCOL, AI_AND_MCP, BRANDING, MOCKUPS, PERFORMANCE_LEDGER
├── branding/                        # concepts/, AppIcon.icns, 1024/512 PNGs, tray SVGs, dark/light wordmarks
├── mockups/                         # Interactive HTML/CSS/JS mockup + 1440x900 audit screenshots
├── src/
│   ├── core/                        # Standalone 100% pure-Ferro cognitive engine (checked & tested by CI)
│   │   ├── version.ferro
│   │   ├── model.ferro
│   │   ├── security.ferro           # GuardedPipeline + RedactorChain + DeadLetterSink + IdempotentReceiver
│   │   ├── router.ferro             # 4-layer MemoryRouter + RouteTrace simulator
│   │   ├── retrieval.ferro          # Code-aware BM25F + int8 dense + 1-hop graph + RRF + bounded packer
│   │   ├── consolidation.ferro      # Signal extractor (Trap 1) + freshness (Trap 2) + Hebbian sleep
│   │   └── synapse.ferro            # Ring 0-3 Merkle-DAG + 3-Gate Airlock + Trust-weighted ranking
│   └── app/
│       └── main.ferro               # MVU 9-view UI core + stdio_ndjson bridge (`ferro-memories-core`)
├── tests/                           # Pure-Ferro TDD suite + 5-Trap adversarial red-team tests
├── hosts/
│   ├── macos-swiftui/               # SwiftUI 6 app + FerroMemoriesKit + FerroMemoriesCli (1:1 CLI == MCP) + tests
│   ├── windows-winui3/              # WinUI 3 parity host
│   └── linux-gtk4-wayland/          # GTK4 / Wayland parity host
├── plugin/                          # Universal harness plugin (5 manifests in 0.1.0 lockstep, 5 MCP configs, skill, runtime)
└── scripts/
    └── bundle-macos.sh              # Builds core + SwiftUI app + plugin runtime + ad-hoc signs FerroMemories.app
```
