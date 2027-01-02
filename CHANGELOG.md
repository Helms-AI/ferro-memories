# Changelog

All notable changes to **FerroMemories** (`Helms-AI/ferro-memories`) are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed
- **Data loss:** sleep never deletes a memory for good. Each sleep aged every memory by 30 days, and sleep can run every 30 minutes. Now a memory goes only when its files are gone and nobody used it for 180 days, and it goes to the quarantine, where it can be restored.
- **Data loss:** sleep reads the saved memories again before it starts. Before, `ferro-memories watch` could undo a pin or an edit, or bring back a forgotten memory.
- **Data loss:** sleep folds two memories only when they are exact copies, and merges near-duplicates only inside one vault.
- The switches for removing and sharing memories now work, and `watch` follows a changed setting without a restart.
- All processes share the time of the last sleep, and "Deterministic Only (Off)" no longer sleeps every minute.

## [0.1.0] - 2026-12-29

### Added
- **Phase 0 Bootstrap:** Local GitFlow (`main` + `develop`), Rulebook `ferro-hub` integration (`base`, `plugger`, `app`), `VERSION` lockstep, `workspace.ferro`, and checksum-pinned Ferro `v0.2.0` CI workflow.
- **Phase 1 Architecture & Protocol Specs:** `docs/PLAN.md`, `docs/ARCHITECTURE.md`, `docs/SYNAPSE_PROTOCOL.md`, `docs/AI_AND_MCP.md`, and `docs/PERFORMANCE_LEDGER.md`.
- **Phase 2 Branding & Visual Identity:** Forged-steel neural `F` icon concepts (`branding/concepts/`), promoted `AppIcon.icns` + `1024`/`512` PNGs, monochrome/active tray SVGs, dark/light `Syne` wordmarks, and `docs/BRANDING.md`.
- **Phase 3 Interactive Mockups:** Full-surface interactive `mockups/index.html` across all 9 cognitive views + 6 `@ferro/theme@1` themes, `1440x900` audit screenshots (`mockups/screenshots/`), and `docs/MOCKUPS.md`.
- **Phase 4 Core, Hosts & Universal Plugin:**
  - Pure-Ferro cognitive engine (`ferro-memories-core`) implementing 4-strata memory, Hebbian synaptic plasticity, EIP `MemoryRouter` (`RouteTrace`), fail-closed `GuardedPipeline` + `RedactorChain`, hybrid BM25F + dense + graph RRF retrieval, bounded-token card packing, cryptographic Ring 0–3 Synapse Merkle-DAG, and 5-Trap adversarial red-team TDD suite.
  - 3-target native builds (`macos-arm64`, `linux-aarch64`, `windows-x86_64`) via `plugger.lock` + `ferro-ui` `@ferro/theme@1` / `UiAuditVisitor`.
  - macOS SwiftUI 6 `FerroMemories.app` + persistent menu-bar Brain HUD + 1:1 AI-native CLI & stdio JSON-RPC 2.0 MCP server (`ferro-memories`).
  - Universal `plugin/` manifests in strict `0.1.0` lockstep across Antigravity, Claude Code, Codex, and Cursor.
  - Cross-platform parity hosts for Windows WinUI 3 (`hosts/windows-winui3/`) and Linux GTK4/Wayland (`hosts/linux-gtk4-wayland/`).
