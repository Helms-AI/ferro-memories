# FerroMemories — Windows WinUI 3 Host (`0.2.0`)

Full-parity Windows desktop host, CLI, and stdio JSON-RPC 2.0 MCP server sharing the exact
macOS/Linux SQLite WAL + FTS5 schema (`~/.ferro-memories/brain.db`) and 5-Trap security invariants.

## Modules
- `SQLiteBrainStore.cs` — `Microsoft.Data.Sqlite` WAL + FTS5 (`13` tables), zero seeded data, expanded `RedactorChain`, hybrid BM25F + n-gram vector + graph RRF search.
- `Win32CredentialStore.cs` — Windows Credential Manager (`CredReadW`/`CredWriteW`/`CredDeleteW`) + DPAPI (`ProtectedData`), zero plaintext disk fallback.
- `FileSystemWatcherService.cs` — Incremental byte-offset JSONL ingestion for Claude Code, Codex, Antigravity, OpenCode, and Cursor.
- `GitAndTomlPolicy.cs` — Real `git` freshness/`CODEOWNERS` + `.ferro-memories.toml`/`.memoriesignore` glob router.
- `SynapseTransports.cs` — Ring 0–3 Airlock (`E_RING_VIOLATION`), AES-256-GCM/HMAC framing, `refs/ferro/memories` Git plumbing, `agent-bus`, and encrypted folder transports.
- `KnowledgeGraph3DCanvas.cs` — 3D perspective XAML `Canvas` Knowledge Graph (4 topologies, orbit, zoom, search, BFS path tracer).
- `TrayBrainHudHost.cs` — `Shell_NotifyIconW` Win32 system-tray HUD + Lens switcher.
- `MainWindow.xaml` / `MainWindow.xaml.cs` — Full 8-screen WinUI 3 desktop UI with 6 `@ferro/theme@1` themes, empty states, live rule CRUD, and Airlock review.
- `FerroMemoriesCli.cs` — 1:1 CLI == stdio JSON-RPC 2.0 MCP server (`20` verbs).

## Build Note
Native WinUI 3 / Windows App SDK compilation requires a Windows x64 host with `.NET 8 SDK` (`dotnet build hosts/windows-winui3/FerroMemories.csproj -c Release -r win-x64`). On macOS/Linux development hosts, XML validity (`FerroMemories.csproj`, `MainWindow.xaml`) and C# structural checks are verified statically; full compilation runs in Windows CI.
