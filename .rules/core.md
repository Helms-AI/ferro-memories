---
description: "Repository scope, cognitive memory invariants, host boundaries, and verification gates for Helms-AI/ferro-memories."
mode: always
priority: 70
---

# Repo Scope: `Helms-AI/ferro-memories` (Cross-Harness Cognitive Memory & Collective Synapse)

- **Owns:** Pure-Ferro 4-strata cognitive memory engine (`src/core/`), MVU desktop core (`src/app/main.ferro`, `ferro-memories-core`), EIP `MemoryRouter` & cryptographic Ring 0–3 Synapse Merkle-DAG, `plugger.lock`-bound OS hosts (`hosts/macos-swiftui/`, `hosts/windows-winui3/`, `hosts/linux-gtk4-wayland/`), universal multi-harness `plugin/` (1:1 CLI == stdio MCP), branding, interactive mockups, and 5-Trap adversarial TDD suite (`tests/`).
- **Excludes:** Never edit `Helms-AI/ferro`, `ferro-capture`, `ferro-harness-detection`, `ferro-plugger`, or `ferro-ui` from this repo; consume sibling contracts (`@ferro/harness-discovery@1`, `@ferro/theme@1`, `@ferro/renderer@1`) strictly via versioned contracts and verified `plugger.lock`.
- **Hard 5-Trap Invariants:** Every change MUST preserve all five adversarial TDD gates: (1) zero Transcript Soup, (2) zero Zombie/Stale facts, (3) exact-token + semantic hybrid retrieval `< 10 ms`, (4) strict `--budget-tokens` whole-card packing with zero truncation, and (5) fail-closed `GuardedPipeline` redaction + Vault isolation + Ring-0 sovereignty (`E_RING_VIOLATION` on raw Ring-0 egress; never sync raw vectors).
- **Verification:** Run `node .rules/sync.mjs --check`, `ferro check --json .`, and `ferro test .` before committing or opening PRs.
