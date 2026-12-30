# FerroMemories — Performance & Verification Ledger (`v0.1.0`)

Measured on Apple Silicon (`arm64-apple-macos14.0+`, external read-only `ferro 0.2.0` self-hosted pure-Ferro compiler, `ferro-ui` v0.3.0 via `plugger.lock`).

## 1. Binary & Cross-Target Compilation Ledger (Live Verified)

| Artifact | Target | Budget | Measured Size | Compile Time | Format / Notes |
| :--- | :--- | :---: | :---: | :---: | :--- |
| `.build/ferro-memories-core` | `macos-arm64` | `< 250 KB` | **`133.5 KB`** (`136,688 B`) | **`610.6 ms`** | Mach-O 64-bit arm64 executable; `ferro-ui` v0.3.0 (`genui`, `sys_controls`, `sys_routing`, `layout_tokens`, `bridge_contract`); `69` `nav`/`theme` `stdio_ndjson` envelopes `audit_ok: true` + `sync_state`, `route_explain`, `redact`, `synapse_validate`, `sys_controls` |
| `.build/ferro-memories-core-linux.o` | `linux-aarch64` | `< 250 KB` | **`169.2 KB`** (`173,256 B`) | **`654.1 ms`** | ELF 64-bit LSB relocatable, ARM aarch64 |
| `.build/ferro-memories-core-win64.obj` | `windows-x86_64` | `< 250 KB` | **`163.3 KB`** (`167,171 B`) | **`618.1 ms`** | Intel amd64 COFF object (link via WinUI 3 MSVC/LLD) |
| `dist/FerroMemories.app/Contents/MacOS/FerroMemories` | `macos-arm64` | Native SwiftUI 6 | **`2.18 MB`** (`2,290,992 B`) | **`11.26 s`** (previous release) | Frameless SwiftUI 6 desktop app + `NSStatusItem` Brain HUD; hardened-runtime Developer ID signed (`VARU69VXYA`) |
| `plugin/runtime/ferro-memories-macos-arm64` | `macos-arm64` | Unified CLI + MCP | **`914.0 KB`** (`935,904 B`) | included in release | 1:1 AI-native CLI == stdio JSON-RPC 2.0 MCP server (`20` verbs, `v0.1.0`) |

> **Delta vs. prior `ferro-ui` v0.2.x baseline:** `macos-arm64` grew `+17.0 KB` (`116.5 KB -> 133.5 KB`), `linux-aarch64` grew `+39.4 KB` (`129.8 KB -> 169.2 KB`), `windows-x86_64` grew `+32.1 KB` (`131.2 KB -> 163.3 KB`) while adopting `ferro-ui` v0.3.0 system controls, expanded secret redaction, and full `stdio_ndjson` cognitive RPC (`sync_state`, `redact`, `synapse_validate`, `sys_controls`). All 3 targets remain comfortably inside the `< 250 KB` budget.

## 2. `ferro-ui` v0.3.0 Adoption Notes & Upstream Gaps

Adopted in `plugger.lock.example` (strict Ferro v0.2.0 single-pass ordering):
- `genui.ferro` (required by `layout_tokens.ferro:225`)
- `sys_controls.ferro` (`WindowChrome`, `TitlebarStyle.Frameless`, `SafeAreaTokens.macos()`/`.windows()`/`.linux()`, `SystemTray`, `SystemTrayItem`)
- `sys_routing.ferro` (`SysEnvelope`, `sys_chrome_to_json`, `sys_safe_area_to_json`, `sys_tray_to_json`, `sys_envelope_to_json`)
- `layout_tokens.ferro`
- `bridge_contract.ferro`

Known upstream `ferro-ui` v0.3.0 gaps / bugs recorded from read-only audit (`#7`):
- **Avoid `containers/desktop_frames.ferro`** until `${ln}` interpolation bug at line 36 is fixed upstream (same pattern in `pro_layouts.ferro:54` and `workspace_grids.ferro:92,94,105`).
- **`SwiftUiIrRenderer`** does not yet emit `UiDocument.chrome`/`safe_area`, `SystemTray`, or `shell.modal`; FerroMemories emits `@ferro/sys-controls@1` envelopes via the new `sys_controls` NDJSON RPC op.
- **Summary-only `render_ir_json`** in `Slider`, `Checkbox`, `DiffViewer`, `EmptyState`, `SheetModal`, and `TextField` drops detail fields; hosts render native controls for full fidelity.
- **Missing primitives** (kept host-native): multi-series score breakdown bars, 3D spatial viewport, QR peer pairing panel, and ordered routing rule-chain reorder editor.

## 3. Phase Verification Gates

| Gate | Command / Artifact | Status | Measured Evidence |
| :--- | :--- | :---: | :--- |
| **Pure-Ferro Check** | `ferro check --json .` | **PASS** | `{"schema_version":1,"ok":true,"diagnostics":[]}` |
| **Pure-Ferro 5-Trap + Expanded Security TDD** | `ferro test .` | **PASS** | **`8/8` passed in `501 ms`** (`504.7 ms` wall) — includes `fm_07_expanded_redactor_and_excluded_paths` (Stripe, Slack, GCP, DB URIs, `.netrc`, `.aws/credentials`, `.kube/config`, `service-account*`) |
| **Core 3-Target Cross-Compile** | `ferro build --plugger plugger.lock --target <t>` | **PASS** | `macos-arm64` `133.5 KB` (`610.6 ms`), `linux-aarch64` `169.2 KB` (`654.1 ms`), `windows-x86_64` `163.3 KB` (`618.1 ms`) |
| **Live Core `stdio_ndjson` RPC** | `.build/ferro-memories-core --stdio` | **PASS** | Initial state strictly `0` atoms / `0` airlock / `0` episodes / `0` redactions; `sync_state`, `route_explain`, `redact` (`has_residual_secret: false`), `synapse_validate` (`E_RING_VIOLATION`, `E_ISOLATED_VAULT_EGRESS`, `vector_bytes_omitted: true`), `sys_controls` (`macos`/`windows`/`linux`), and **`69` `nav`/`theme` envelopes** all `audit_ok: true` |
| **Linux GTK4 / Wayland Host** | `py_compile`, `unittest discover`, `ferro_memories_gtk4.py`, `ferro_memories_cli.py help --json` | **PASS** | **`7/7` tests passed in `0.251 s`** (SQLite WAL + FTS5 14 tables, zero seeded data, incremental JSONL `< 50 ms`, real Git drift & `refs/ferro/memories`, `.ferro-memories.toml`/`.memoriesignore`, raw `.db` zero secret scan, `libsecret` fail-closed, 3D Cairo graph, 20-verb CLI == MCP) |
| **Windows WinUI 3 Host** | Strict XML parse (`ElementTree`) + C# static audit | **PASS (static)** | `FerroMemories.csproj` & `MainWindow.xaml` valid XML; `11/11` `.cs` files brace-balanced, zero stubs, matching `14`-table SQLite WAL schema, `Click`/`x:Name` bindings verified (native `dotnet build -r win-x64` runs on Windows CI) |
| **Plugin Manifests & Launcher** | `plugin/` JSON validation + `plugin/runtime/ferro-memories` | **PASS** | All `11` JSON manifests valid & in `0.1.0` version lockstep; Linux launcher falls back cleanly to `ferro_memories_cli.py` |

## 4. 5-Trap Adversarial Red-Team TDD Summary

| Invariant | Target | Pure-Ferro Result | Linux Python Host Result |
| :--- | :---: | :---: | :---: |
| **Trap 1 — Transcript Soup** | 4 failed retries + 400 stdout lines + 1 fix -> top-1 `FixPlaybook` | **PASS** (`fm_01`) | **PASS** (`test_trap1_and_incremental_jsonl_watcher`, `< 50 ms` cursor) |
| **Trap 2 — Zombie / Stale Facts** | Modified/deleted cited file -> `drifted(1)` / `orphaned`; supersede ranks `#1` | **PASS** (`fm_02`) | **PASS** (`test_trap2_git_freshness_and_supersede`, real temp Git repo) |
| **Trap 3 — Hybrid Code + Semantic** | Exact token + conceptual paraphrase both hit `#1` fast | **PASS** (`fm_03`, `< 10 ms`) | **PASS** (`test_trap3_and_trap4...`, FTS5 BM25F + 128-d n-gram cosine) |
| **Trap 4 — Context-Window Tax** | Strict `--budget-tokens` whole-card packing, `0` truncated cards | **PASS** (`fm_04`) | **PASS** (`used_tokens <= 160`, `truncated_cards == 0`) |
| **Trap 5 — Secret, Vault & Ring-0 Isolation** | Zero secret bytes, isolated vault isolation, `E_RING_VIOLATION`, `vector_bytes_omitted: true` | **PASS** (`fm_05`, `fm_07`) | **PASS** (`test_trap5...`, raw `.db` byte scan) |
| **Trust Plasticity & Rulebook `graduate`** | Trust hierarchy, pinning, canonical `.rules/` YAML frontmatter | **PASS** (`fm_06`) | **PASS** (`graduate` verb wired in CLI/MCP) |

## 5. Operationalization, Signing, Notarization & Release Gate (`2026-12-30`)

| Artifact / Gate | Status | Measured Evidence |
| :--- | :---: | :--- |
| `dist/FerroMemories-0.1.0-arm64.dmg` | **NOTARIZED & SIGNED** | **`3.8 MB`**, `Developer ID Application: RYAN MATTHEW HELMS (VARU69VXYA)`, contains Xcode-notarized & stapled `FerroMemories.app` (`spctl --assess`: `accepted`, `source=Notarized Developer ID`; `xcrun stapler validate`: worked). SHA-256 in `dist/SHA256SUMS.txt` (`59548e8a...`). Script: [package-dmg.sh](../scripts/package-dmg.sh) |
| Release Checksums (`dist/SHA256SUMS.txt`) | **VERIFIED** | DMG `59548e8a...`, macOS core `5e22305d...`, Linux aarch64 core `3f2d0733...`, Windows x86_64 core `e579f6f5...`, macOS CLI/MCP `0b8c2ed3...` |
| Shared-DR Keychain Access (App + CLI) | **PASS (0 Prompts)** | Both `ai.helms.ferromemories` and `ai.helms.ferromemories.cli` share Developer ID team `VARU69VXYA` DR; `hasSecret()` uses `kSecReturnAttributes` only; `XCTest` auto-guards to in-memory; notarized app matches existing DR |
| `scripts/verify-crossplatform-ci.sh` | **PASS (6/6)** | `11` plugin JSONs (`5/5` at `0.1.0`), `help --llms` `1092 B`, `help --json` `schema_version=1`, MCP `20` tools, Swift **`34/34`**, Linux **`7/7`**, Windows XML/C# valid (`2` XML, `11` `.cs`), cross-target builds `169K` / `163K` |
| `claude plugin validate --strict plugin` & `agy plugin validate plugin` | **PASS** | Claude directory checks: **0 issues** (`plugin/assets/icon.png` + expanded `plugin/README.md`); Antigravity: `0` tool-length or logo warnings; `forge_audit` `ok: true` |
| `ferro-ui` `HEAD` (`53eeb7d`, PR #68) Compatibility | **PASS** | `ferro check --json .` `ok: true`, `ferro test .` **`8/8`**, 3-target builds `133K` / `169K` / `163K` |
| Local Install & Harnesses | **LIVE** | Notarized `/Applications/FerroMemories.app` (`0.0%` CPU) + atomically installed `~/.local/bin/ferro-memories`; Antigravity, Claude Code, Codex CLI wired with `.ferro-backup-*.bak`; MCP stdio `20` tools OK |
| LaunchAgent `ai.helms.ferromemories.watch` | **RUNNING** | `0.0%` idle CPU, `0` `<SYSTEM_MESSAGE>` wrapper atoms |
| 2-Node Git Synapse Roundtrip | **PASS** | `push` (1 envelope, `vector_bytes_omitted: true`) -> `pull` (1 envelope verified) + Ring-0 blocked (`E_RING_VIOLATION`) |
| Centralized CI & Marketplace Vendoring | **READY** | Thin caller `.github/workflows/ferro.yml` -> `Helms-AI/ferro-workflows/.github/workflows/ferro-ci-plugin.yml@v1.0.3` (`workflow-policy-guard`: `ok: true`) -> `Helms-AI/ferro-marketplace` (`ferro-memories@ferro`) |
