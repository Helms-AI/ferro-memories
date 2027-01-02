# FerroMemories Intelligence & Self-Adaptation Ledger

Continuous, benchmark-driven ledger tracking admission precision/recall, hybrid retrieval quality, lifecycle hygiene, adaptive tuning revisions, and live local store telemetry (aggregate counts only — zero private memory text or secrets).

## Iteration 1 — Baseline Evaluation Harness, SQLite v2 Schema, Admission Classifier & MMR Retrieval

**Commit:** pending (`develop`)  
**Date:** 2026-12-30

### What Shipped
- **SQLite Schema v2** (`SQLiteBrainStore.swift`): added Ring-0 local tables `usage_signals`, `engine_policy_revisions`, `quarantined_atoms`, and `learned_noise_patterns` with typed CRUD, transactional quarantine/restore/prune, `storageTelemetry()`, and `runMaintenance(optimizeFts:checkpointWal:)`.
- **Typed Intelligence Contracts & Engines** (`IntelligenceEngine.swift`):
  - `QueryIntentClassifier` (`exact_code`, `error_debug`, `path_lookup`, `conceptual_design`, `repo_briefing`).
  - `RrfWeightVector`, `Bm25FieldWeights`, and `EngineTuningPolicy` with hard min/max safety clamps (Trap 2 freshness floor `>= 0.70`, admission bounds, decay half-life bounds `7...365` days, hop cap `1...2`).
  - `MemoryAdmissionClassifier` (file-read dump, numbered line dump, tool truncation wrapper, harness/script wrapper, empty `VERIFIED FIX ()` header, tabular stdout dump, numeric table dump, raw JSON blob, clipped/relative path, learned noise patterns, near-duplicate check).
  - `MemorySalienceEvaluator` (continuous `0.0–1.0` salience from synaptic weight, recall count, search→get CTR, graph degree, recency, trust tier, explicit positive/negative feedback, freshness; Hot/Warm/Cold tiers).
  - `MemoryHygieneEngine` (`audit`, `quarantineNoise`, `mergeNearDuplicates`).
  - `IntelligenceBenchmarkSuite` (24-case admission corpus, 8-query retrieval corpus across all 5 intents, lifecycle/decay/quarantine checks, adversarial clamping check).
- **Live Watcher Hardening** (`HarnessWatcherService.swift`): blocked read-only inspection tools (`read_file`, `grep_search`, `view_file`, etc.) from satisfying `pendingFailure`, checked `isToolDumpOrWrapper` post-wrapper-stripping (preserving Codex `PASS`/`FAIL` extraction), hardened `extractCitedPath`, and gated promoted fixes through `MemoryAdmissionClassifier`.
- **Policy-Driven Hybrid Retrieval & Packing** (`CognitiveEngine.swift`): wired `QueryIntentClassifier`, `bm25FieldWeights`, per-intent `rrfWeights`, `hebbian` (`synapticWeight`) and `recency` signals, precomputed `cardTokens` + `normTokenSet`, zero-allocation `tokenJaccard`, MMR diversity-aware whole-card packing under `--budget-tokens`, and per-`AtomKind` exponential decay half-lives in `runRemSleep`.

### Measured Benchmarks (Iteration 1)
| Metric | Target | Iteration 1 | Status |
| :--- | :---: | :---: | :---: |
| Admission Precision (24-case corpus) | `>= 98%` | **100.0%** (0 FP) | PASS |
| Admission Recall (24-case corpus) | `>= 95%` | **100.0%** (0 FN) | PASS |
| Exact Identifier Hit@1 | `100%` | **100.0%** | PASS |
| Conceptual Paraphrase Hit@1 | `100%` | **100.0%** | PASS |
| NDCG@5 | `>= 0.90` | **1.00** | PASS |
| MRR@1 | `>= 0.90` | **1.00** | PASS |
| Unique Fact Ratio (MMR under budget) | `>= 0.85` | **>= 0.85** | PASS |
| Lifecycle: Stale Demotion / Kind Decay / Quarantine Restore / Dup Fold | all pass | **All PASS** | PASS |
| Adversarial Policy Clamping Safety | pass | **PASS** | PASS |
| Swift Unit & Benchmark Tests | 100% | **44/44** (Trap 3 `< 10 ms` verified PASS in Release under host load `480`) | PASS |
| Pure-Ferro Tests (`ferro check` + `ferro test`) | 100% | **8/8 PASS**, `ok: true` | PASS |
| Rulebook Sync (`node .rules/sync.mjs --check`) | `inSync: true` | **PASS** | PASS |

### Live Local Store Audit (Read-Only, Aggregate Counts Only)
Snapshot of `~/.ferro-memories/brain.db` **before** running Iteration 1 hygiene/adaptive cleanup:
- DB size: `11.67 MB` (`11,669,504` bytes) + uncheckpointed WAL: **`3.59 MB`** (`3,588,552` bytes)
- Schema tables: `19` (pre-v2 live DB; auto-migrates to v2 on next app/CLI launch)
- Atoms total: `165` — **100% `FixPlaybook` (`0` `Decision`/`Gotcha`/`Architecture`/`Preference`/`OpenThread` extracted yet!)**
- Episodes total: `25,079`
- Recalls: `0` recalled (`165` zero-recall — no cross-surface telemetry wired yet)
- Existing noise artifacts caught by Iteration 1 detectors (at least one flag each):
  - `5` tool truncation wrappers
  - `5` clipped / relative paths
  - `4` empty `VERIFIED FIX ()` headers
  - `3` source file-read dumps (`Showing lines ...`)

### Top Bottlenecks Identified for Iteration 2
1. **Pillar B (Cross-Surface Telemetry):** Wire live Ring-0 `usage_signals` capture across `McpServer`, `CommandDispatcher` (`search`, `briefing`, `why`, `fix`, `get`, `remember`, `pin`, `forget`, `graduate`, `sleep`), and `FerroCoreBridge` UI interactions (selection, copy, open-file, explicit `Helpful` / `Noise` feedback).
2. **Pillar C (`AdaptiveEngineController`):** Build shadow-evaluated closed-loop tuning engine that consumes `usage_signals` + implicit 60s query reformulation misses, tunes BM25F field weights, per-intent RRF weights, per-kind decay half-lives, admission thresholds, and promotes recurring dismissed patterns into `learned_noise_patterns` — committing ONLY when benchmark non-regression passes, with automatic rollback and freeze support.
3. **Pillar A (Multi-Kind Extraction & WAL Maintenance):** Extract genuine `Decision`, `Gotcha`, `Preference`, and `Architecture` atoms from harness transcripts (not just `FixPlaybook`!), and auto-trigger SQLite `PRAGMA optimize` + FTS5 optimize + passive WAL checkpoint when WAL exceeds threshold (targeting the `3.59 MB` live WAL bloat).
4. **Pillar D (CLI == MCP == UI == Core Parity):** Add `tune`, `hygiene`, and `feedback` verbs across `CommandDispatcher`, `McpServer`, `AiNativeHelp`, pure-Ferro `src/core/`, and Anti-AI-Slop Desktop UI controls (Quarantine Review, Freeze/Auto-Tune, Rollback, Helpful/Noise feedback).

---

## Iteration 2 — Closed-Loop Adaptive Engine, Cross-Surface CLI/MCP Telemetry, Multi-Kind Extraction & Pure-Ferro Parity

**Commit:** pending (`develop`)  
**Date:** 2026-12-30

### What Shipped
- **`AdaptiveEngineController`** (`hosts/macos-swiftui/Sources/FerroMemoriesKit/AdaptiveEngineController.swift`):
  - `analyzeTelemetry`: computes overall & per-intent CTR, 60s query reformulation misses, helpful/noise balance, average latency, token utilization, and WAL bytes.
  - `extractRecurringNoisePatterns`: extracts recurring 3-gram phrases (`>= 12` chars) appearing in `>= 2` noise/quarantined atoms and `0` pinned/helpful atoms.
  - `proposePolicy` + `evaluateAndApply`: shadow-evaluates bounded adjustments across **Indexing** (`bm25FieldWeights`), **Serving** (per-intent `rrfWeights`, `hebbian`, `mmrDiversityLambda`), and **Storage** (per-`AtomKind` decay half-lives, admission thresholds); enforces hard non-regression gate against `IntelligenceBenchmarkSuite`; auto-triggers SQLite/FTS5/WAL maintenance when `walBytes > 2 MB` or `signals >= autoOptimizeIntervalOps`; supports instant `rollback` and `freeze`.
  - `applyFeedback`: handles `helpful`/`noise` ratings with Hebbian reinforcement, penalty, optional quarantine, and automatic recurring noise pattern learning.
  - Wired into `RemSleepScheduler.runOnce(...)` alongside `MemoryHygieneEngine.mergeNearDuplicates(...)`.
- **Multi-Kind Transcript Extraction** (`HarnessWatcherService.swift` + `CognitiveEngine.swift`): added `inferPromotedKind(...)` and normative prefix promotion (`Decision:`, `Architecture:`, `Invariant:`, `Gotcha:`, `Preference:`, `Never/Always/Prefer` directives), strictly admission-gated so live DBs accumulate `Decision`, `Architecture`, `Gotcha`, and `Preference` atoms instead of only `FixPlaybook`.
- **1:1 CLI == stdio MCP Parity & Telemetry** (`AiNativeHelp.swift`, `McpServer.swift`, `CommandDispatcher.swift`):
  - Recorded Ring-0 `UsageSignalRecord` automatically on both CLI and MCP calls (`briefing`, `search`, `why`, `fix`, `get`, `pin`, `forget`).
  - Added 3 new 1:1 verbs (`20 → 23` total): `tune` (`status|evaluate|apply|rollback|freeze|unfreeze|history|benchmark|maintenance`), `hygiene` (`audit|quarantine|list|restore|prune|merge`), and `feedback` (`helpful|noise`).
  - Kept `help --llms` compact (`< 2048` bytes).
- **Pure-Ferro Core Parity** (`src/core/consolidation.ferro`, `tests/five_traps_tests.ferro`): added `PolicyBounds`, `clamp_policy_bounds`, `admission_detects_noise_wrapper`, `compute_salience_bp`, and `fm_08_adaptive_policy_bounds_noise_wrapper_and_salience`.

### Measured Benchmarks (Iteration 2)
| Metric | Before (Iter 1) | After (Iter 2) | Status |
| :--- | :---: | :---: | :---: |
| Closed-loop self-tuning + noise pattern learning + freeze + rollback test | n/a | **PASS** (`0.337s`) | PASS |
| Multi-kind transcript extraction (`Decision`/`Preference`/`Gotcha`/`FixPlaybook`) | `FixPlaybook` only | **4/4 kinds**, 0 dumps | PASS |
| CLI == stdio MCP 1:1 verbs (`tools/list`) | `20` | **`23`** (`tune`, `hygiene`, `feedback`) | PASS |
| Pure-Ferro core tests (`ferro check` + `ferro test`) | `8/8` | **`9/9`** (`669 ms`, 0 diagnostics) | PASS |
| `IntelligenceBenchmarkTests` | `4/4` | **`6/6`** (`0.466s`) | PASS |
| `FerroMemoriesCliTests` | `6/6` | **`7/7`** (`11.44s`) | PASS |
| Rulebook Sync (`node .rules/sync.mjs --check`) | `inSync: true` | **`inSync: true`** | PASS |

### Next Bottleneck (Iteration 3)
1. **Desktop UI (`FerroCoreBridge.swift` + `ScreensCognitive.swift`):** Capture UI `usage_signals` (selection, copy, open-file, search refinements), add Anti-AI-Slop **Helpful / Noise** feedback buttons on Overview/Search inspectors, and add a compact **Adaptive Engine & Quarantine Hygiene** card in **Activity & Sleep** (active policy revision, Freeze/Auto-Tune toggle, Run Self-Tune, 1-click Rollback, WAL Maintenance, and Quarantine review: Restore / Prune).
2. **Build, Notarize, Reinstall, Relaunch & Live Verification:** Rebuild (`sh scripts/bundle-macos.sh`), notarize (`sh scripts/package-dmg.sh --skip-bundle --require-notary`), atomically reinstall `/Users/ryan/.local/bin/ferro-memories`, replace `/Applications/FerroMemories.app`, restart LaunchAgent, run live `tune maintenance` + `hygiene audit`/`quarantine` on `~/.ferro-memories/brain.db` (reducing WAL bloat and quarantining the pre-existing noise artifacts reversibly!), and verify visually via `ferro-desktop` screenshots.

---

## Iteration 3 — Dense-Vector & Multi-Hop Graph Retrieval, Desktop UI Controls, Live Hygiene & CLI Subcommand Fix

**Commit:** pending (`develop`)  
**Date:** 2026-12-30

### What Shipped
- **Live Dense-Vector Cosine + Adaptive 1-Hop/2-Hop Spreading Activation** (`CognitiveEngine.swift`, `IntelligenceEngine.swift`):
  - Preloaded int8 `atom_vectors` + bidirectional `graph_edges` adjacency into `BrainStore` cache.
  - Added `storeAtomVector(atomId:embedderId:vector:)`, `search(..., queryVector:)`, `RankingExplanation`, and `explainRanking(query:atomId:context:)`.
  - Enabled adaptive `1-hop` / `2-hop` spreading activation governed by `policy.spreadingActivationMaxHops`.
- **Desktop UI Telemetry & Anti-AI-Slop Controls** (`FerroCoreBridge.swift`, `ScreensCognitive.swift`):
  - Captured Ring-0 `UsageSignalRecord(surface: "ui", ...)` across search, copy, open-file, pin, edit, forget, and explicit feedback.
  - Added `Salience %` readout + `Helpful` / `Noise` buttons on Overview's Selected Atom Detail card.
  - Added `Intent` + `Policy Rev #N` caption on Search Debugger.
  - Added **Self-Adapting Policy Engine** and **Memory Hygiene & Quarantine** cards on Activity & Sleep.
- **Live Testing Fixes Caught & Resolved Immediately:**
  - Added positional subcommand mapping for `tune`, `hygiene`, and `feedback` in `FerroMemoriesCli/main.swift`.
  - Hardened `MemoryAdmissionClassifier.isCleanCitedPath` against Git branch-tracking refs (`feat/...origin`, `claude/...origin`).

### Measured Benchmarks & Live Store Results (Iteration 3)
| Metric | Before (Iter 2) | After (Iter 3) | Status |
| :--- | :---: | :---: | :---: |
| Live Release `tune benchmark`: Admission P / R / F1 | 1.00 / 1.00 / 1.00 | **1.00 / 1.00 / 1.00** (12 TP, 12 TN, 0 FP, 0 FN) | PASS |
| Live Release `tune benchmark`: Exact / Paraphrase Hit@1 | 1.00 / 1.00 | **1.00 / 1.00** | PASS |
| Live Release `tune benchmark`: NDCG@5 / MRR@1 | 1.00 / 1.00 | **1.00 / 1.00** | PASS |
| Live Release `tune benchmark`: Unique Fact Ratio | >= 0.85 | **0.899** | PASS |
| Live Release `tune benchmark`: p95 Latency | < 10 ms | **`0.214 ms`** (46× headroom) | PASS |
| Live `~/.ferro-memories/brain.db` Estimated Noise Rate | `22.16%` (31 noise, 4 dup clusters) | **`0.00%`** (`144/144` healthy, `41` reversibly quarantined: `31` noise + `10` merged dupes) | PASS |
| Live SQLite + FTS5 + WAL Maintenance (`tune maintenance`) | unoptimized | **`28.2 ms`** (`ok: true`) | PASS |
| `IntelligenceBenchmarkTests` / `FerroMemoriesCliTests` / Pure-Ferro | 6/6 / 7/7 / 9/9 | **7/7 / 7/7 / 9/9** | PASS |
| Apple Notarization (`spctl --assess`) & `list-surfaces` | n/a | **`Notarized Developer ID`**, `surfaces: []`, `0.7%` CPU | PASS |

### Top Real-World Bottlenecks Uncovered by Visual Screenshot Audit (Iteration 4)
Inspecting `iter3-overview.png` and `iter3-activity-sleep.png` caught 5 live noise patterns + 1 above-the-fold layout win:
1. **Empty/punctuation-only summaries** (`[]`, `"}`) bypassed `low_information_body` because auto-generated titles were `>= 18` chars.
2. **Git diff `a/`/`b/` prefixes** (`a/runtime/Host/Sources/...`) mis-extracted as paths.
3. **MCP background-task notices** (`MCP tool "..." is still running after 120s. It was moved to the background as task ...`).
4. **Raw JSON stdout dumps** (`{ "surface": "terminal-pane-chrome", ... }`) and `Building for debugging...\n"}` fragments.
5. **Raw `git status` diff lists** (`## fix/...origin/develop M ...`) leaking into summaries.
6. **Above-the-fold layout in Activity & Sleep:** Move **Self-Adapting Policy Engine** + **Memory Hygiene & Quarantine** above the 25-row JSONL stream so live tuning/quarantine state is immediately visible on `1380×840`.

---

## Iterations 4–6 — Live Noise Hardening, Assistant Chat, Non-Scrolling Tabbed Overview & Inverted Posting Index

**Date:** 2026-12-30  
**Branch:** local `develop`

### What Shipped
- **Real-World Admission & Noise Hardening (`30 → 34` corpus cases):**
  - Expanded `MemoryAdmissionClassifier` (`IntelligenceEngine.swift`) to reject empty/punctuation-only summaries (`summaryAlnumCount < 14`), `a/`/`b/` git-diff path prefixes, MCP/Claude background-task notices (`is still running after `, `moved to the background as task`, `command running in background with id:`, `output is being written to:`, `building for debugging`), raw JSON stdout payloads, `git status` listings, CI workflow run tables (`ci_run_table_dump`), folded large dumps (`chars folded]`), numbered log/PRD dump lines (`numbered_log_or_file_line`), and embedded JSON status payloads (`embedded_json_payload`).
  - Hardened `HarnessWatcherService.extractTurns` to strip `a/`/`b/` prefixes in `extractCitedPath`, exclude Claude `role: "user"` `tool_result` blocks and huge file reads (`> 2000` chars) from directive promotion, and strip repeated duplicate leading kind prefixes (`while` loop so `Architecture: architecture:` collapses cleanly to `Architecture:`).
  - Mirrored background-task and `chars folded]` wrapper guards in pure-Ferro `src/core/consolidation.ferro` and `tests/five_traps_tests.ferro` (`9/9` passing).
- **Inverted Posting Index & Parallel `entries` Array (`CognitiveEngine.swift`):**
  - Replaced per-query dictionary lookups and full-scan `Set<String>` hashing in `BrainStore.search()` with a strictly parallel `entries: [AtomIndexEntry]` array and lazily rebuilt inverted `postings: [String: [Int]]` index plus a flat contiguous `candidateFlags: [Bool]` buffer (keeping the `10.0 ms` Trap 3 ceiling intact).
  - Reduced Release `tune benchmark` p95 latency from **`0.214 ms → 0.123 ms` (`-42.5%`, `81×` headroom under the `10 ms` Trap 3 budget)**.
- **Front-and-Center Assistant Console & Non-Scrolling 3-Tab Overview (`MemoryDialogueEngine.swift`, `FerroCoreBridge.swift`, `ScreensCognitive.swift`):**
  - Removed all `"filtered"` noise narration cards from the **Assistant** console (filtered noise lives exclusively in the right-rail `Live Hippocampus` defaulting to `Important Only`); added explicit Assistant action/thought narration (`makeAssistantAction`) for tuning evaluations, REM sleep, DB maintenance, duplicate merge, feedback, freeze/resume, and rollback.
  - Restricted Ollama chat refinement to `conceptualDesign` (`2.5s` timeout) so factual prompts (`What did you learn?`, `Any noise to clean?`, `How are you tuning?`) stream grounded prose replies in `< 200 ms`.
  - Refactored `BrainOverviewView` into a **viewport-locked, zero-outer-scroll 3-tab workspace** inside the existing 2-bar chrome ceiling: **`Assistant`** (default initial tab: left full-height chat console + right full-height `Live Hippocampus`), **`Memories`** (left `GeometryReader`-driven viewport-fit paginated atoms + right full detail inspector), and **`Health & Priming`** (4 Cognitive Strata Health Deck + Git Freshness Monitor + 1-Hop Priming Cue). Moved `+ Remember Atom`, `Edit`, `Supersede`, and `Forget` into themed modal sheets.

### Measured Benchmarks & Live Store Results (Iteration 6)
| Metric | Before (Iter 3) | After (Iter 6) | Status |
| :--- | :---: | :---: | :---: |
| Admission Precision / Recall / F1 (34-case corpus) | 1.00 / 1.00 / 1.00 (24 cases) | **1.00 / 1.00 / 1.00** (12 TP, 22 TN, 0 FP, 0 FN) | PASS |
| Retrieval: Exact Hit@1 / Paraphrase Hit@1 | 1.00 / 1.00 | **1.00 / 1.00** | PASS |
| Retrieval: NDCG@5 / MRR@1 / Unique Fact Ratio | 1.00 / 1.00 / 0.899 | **1.00 / 1.00 / 0.899** | PASS |
| Release `tune benchmark` p95 Latency | `0.214 ms` | **`0.123 ms`** (**`-42.5%`**, `81×` headroom) | PASS |
| Live `brain.db` Estimated Noise Rate | `0.00%` (`144` healthy, `41` quarantined) | **`0.00%`** (`69` healthy, `133` reversibly quarantined, `0` noise candidates, `0` dup clusters) | PASS |
| Live SQLite + FTS5 + WAL Maintenance | `28.2 ms` | **`4.98 ms`** (`ok: true`) | PASS |
| Live Self-Adaptation (`Tune` button → Policy Rev #1) | Rev #0 (baseline) | **Applied Rev #1** (4 bounded adjustments: `hebbian`, `error_sig`, `cited_path`, `FixPlaybook` decay) | PASS |
| Cross-Platform CI (`verify-crossplatform-ci.sh`) | 6/6 PASS | **6/6 PASS** (`42/42` Kit, `7/7` CLI, `7/7` Linux, Windows XML/C#, cross-target) | PASS |
| Pure-Ferro (`ferro check` + `ferro test`) | 9/9 PASS | **9/9 PASS**, `ok: true` | PASS |
| Rulebook Sync (`node .rules/sync.mjs --check`) | `inSync: true` | **`inSync: true`** | PASS |
| Apple Notarization & Gatekeeper | Notarized Developer ID | **`Notarized Developer ID`**, valid on disk | PASS |
| Live Visual Verification (3 Tabs + Interactive Chat) | — | Zero outer scroll, zero `"filtered"` chat cards, instant grounded reply + Rev #1 narration, viewport-fit pagination (`1 / 9`) | PASS |
