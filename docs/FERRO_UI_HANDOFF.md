# Upstream `ferro-ui` `v0.3.0` Handoff Brief

**From:** `Helms-AI/ferro-memories` (`develop` @ `424608f`)  
**Target Session:** `"Ferro: Full Blood Codebase Analysis & Minimal-LOC Blueprint"` (`777065e1-fa4a-4c19-94dd-511ee92a0e32`) / `Helms-AI/ferro-ui` maintainers  
**Original `agent-bus` Room / Envelope:** `ferro-build` · delivered **`9be42d2c-18a3-4762-bba6-9ea7997c7d97`** (`nats:bus/9be42d2c-18a3-4762-bba6-9ea7997c7d97`, superseding earlier `c64233ed-7b0e-4c9f-8977-cf0eb0518bb0` which hit transient `nats_unavailable`)  
**Verified Compatibility Baseline:** `Helms-AI/ferro-ui` `develop` @ `53eeb7d` (PR #68) — `ferro build --plugger plugger.lock --target macos-arm64` succeeds cleanly (`133 KB` `ferro-memories-core`).

---

## Currently Adopted Modules (`plugger.lock.example`)

- Core: `version.ferro`, `i18n.ferro`, `base.ferro`, `icons.ferro`, `theme.ferro`, `themes.ferro`, `nodes.ferro`, `audit.ferro`, `extensions.ferro`, `mvu.ferro`, `renderers.ferro`
- System & Framing (`v0.3.0`): `genui.ferro`, `sys_controls.ferro`, `sys_routing.ferro`, `layout_tokens.ferro`, `bridge_contract.ferro`

*(Deliberately excluded: `containers/desktop_frames.ferro` due to bug #1 below.)*

---

## 4 Verified Upstream Items Requested

### 1. Literal `${ln}` Template Interpolation Bug
- `src/ui/containers/desktop_frames.ferro:36` emits literal `${ln}` inside `out.push(...)` instead of calling `push_u64(...)`.
- Same pattern observed in `src/ui/containers/pro_layouts.ferro:54` and `src/ui/containers/workspace_grids.ferro:92,94,105`.

### 2. `SwiftUiIrRenderer` Omissions & Duplicate JSON Key
- `SwiftUiIrRenderer` (`src/ui/renderers.ferro`) omits:
  - `shell.modal` (currently HTML-only)
  - `UiDocument.chrome` and `safe_area` (`SafeAreaTokens`)
  - `SystemTray` (`sys_sync.tray`)
- Button JSON emits a duplicate `"tone"` key (`"tone":"primary",...,"tone":"neutral"`).

### 3. Summary-Only `render_ir_json` on Form & Overlay Controls
These controls emit complete HTML/TUI markup, but `render_ir_json` drops essential fields needed by native SwiftUI / WinUI 3 / GTK4 hosts:
- `Slider`: drops `value`, `min_val`, `max_val`, `step`, `range_end`, `is_range`
- `Checkbox`: drops `state`, `description`
- `DiffViewer`: drops `lines[]`, `added_count`, `removed_count`
- `EmptyState`: drops `icon`, `description`, `cta_label`, `cta_action`
- `SheetModal`: drops `open`, `subtitle`, `primary_label`, `cancel_label`, `body_html`
- `TextField`: drops `password`, `placeholder`, `error_msg`

### 4. Missing Native Primitives (Currently Host-Native in `FerroMemories`)
1. Stacked / multi-series **score breakdown bar** (BM25 / Vector / Graph / Freshness / Trust)
2. **3D spatial viewport** container + camera/node-edge IR (`CanvasViewport` is 2D only)
3. **QR code / peer pairing** panel
4. **Ordered rule-chain** editor (move up/down priority)
5. **Keychain-bound secret input** (`secret_ref`, reveal toggle, zero-echo policy)

---

## Re-Sync Check After Upstream Ships Fixes
Once `Helms-AI/ferro-ui` merges any of the above, update `plugger.lock.example` and verify:

```sh
node .rules/sync.mjs --check
ferro check --json .
ferro test .
ferro build --plugger plugger.lock --target macos-arm64 src/app/main.ferro -o /tmp/fm-mac
ferro build --plugger plugger.lock --target linux-aarch64 src/app/main.ferro -o /tmp/fm-linux
ferro build --plugger plugger.lock --target windows-x86_64 src/app/main.ferro -o /tmp/fm-win.obj
```
