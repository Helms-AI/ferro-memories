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
