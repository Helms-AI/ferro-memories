# FerroMemories

Cross-harness **Cognitive Memory Engine & Collective Brain Mesh** built on **Ferro**, **Ferro UI**, **Ferro Plugger**, and **Ferro Harness Detection**.

Local-first 4-strata living brain for AI coding agents — zero transcript soup, zero zombie stale facts, zero secret leakage, zero raw vectors on the wire, zero Electron.

## Binaries

| Binary | Role | Edited in This Repo? |
| :--- | :--- | :---: |
| **`ferro`** | External Ferro language compiler toolchain (`Helms-AI/ferro v0.2.0`) | **No** (read-only toolchain) |
| **`ferro-memories-core`** | Compiled pure-Ferro MVU + cognitive engine (`116.5 KB` macOS arm64, `129.8 KB` Linux aarch64, `131.2 KB` Windows x86_64; `61/61` `UiAuditVisitor` envelopes `audit_ok: true` across 9 views × 6 themes) | **Yes** (`src/core/`, `src/app/main.ferro`) |
| **`ferro-memories`** / **`FerroMemories.app`** | Native SwiftUI 6 desktop app (`2.18 MB`) + persistent Menu-Bar Brain HUD + 1:1 AI-native CLI & stdio JSON-RPC 2.0 MCP server (`plugin/runtime/ferro-memories-macos-arm64`, `914 KB`, `20` verbs) | **Yes** (`hosts/`, `plugin/`) |
| **`ferro-memories-knowledge`** | Optional Workshop worker for scoped project knowledge. Requires a separate authenticated provider for reads. | **Yes** (`hosts/macos-swiftui/`) |

## Project knowledge

See [Scoped reads and evidence](docs/PROJECT_KNOWLEDGE.md) for the read-only provider, supported tokenizers, host authorization, evidence receipts and rollback. The [Workshop worker](docs/PROJECT_KNOWLEDGE.md#workshop-worker) builds separately from the personal CLI and MCP server.

## Highlights (`v0.2.0`)

- **4-Strata Living Brain:** Working Memory (`<= 150`-token 1-hop priming cue), Hippocampus (`< 50 ms` Ring-0 byte-offset JSONL buffer), Neocortex typed associative graph (`Decision`, `Gotcha`, `FixPlaybook`, `Architecture`, `Preference`, `OpenThread`), and REM Sleep Consolidation (always-on zero-LLM Signal Extractor + configurable idle/AC local LLM consolidation) with Hebbian synaptic plasticity and Git-anchored freshness (`fresh`, `aged`, `drifted(N)`, `orphaned`).
- **5-Trap Adversarial TDD Verified:** Both pure-Ferro and Swift 6 tests enforce all five hard invariants: Trap 1 (Transcript Soup), Trap 2 (Zombie/Stale Facts), Trap 3 (Code-Aware BM25F + 128-bit Dense + 1-Hop Graph RRF `< 10 ms`), Trap 4 (`--budget-tokens` whole-card packing with `0` truncated cards), and Trap 5 (fail-closed `GuardedPipeline` + `RedactorChain`, isolated vaults, Ring-0 `E_RING_VIOLATION`, zero raw vectors on wire).
- **Unified Dynamic Compartmentalization (`MemoryRouter`):** Deterministic 4-layer precedence (`Layer 1 Hard Security Floor: On · Protected` -> `.ferro-memories.toml` -> User Rules -> Retrieval Context Lenses) with shared `route-explain` `RouteTrace` simulator.
- **Multi-Node Collective Brain Mesh (`@ferro/synapse-transport@1`):** Concentric Ring 0–3 trust boundaries, Ed25519-signed BLAKE3 Merkle-DAG atoms, 3-Gate Outbound Airlock with Daily Sleep Review default, and 5 pluggable transports (Git `refs/ferro/memories`, NATS/`agent-bus`, Direct P2P/Tailscale, BYO E2EE Cloud, Federated "Ask the Mesh").
- **Smart Auto-Detect `@ferro/embedder@1` & `@ferro/harness-discovery@1`:** Discovers local harnesses (guided 1-click install with config diff preview) and ranks all local/OS/BYO embedding tiers (`Tier 0` 0 MB BM25F, `Tier 1a` Apple `NaturalLanguage` 0 MB Recommended, `Tier 1a+` CoreML/MLX, `Tier 1b` Ollama/Magnitude, `Tier 2` opt-in Keychain BYO APIs).
- **Universal Plugin (`plugin/`) & Cross-Platform Parity:** Five versioned manifests in `0.2.0` lockstep across Antigravity, Claude Code, Codex, and Cursor; 1:1 GUI == CLI == stdio MCP (`20` verbs including `memories graduate` for Rulebook synergy); macOS SwiftUI 6 + Windows WinUI 3 (`hosts/windows-winui3/`) + Linux GTK4/Wayland (`hosts/linux-gtk4-wayland/`).

## Build, Test & Run

### 1. Pure-Ferro Cognitive Engine & 5-Trap Adversarial TDD

```sh
node .rules/sync.mjs --check
/Users/ryan/GitHub/helms-ai/ferro/ferro/target/release/ferro check --json .
/Users/ryan/GitHub/helms-ai/ferro/ferro/target/release/ferro test .
```

### 2. 3-Target Pure-Ferro MVU Core (`ferro-memories-core`)

Copy `plugger.lock.example` to `plugger.lock` (replacing `<FERRO_UI_ROOT>` with the released `Helms-AI/ferro-ui` v0.4.0 source directory at `fb478f4bea5ce1fb117bee864bbb00e241b7e8ab`), then compile:

```sh
FERRO=/Users/ryan/GitHub/helms-ai/ferro/ferro/target/release/ferro
"$FERRO" build --plugger plugger.lock --target macos-arm64 src/app/main.ferro -o .build/ferro-memories-core
"$FERRO" build --plugger plugger.lock --target linux-aarch64 src/app/main.ferro -o .build/ferro-memories-core-linux.o
"$FERRO" build --plugger plugger.lock --target windows-x86_64 src/app/main.ferro -o .build/ferro-memories-core-win64.obj
```

### 3. macOS SwiftUI 6 App, Tests, Bundle & Live CLI/MCP

```sh
swift test --package-path hosts/macos-swiftui
ferro-kit build                          # the app and the plugin, in dist/ferro-memories
ferro-kit build --name "Memories Scan"   # a preview that runs beside your normal app

# AI-native CLI discovery & stdio MCP
cd dist/ferro-memories
./plugin/runtime/ferro-memories help --llms
./plugin/runtime/ferro-memories help --json
./plugin/runtime/ferro-memories briefing --budget-tokens 150
./plugin/runtime/ferro-memories route-explain src/core/router.ferro
./plugin/runtime/ferro-memories mcp
```

### 4. Linux GTK4 / Wayland Host Parity Check

```sh
python3 -m py_compile hosts/linux-gtk4-wayland/*.py
python3 hosts/linux-gtk4-wayland/ferro_memories_gtk4.py
```

## Documentation

- [Product Plan & Roadmap](docs/PLAN.md)
- [Technical Architecture](docs/ARCHITECTURE.md)
- [Collective Brain Synapse Protocol](docs/SYNAPSE_PROTOCOL.md)
- [AI Integration, Harness Wiring, Universal Plugin & 1:1 CLI/MCP](docs/AI_AND_MCP.md)
- [Logo, Branding & Theme Guide](docs/BRANDING.md)
- [Interactive Mockups & Visual Audit](docs/MOCKUPS.md)
- [Performance & Verification Ledger](docs/PERFORMANCE_LEDGER.md)
