# FerroMemories — Interactive Mockups & Visual Audit (Phase 3)

## Interactive Prototype

Open [`mockups/index.html`](../mockups/index.html) directly in any modern browser to inspect all **9 cognitive surfaces**, test live Knowledge Graph node inspection & `route-explain` dry-run simulation, and hot-swap all **6 official `@ferro/theme@1` palettes** (`ferro`, `ferro-light`, `obsidian`, `paper`, `helms`, `high-contrast`).

- **Keyboard shortcuts:** `1`–`9` switch directly between Surfaces 01–09.
- **Query parameters:** `?screen=<slug>&theme=<theme-id>&embed=1` (`embed=1` hides the outer prototype switcher bar for clean `1440×900` framing).

## Captured Audit Screenshots (`mockups/screenshots/`, `1440×900`)

| # | Screenshot | Slug | Surface Description |
| :---: | :--- | :--- | :--- |
| 01 | `01-tray-brain-hud.png` | `tray-brain-hud` | Persistent macOS Menu-Bar **Brain HUD**, quick hybrid search, 1-click Retrieval Context Lens switcher (`Auto`, `This Repo Only`, `All Work`, `Isolated`), user-selectable default landing mode & **Tray-Only / Headless** mode |
| 02 | `02-brain-overview.png` | `brain-overview` | Frameless Ferro shell with Neural Core icon + `FERROMEMORIES` `Syne` wordmark, 4-Strata health deck (Working Memory, Hippocampus Ring 0, Neocortex Graph, REM Consolidation), `118 / 150`-token 1-hop Priming Cue preview, and Git-anchored Freshness monitor |
| 03 | `03-knowledge-graph.png` | `knowledge-graph` | **Interactive Knowledge Graph Explorer** (2D/3D projection, 1-hop Spreading Activation halo, clickable atom/entity nodes, causal `corroborates`/`supersedes` edges, and right-hand Inspector with `Pin` and `Graduate to .rules/`) |
| 04 | `04-search-debugger.png` | `search-debugger` | **Hybrid Search & Retrieval Debugger**: exact token (`G004`) + semantic paraphrase query `< 10 ms`, `--budget-tokens 600` whole-card packing (`384 used · 0 truncated`), and transparent 5-signal RRF Score Breakdown (`BM25F Code`, `Dense Vector`, `1-Hop Graph`, `Freshness`, `Trust Tier`) |
| 05 | `05-brain-activity-sleep.png` | `brain-activity-sleep` | **Brain Activity & REM Sleep Consolidation**: live `< 50 ms` Hippocampus byte-offset JSONL stream across Claude Code / Codex / Antigravity / OpenCode, Trap-1 noise folding (`412 -> 1`), DLQ secret redaction readout, and REM Sleep schedule/policy controls |
| 06 | `06-synapse-mesh.png` | `synapse-mesh` | **Synapse Mesh & Outbound Airlock**: Ring 0–3 concentric trust ring status (`Ring 0 · Protected`), all 5 pluggable `@ferro/synapse-transport@1` transports, 3-Gate Outbound Airlock **Daily Sleep Review** approval table, corroboration feed, and `0 Raw Vectors` wire invariant |
| 07 | `07-vaults-routing.png` | `vaults-routing` | **Vaults & Routing Studio + Shared Rule Simulator**: 4-Layer Precedence stack (`Layer 1 Hard Security Floor: On · Protected`, `.ferro-memories.toml`, User Rules, Lenses) and live `route-explain` `RouteTrace` dry-run simulator |
| 08 | `08-harness-embedder.png` | `harness-embedder` | **Harness & Smart Embedding Setup**: live `@ferro/harness-discovery@1` detected harnesses with guided 1-click config diff preview (MCP + Skill + 150-token Priming Hook) and auto-detected `@ferro/embedder@1` Tier 0 / Tier 1a / Tier 1a+ / Tier 1b / Tier 2 matrix |
| 09 | `09-settings-cli-mcp.png` | `settings-cli-mcp` | **Settings, Themes & 1:1 CLI/MCP**: live 6-theme `@ferro/theme@1` switcher, default landing view, `memories graduate` Rulebook bridge, `ferro-memories@helms-ai` `0.1.0` plugin lockstep, `help --llms` preview, and live CLI/MCP audit log (including `E_RING_VIOLATION` denial) |
| 10 | `10-brain-overview-ferro-light.png` | `brain-overview` (`ferro-light`) | Full `@ferro/theme@1` light-mode parity verification (`#f8fafc` canvas, `#ffffff` cards, `#b91c1c` crimson accent) |

## Anti-AI-Slop Visual Audit Findings & Fixes

- **Graph edge label collision fixed:** Initial inspection of `03-knowledge-graph.png` caught edge labels slightly crossing edge strokes and node labels; fixed with subtle `--bg-canvas` pill backdrops and centered offsets, then re-captured and verified clean.
- **Hard invariants verified across all 10 frames:** `<= 1` semantic status + `<= 1` category tag per card/row, single primary accent CTA per surface, `<= 2` stacked top chrome bars, persistent visible labels, `< 40`-char placeholders, preserved technical casing (`@ferro/embedder@1`, `refs/ferro/memories`, `G004`, `E_RING_VIOLATION`), and truthful `On · Protected` lock badges.
