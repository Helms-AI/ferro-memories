---
description: "Enforce viewport-locked, non-scrolling tabbed layouts across all FerroMemories desktop pillars and subviews."
mode: always
priority: 75
---

# UI Layout Invariant: Non-Scrolling Tabbed Workspace

All FerroMemories desktop views (`Overview`, `Graph`, `Search`, `Activity & Sleep`, `Synapse`, `Vaults`, `Harnesses`, `Settings`) and parity hosts MUST use a **viewport-locked, non-scrolling tabbed layout**:

- **Zero outer page scrolling:** Never wrap a top-level pillar view in an outer `ScrollView`. Every root pillar view fills `.frame(maxWidth: .infinity, maxHeight: .infinity)` within the minimum window size (`1180×720`, default `1380×840`).
- **2-bar chrome ceiling with tabs in Bar 2:** Consolidate dense information into 2–3 cohesive domain tabs placed directly inside the contextual subbar (`FerroSubbar` via `FerroSubbarTabs`) on the leading side. Never add a 3rd stacked tab strip or horizontal toolbar above primary content.
- **Default initial tabs:** `Overview` opens on **`Assistant`** (left interactive dialogue console + right filtered `Live Hippocampus` defaulting to `Important Only`). Secondary tabs group related surfaces cleanly (`Memories`, `Health & Priming`, etc.).
- **Modal sheets for forms and confirmations:** All create/edit/supersede/pair/rule-builder/confirm flows MUST open in themed `.sheet(...)` modals inheriting the active `@ferro/theme@1` tokens — never inject inline expandable banners above a layout that push content below the fold.
- **Whole-item pagination or bounded inner scroll:** Inside locked panes, lists use either `GeometryReader`-driven viewport-fit pagination (whole rows only, zero mid-card slicing, compact `< 1 / N >` controls hidden when `totalPages <= 1`) or strictly bounded internal scrolling (e.g., chat history, live stream, wire payload, CLI help, audit log).
