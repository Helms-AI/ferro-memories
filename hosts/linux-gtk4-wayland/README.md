# FerroMemories — Linux GTK4 / Wayland Host (`0.2.0`)

Full-parity Linux desktop host, CLI, and stdio JSON-RPC 2.0 MCP server sharing the exact
macOS SQLite WAL + FTS5 schema (`~/.ferro-memories/brain.db`) and 5-Trap security invariants.

## Modules
- `sqlite_brain_store.py` — ACID SQLite WAL + FTS5 (`13` tables), zero seeded data, expanded `RedactorChain`, real Git freshness & `.ferro-memories.toml` / `.memoriesignore` routing, hybrid BM25F + n-gram vector + graph RRF search.
- `inotify_watcher.py` — Incremental byte-offset JSONL ingestion for Claude Code, Codex, Antigravity, OpenCode, and Cursor + systemd user unit installer (`~/.config/systemd/user/ferro-memories.service`).
- `libsecret_store.py` — `gi.repository.Secret` / `secret-tool` credential binding with fail-closed error (zero plaintext fallback).
- `synapse_transports.py` — Ring 0–3 Airlock (`E_RING_VIOLATION`), `refs/ferro/memories` Git plumbing transport, `agent-bus` relay, and encrypted folder/WebDAV transport.
- `graph_3d_cairo.py` — Cairo 3D perspective Knowledge Graph Explorer (`constellation`, `radial`, `layered`, `force_sphere`, BFS shortest path, label de-collision, dark & `ferro-light`).
- `tray_sni_dbus.py` — D-Bus `StatusNotifierItem` / AppIndicator Brain HUD model & registration.
- `ferro_memories_gtk4.py` — Full 8-screen `Gtk.Application` UI (`--gui` to launch; default prints headless `self_check()` JSON).
- `ferro_memories_cli.py` — 1:1 CLI == stdio JSON-RPC 2.0 MCP server (`20` verbs).

## Verify
```bash
python3 -m py_compile hosts/linux-gtk4-wayland/*.py hosts/linux-gtk4-wayland/tests/*.py
python3 -m unittest discover -s hosts/linux-gtk4-wayland/tests -v
python3 hosts/linux-gtk4-wayland/ferro_memories_gtk4.py
python3 hosts/linux-gtk4-wayland/ferro_memories_cli.py help --json
```
