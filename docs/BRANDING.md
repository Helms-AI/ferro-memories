# FerroMemories — Logo, Branding & Theme Guide

## 1. Visual Family Cohesion (Ferro Ecosystem)

**FerroMemories** sits directly beside **FerroDisk** and **FerroCapture** in the Dock, Finder, and system tray:

- **Container:** Dark brushed gunmetal forged-steel rounded macOS squircle with a subtle machined metallic bezel catching cool-silver top studio lighting.
- **Centerpiece:** Heavy, sculptural, faceted beveled brushed-steel **`F`** monogram matching the exact silhouette weight and industrial finish of `FerroDisk`.
- **Signature Signal:** Precision recessed **`#dc2626`** crimson neural synapse nodes & circuit filaments glowing inside the beveled steel body of the `F`—visually distinguishing cognitive memory from `FerroDisk`'s storage prism and `FerroCapture`'s optical viewfinder/tally.

Reference sibling icons (read-only):
- `/Users/ryan/GitHub/ryanhelms/MangoDisk/ferro-app/macos-swiftui/Sources/FerroDisk/Resources/ferro-icon-512.png`
- `/Users/ryan/GitHub/helms-ai/ferro-capture/branding/ferro-capture-icon-512.png`

## 2. Promoted App Icon & Concept Gallery

> **Selected Primary App Icon (Phase 2):**
> - **Concept A — Neural Core** -> promoted to `branding/ferro-memories-icon-1024.png`, `branding/ferro-memories-icon-512.png`, and `branding/AppIcon.icns` (full `16`–`1024` `@1x`/`@2x` macOS iconset).
> - **Tray Icons:** `branding/tray-idle.svg` (monochrome template) and `branding/tray-active.svg` (with live `#dc2626` pulsing synapse node).

| Concept | File | Motif | Assessment |
| :--- | :--- | :--- | :--- |
| **A — Neural Core (Promoted)** | [`branding/concepts/icon-concept-a-neural-core.png`](../branding/concepts/icon-concept-a-neural-core.png) | Exact FerroDisk-family chiseled beveled steel `F` inlaid with glowing `#dc2626` crimson neural synapse nodes & branching circuit filaments inside the recessed steel channels | Tightest Dock family cohesion with FerroDisk & FerroCapture; zero motif overlap; unmistakably reads as a living cognitive memory network |
| **B — Synapse Lattice** | [`branding/concepts/icon-concept-b-synapse-lattice.png`](../branding/concepts/icon-concept-b-synapse-lattice.png) | Interlocking faceted steel `F` joined by 4 luminous ruby synapse nodes and crisp crimson trace channels | High geometric clarity at `32px–64px` small icon sizes |
| **C — Cortex Rings** | [`branding/concepts/icon-concept-c-cortex-rings.png`](../branding/concepts/icon-concept-c-cortex-rings.png) | Concentric machined Trust Ring (Ring 0–3) grooves etched behind a beveled `F` with a central glowing crimson synapse hub | Strongly conveys concentric Trust Rings and collective Synapse topology |
| **D — Engram Prism** | [`branding/concepts/icon-concept-d-engram-prism.png`](../branding/concepts/icon-concept-d-engram-prism.png) | Monolithic chiseled `F` with 5-node crimson constellation and upper-right pulse dot | Exploratory hybrid; retired in favor of Concept A to avoid overlapping FerroDisk's diamond and FerroCapture's tally dot |

## 3. Menu-Bar / System-Tray Brain HUD Glyphs

Crisp `24×24` geometric vector templates engineered for optical clarity at `16px–22px` across macOS menu bar (`NSStatusItem`), Windows notification area, and Linux StatusNotifierItem:

| State | Asset | Visual Treatment |
| :--- | :--- | :--- |
| **Idle** | [`branding/tray-idle.svg`](../branding/tray-idle.svg) | Monochrome `currentColor` template (`1.75px` stroke): rounded forged frame + minimalist geometric `F` with three terminal synapse nodes |
| **Active / Pulsing** | [`branding/tray-active.svg`](../branding/tray-active.svg) | Upper-right corner opens to a glowing `#dc2626` synapse pulse ring while Hippocampus ingestion, REM Sleep consolidation, Synapse sync, or MCP retrieval is active |

## 4. Wordmark Lockups

- Dark surfaces: [`branding/wordmark-dark.svg`](../branding/wordmark-dark.svg) (`Ferro` in `#f1f5f9` + `Memories` in `#dc2626`, `#7c879b` `IBM Plex Mono` subtitle `COGNITIVE MEMORY & SYNAPSE`)
- Light surfaces: [`branding/wordmark-light.svg`](../branding/wordmark-light.svg) (`Ferro` in `#0f172a` + `Memories` in `#b91c1c`, `#64748b` subtitle)

## 5. Typography

| Role | Font Family | Usage |
| :--- | :--- | :--- |
| **Display / Brand** | `Syne` Bold (OFL) | Top-bar wordmark, hero welcome headings, empty states |
| **UI Sans** | Native OS (`SF Pro` / `Segoe UI Variable` / system sans) | Navigation pillars, atom cards, forms, Airlock approvals, settings |
| **Technical Mono** | `IBM Plex Mono` Regular (OFL) | Contract IDs (`@ferro/embedder@1`), BLAKE3 hashes, Git commits, file paths, CLI flags, score breakdowns, token budgets |

## 6. Official `@ferro/theme@1` Palettes

All 6 official theme providers are consumed verbatim from `Helms-AI/ferro-ui/src/ui/themes.ferro`:

| Theme ID | Mode | `radius_sm` | Canvas | Surface | Elevated | Border Subtle | Border Strong | Text Primary | Text Secondary | Text Muted | Accent | Accent FG | Success | Warning | Danger |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `ferro` | Dark | `4` | `#0b0d12` | `#131720` | `#1c212e` | `#272e3f` | `#3e4860` | `#f1f5f9` | `#a1adbf` | `#7c879b` | `#dc2626` | `#ffffff` | `#34d399` | `#fbbf24` | `#f87171` |
| `ferro-light` | Light | `4` | `#f8fafc` | `#ffffff` | `#f1f5f9` | `#e2e8f0` | `#94a3b8` | `#0f172a` | `#475569` | `#64748b` | `#b91c1c` | `#ffffff` | `#15803d` | `#b45309` | `#b91c1c` |
| `obsidian` | Dark | `4` | `#0b0f17` | `#121826` | `#1b2436` | `#243047` | `#3b4c6e` | `#e6edf3` | `#9fb0c8` | `#7c8ea8` | `#38bdf8` | `#08121f` | `#34d399` | `#fbbf24` | `#f87171` |
| `paper` | Light | `4` | `#f8fafc` | `#ffffff` | `#f1f5f9` | `#e2e8f0` | `#94a3b8` | `#0f172a` | `#475569` | `#64748b` | `#1d4ed8` | `#ffffff` | `#15803d` | `#b45309` | `#b91c1c` |
| `helms` | Dark | `4` | `#090d16` | `#111827` | `#1c2538` | `#263248` | `#3f5273` | `#f1f5f9` | `#a5b4cf` | `#7b8ba6` | `#60a5fa` | `#07101f` | `#22c55e` | `#f59e0b` | `#ef4444` |
| `high-contrast` | Dark | `2` | `#000000` | `#0a0a0a` | `#161616` | `#767676` | `#ffffff` | `#ffffff` | `#e5e5e5` | `#cccccc` | `#ffd400` | `#000000` | `#4ade80` | `#fde047` | `#ff6b6b` |
