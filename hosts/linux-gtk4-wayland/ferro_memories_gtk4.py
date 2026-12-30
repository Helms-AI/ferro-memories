#!/usr/bin/env python3
"""FerroMemories Linux GTK4 / Wayland native desktop host.

Full 8-screen `Gtk.Application` UI backed by real `SQLiteBrainStore` (zero seeded/fake data),
`@ferro/theme@1` 6-theme CSS hot-swapping, Cairo 3D Knowledge Graph, live routing rule CRUD,
Airlock approve/drop, StatusNotifierItem tray HUD, and optional `ferro-memories-core` stdio sync.
"""
from __future__ import annotations

import json
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Optional

from graph_3d_cairo import Graph3DScene, TOPOLOGIES
from inotify_watcher import discover_harness_sessions, install_systemd_user_unit, sync_all_sessions
from libsecret_store import LibsecretStore
from router_and_synapse import EmbedderTierOption, detect_linux_embedders
from sqlite_brain_store import (
    AirlockMode,
    AtomKind,
    ContextLens,
    MemoryRouter,
    RouteRule,
    SQLiteBrainStore,
    TrustRing,
    VERSION,
)
from tray_sni_dbus import StatusNotifierHost, build_status_notifier_menu

TARGET_TRIPLE: str = "linux-aarch64"


@dataclass(frozen=True)
class FerroThemeTokens:
    id: str
    name: str
    is_dark: bool
    bg_canvas: str
    bg_surface: str
    bg_elevated: str
    border_subtle: str
    border_strong: str
    text_primary: str
    text_secondary: str
    text_muted: str
    accent: str
    accent_fg: str
    success: str
    warning: str
    danger: str

    def to_gtk4_css(self) -> str:
        return "\n".join(
            [
                f"/* FerroMemories @ferro/theme@1: {self.id} ({self.name}) */",
                f"@define-color ferro_bg_canvas {self.bg_canvas};",
                f"@define-color ferro_bg_surface {self.bg_surface};",
                f"@define-color ferro_bg_elevated {self.bg_elevated};",
                f"@define-color ferro_border_subtle {self.border_subtle};",
                f"@define-color ferro_border_strong {self.border_strong};",
                f"@define-color ferro_text_primary {self.text_primary};",
                f"@define-color ferro_text_secondary {self.text_secondary};",
                f"@define-color ferro_text_muted {self.text_muted};",
                f"@define-color ferro_accent {self.accent};",
                f"@define-color ferro_accent_fg {self.accent_fg};",
                f"@define-color ferro_success {self.success};",
                f"@define-color ferro_warning {self.warning};",
                f"@define-color ferro_danger {self.danger};",
                "window, .ferro-canvas { background-color: @ferro_bg_canvas; color: @ferro_text_primary; }",
                ".ferro-bar { background-color: @ferro_bg_surface; border-bottom: 1px solid @ferro_border_subtle; padding: 6px 14px; }",
                ".ferro-card { background-color: @ferro_bg_surface; border: 1px solid @ferro_border_subtle; border-radius: 6px; padding: 12px; }",
                ".ferro-cta { background-color: @ferro_accent; color: @ferro_accent_fg; border-radius: 4px; padding: 6px 12px; }",
                ".ferro-muted { color: @ferro_text_muted; }",
            ]
        )


FERRO_THEMES: tuple[FerroThemeTokens, ...] = (
    FerroThemeTokens("ferro", "Ferro", True, "#0b0d12", "#131720", "#1c212e", "#272e3f", "#3e4860", "#f1f5f9", "#a1adbf", "#7c879b", "#dc2626", "#ffffff", "#34d399", "#fbbf24", "#f87171"),
    FerroThemeTokens("ferro-light", "Ferro Light", False, "#f8fafc", "#ffffff", "#f1f5f9", "#e2e8f0", "#94a3b8", "#0f172a", "#475569", "#64748b", "#b91c1c", "#ffffff", "#15803d", "#b45309", "#b91c1c"),
    FerroThemeTokens("obsidian", "Obsidian", True, "#0b0f17", "#121826", "#1b2436", "#243047", "#3b4c6e", "#e6edf3", "#9fb0c8", "#7c8ea8", "#38bdf8", "#08121f", "#34d399", "#fbbf24", "#f87171"),
    FerroThemeTokens("paper", "Paper", False, "#f8fafc", "#ffffff", "#f1f5f9", "#e2e8f0", "#94a3b8", "#0f172a", "#475569", "#64748b", "#1d4ed8", "#ffffff", "#15803d", "#b45309", "#b91c1c"),
    FerroThemeTokens("helms", "Helms", True, "#090d16", "#111827", "#1c2538", "#263248", "#3f5273", "#f1f5f9", "#a5b4cf", "#7b8ba6", "#60a5fa", "#07101f", "#22c55e", "#f59e0b", "#ef4444"),
    FerroThemeTokens("high-contrast", "High Contrast", True, "#000000", "#0a0a0a", "#161616", "#767676", "#ffffff", "#ffffff", "#e5e5e5", "#cccccc", "#ffd400", "#000000", "#4ade80", "#fde047", "#ff6b6b"),
)

FERRO_SCREENS: tuple[tuple[str, str], ...] = (
    ("brain_overview", "Overview"),
    ("knowledge_graph", "Graph"),
    ("search_debugger", "Search"),
    ("brain_activity_sleep", "Activity & Sleep"),
    ("synapse_mesh", "Synapse"),
    ("vaults_routing", "Vaults"),
    ("harness_embedder", "Harnesses"),
    ("settings_cli_mcp", "Settings"),
)


@dataclass(frozen=True)
class CoreRenderEnvelope:
    kind: str
    version: str
    screen: str
    theme: str
    lens: str
    atoms_count: int
    airlock_pending: int
    audit_ok: bool


def resolve_theme(theme_id: str) -> FerroThemeTokens:
    for t in FERRO_THEMES:
        if t.id == theme_id:
            return t
    return FERRO_THEMES[0]


class FerroCoreStdioBridge:
    """Typed stdio_ndjson bridge to `ferro-memories-core`."""

    def __init__(self, core_binary: Path) -> None:
        self._core_binary = core_binary
        self._proc: Optional[subprocess.Popen[str]] = None

    def start(self) -> None:
        self._proc = subprocess.Popen(
            [str(self._core_binary), "--stdio"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
        )

    def send(self, command: dict[str, object]) -> Optional[CoreRenderEnvelope]:
        if self._proc is None or self._proc.stdin is None or self._proc.stdout is None:
            return None
        self._proc.stdin.write(json.dumps(command) + "\n")
        self._proc.stdin.flush()
        line = self._proc.stdout.readline().strip()
        if not line:
            return None
        obj = json.loads(line)
        return CoreRenderEnvelope(
            kind=str(obj.get("kind", "")),
            version=str(obj.get("version", VERSION)),
            screen=str(obj.get("screen", "brain_overview")),
            theme=str(obj.get("theme", "ferro")),
            lens=str(obj.get("lens", "auto")),
            atoms_count=int(obj.get("atoms_count", 0)),
            airlock_pending=int(obj.get("airlock_pending", 0)),
            audit_ok=bool(obj.get("audit_ok", False)),
        )

    def sync_store_counts(self, store: SQLiteBrainStore, active_lens: str) -> Optional[CoreRenderEnvelope]:
        c = store.counts()
        return self.send(
            {
                "op": "sync_state",
                "atoms_count": c["atoms_count"],
                "airlock_pending": c["airlock_pending"],
                "episodes_count": c["episodes_count"],
                "redactions_applied": c["redactions_applied"],
                "active_lens": active_lens,
            }
        )

    def close(self) -> None:
        if self._proc is not None:
            self._proc.terminate()
            self._proc = None


def launch_gtk4_app(db_path: Optional[Path] = None, core_binary: Optional[Path] = None) -> int:
    """Runs the real 8-screen GTK4/Wayland desktop window (zero mock data)."""
    import gi  # type: ignore[import-not-found]
    gi.require_version("Gtk", "4.0")
    from gi.repository import Gdk, Gtk  # type: ignore[import-not-found]

    store = SQLiteBrainStore(db_path)
    bridge = FerroCoreStdioBridge(core_binary) if core_binary and core_binary.exists() else None
    if bridge is not None:
        bridge.start()
    graph_scene = Graph3DScene()
    tray = StatusNotifierHost()
    state: dict[str, str] = {"screen": "brain_overview", "theme": "ferro", "lens": ContextLens.AUTO.value}

    class FerroMemoriesWindow(Gtk.ApplicationWindow):
        def __init__(self, app: Gtk.Application) -> None:
            super().__init__(application=app, title="FerroMemories")
            self.set_default_size(1200, 760)
            self._css = Gtk.CssProvider()
            display = Gdk.Display.get_default()
            if display is not None:
                Gtk.StyleContext.add_provider_for_display(display, self._css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

            self._root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
            self.set_child(self._root)

            # Bar 1: Top navigation bar
            self._topbar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
            self._topbar.add_css_class("ferro-bar")
            brand = Gtk.Label(label="FerroMemories")
            brand.add_css_class("heading")
            self._topbar.append(brand)
            for sid, label in FERRO_SCREENS:
                btn = Gtk.Button(label=label)
                btn.connect("clicked", self._on_nav, sid)
                self._topbar.append(btn)
            self._status_lbl = Gtk.Label(label="Brain Ready")
            self._status_lbl.set_hexpand(True)
            self._status_lbl.set_halign(Gtk.Align.END)
            self._topbar.append(self._status_lbl)
            self._root.append(self._topbar)

            # Bar 2: Lens & primary CTA (chrome ceiling <= 2 bars)
            self._ctxbar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
            self._ctxbar.add_css_class("ferro-bar")
            self._lens_lbl = Gtk.Label(label=f"Lens: {state['lens']}")
            self._ctxbar.append(self._lens_lbl)
            sleep_btn = Gtk.Button(label="Run REM Sleep")
            sleep_btn.add_css_class("ferro-cta")
            sleep_btn.connect("clicked", self._on_run_sleep)
            sleep_btn.set_hexpand(True)
            sleep_btn.set_halign(Gtk.Align.END)
            self._ctxbar.append(sleep_btn)
            self._root.append(self._ctxbar)

            self._scroll = Gtk.ScrolledWindow()
            self._scroll.set_vexpand(True)
            self._content = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
            self._content.set_margin_top(16)
            self._content.set_margin_bottom(16)
            self._content.set_margin_start(20)
            self._content.set_margin_end(20)
            self._scroll.set_child(self._content)
            self._root.append(self._scroll)

            self._apply_theme(state["theme"])
            self._render()

        def _apply_theme(self, theme_id: str) -> None:
            t = resolve_theme(theme_id)
            state["theme"] = t.id
            graph_scene.is_dark = t.is_dark
            self._css.load_from_data(t.to_gtk4_css().encode("utf-8"))

        def _clear_content(self) -> None:
            child = self._content.get_first_child()
            while child is not None:
                nxt = child.get_next_sibling()
                self._content.remove(child)
                child = nxt

        def _card(self, title: str, body: str) -> Gtk.Box:
            box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
            box.add_css_class("ferro-card")
            t_lbl = Gtk.Label(label=title, xalign=0.0)
            t_lbl.add_css_class("heading")
            b_lbl = Gtk.Label(label=body, xalign=0.0, wrap=True)
            b_lbl.add_css_class("ferro-muted")
            box.append(t_lbl)
            box.append(b_lbl)
            return box

        def _on_nav(self, _btn: Gtk.Button, screen_id: str) -> None:
            state["screen"] = screen_id
            if bridge is not None:
                bridge.send({"op": "nav", "screen": screen_id})
            self._render()

        def _on_run_sleep(self, _btn: Gtk.Button) -> None:
            store.run_rem_sleep()
            self._render()

        def _render(self) -> None:
            self._clear_content()
            counts = store.counts()
            tray.set_state(ContextLens(state["lens"]), counts["airlock_pending"], counts["atoms_count"])
            self._status_lbl.set_text("Brain Empty" if counts["atoms_count"] == 0 else f"{counts['atoms_count']} atoms")
            if bridge is not None:
                bridge.sync_store_counts(store, state["lens"])
            sc = state["screen"]

            if sc == "brain_overview":
                self._content.append(
                    self._card(
                        "Brain Overview",
                        f"Atoms: {counts['atoms_count']}  |  Episodes: {counts['episodes_count']}  |  Airlock Pending: {counts['airlock_pending']}  |  Redactions Applied: {counts['redactions_applied']}",
                    )
                )
                atoms = store.list_atoms()[:20]
                if not atoms:
                    self._content.append(
                        self._card("No memories recorded yet", "Run `ferro-memories sync` or click Run REM Sleep after capturing harness sessions.")
                    )
                for a in atoms:
                    self._content.append(self._card(f"{a.kind.value}: {a.title}", f"{a.summary}\nVault: {a.vault_id} · Ring {int(a.ring)} · {a.freshness_label}"))

            elif sc == "knowledge_graph":
                topo_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
                for topo in TOPOLOGIES:
                    b = Gtk.Button(label=topo)
                    b.connect("clicked", lambda _w, tp=topo: (graph_scene.set_topology(tp), area.queue_draw()))
                    topo_row.append(b)
                self._content.append(topo_row)
                area = Gtk.DrawingArea()
                area.set_content_height(460)
                atoms = store.list_atoms()
                edges = store.list_edges()
                area.set_draw_func(lambda _a, ctx, w, h: graph_scene.render_cairo(ctx, atoms, edges, float(w), float(h)))
                self._content.append(area)

            elif sc == "search_debugger":
                entry = Gtk.Entry(placeholder_text="Search memories…")
                results_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)

                def _run_search(_w: object) -> None:
                    c = results_box.get_first_child()
                    while c is not None:
                        nx = c.get_next_sibling()
                        results_box.remove(c)
                        c = nx
                    resp = store.hybrid_search(entry.get_text(), lens=state["lens"], budget_tokens=600)
                    results_box.append(self._card("Search Telemetry", f"Used {resp.used_tokens} / {resp.budget_tokens} tok · {resp.latency_ms:.2f} ms · Truncated: {resp.truncated_cards}"))
                    if not resp.hits:
                        results_box.append(self._card("No matches", "Try a broader query or ingest sessions first."))
                    for h in resp.hits:
                        results_box.append(
                            self._card(
                                h.atom.title,
                                f"{h.atom.summary}\nBM25={h.scores.bm25:.2f} Vec={h.scores.vector:.2f} Graph={h.scores.graph:.2f} Fresh={h.scores.freshness:.2f} Trust={h.scores.trust:.2f}",
                            )
                        )

                search_btn = Gtk.Button(label="Run Hybrid Search")
                search_btn.connect("clicked", _run_search)
                entry.connect("activate", _run_search)
                row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
                entry.set_hexpand(True)
                row.append(entry)
                row.append(search_btn)
                self._content.append(row)
                self._content.append(results_box)

            elif sc == "brain_activity_sleep":
                sync_btn = Gtk.Button(label="Sync Harness Transcripts")
                sync_btn.connect("clicked", lambda _w: (sync_all_sessions(store), self._render()))
                self._content.append(sync_btn)
                events = store.list_ingest_events(limit=25)
                if not events:
                    self._content.append(self._card("No ingestion activity yet", "Discovered transcripts will be tracked with byte-offset cursors in SQLite."))
                for ev in events:
                    self._content.append(self._card(f"{ev.harness_id}: {Path(ev.source_path).name}", f"Lines: {ev.lines_read} · Fixes: {ev.fixes_promoted} · Noise stripped: {ev.noise_stripped} · {ev.latency_ms:.1f} ms"))

            elif sc == "synapse_mesh":
                items = store.list_airlock()
                if not items:
                    self._content.append(self._card("Airlock Empty", "Ring 0 is protected (E_RING_VIOLATION). Raw embedding vectors are never transmitted."))
                for item in items:
                    ahash = str(item["atom_hash"])
                    approved = bool(item["approved"])
                    card = self._card(f"{ahash[:18]}…", f"Status: {'Approved' if approved else 'Pending Review'}")
                    btn_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
                    app_b = Gtk.Button(label="Approve")
                    app_b.connect("clicked", lambda _w, h=ahash: (store.set_airlock_approved(h, True), self._render()))
                    drop_b = Gtk.Button(label="Drop")
                    drop_b.connect("clicked", lambda _w, h=ahash: (store.delete_airlock(h), self._render()))
                    btn_row.append(app_b)
                    btn_row.append(drop_b)
                    card.append(btn_row)
                    self._content.append(card)

            elif sc == "vaults_routing":
                rules = store.list_route_rules()
                self._content.append(self._card("Hard Security Floor", "On · Protected — .env*, *.pem, *.key, .netrc, .aws/credentials, .kube/config, Rulebook projections blocked."))
                add_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
                id_in = Gtk.Entry(placeholder_text="Rule id…")
                glob_in = Gtk.Entry(placeholder_text="Path glob…")
                vault_in = Gtk.Entry(placeholder_text="Vault id…")
                add_b = Gtk.Button(label="Add Rule")

                def _add_rule(_w: object) -> None:
                    rid = id_in.get_text().strip()
                    if not rid:
                        return
                    cur = store.list_route_rules()
                    cur.append(RouteRule(id=rid, path_glob=glob_in.get_text().strip(), vault_id=vault_in.get_text().strip() or "personal", ring=TrustRing.RING1_PERSONAL, airlock_mode=AirlockMode.DAILY_REVIEW))
                    store.save_route_rules(cur)
                    self._render()

                add_b.connect("clicked", _add_rule)
                for w in (id_in, glob_in, vault_in, add_b):
                    add_row.append(w)
                self._content.append(add_row)
                for idx, r in enumerate(rules):
                    rc = self._card(f"{idx + 1}. {r.id}", f"glob={r.path_glob or '*'} -> vault={r.vault_id} (Ring {int(r.ring)})")
                    del_b = Gtk.Button(label="Delete")
                    del_b.connect("clicked", lambda _w, rid=r.id: (store.save_route_rules([x for x in store.list_route_rules() if x.id != rid]), self._render()))
                    rc.append(del_b)
                    self._content.append(rc)

            elif sc == "harness_embedder":
                sessions = discover_harness_sessions()
                self._content.append(self._card("Detected Transcripts", f"{len(sessions)} JSONL session file(s) discovered locally."))
                for opt in detect_linux_embedders():
                    self._content.append(self._card(opt.display_name, f"Tier: {opt.tier} · Available: {opt.available} · Recommended: {opt.recommended}"))
                unit_b = Gtk.Button(label="Install systemd user watcher unit")
                unit_b.connect("clicked", lambda _w: install_systemd_user_unit())
                self._content.append(unit_b)

            else:  # settings_cli_mcp
                row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
                for t in FERRO_THEMES:
                    tb = Gtk.Button(label=t.name)
                    tb.connect("clicked", lambda _w, tid=t.id: (self._apply_theme(tid), self._render()))
                    row.append(tb)
                self._content.append(self._card("Theme (@ferro/theme@1)", f"Active: {state['theme']}"))
                self._content.append(row)
                self._content.append(self._card("libsecret Status", f"Available: {LibsecretStore().is_available()} (never falls back to plaintext)"))
                self._content.append(self._card("Database Path", str(store.db_path)))

    app = Gtk.Application(application_id="ai.helms.ferromemories")
    app.connect("activate", lambda a: FerroMemoriesWindow(a).present())
    try:
        return int(app.run(sys.argv))
    finally:
        if bridge is not None:
            bridge.close()
        store.close()


def self_check() -> dict[str, object]:
    router = MemoryRouter()
    env_trace = router.route_explain("/home/dev/repo/.env.production")
    netrc_trace = router.route_explain("/home/dev/.netrc")
    embedders: tuple[EmbedderTierOption, ...] = detect_linux_embedders()
    return {
        "schema_version": 1,
        "version": VERSION,
        "target": TARGET_TRIPLE,
        "themes": len(FERRO_THEMES),
        "screens": len(FERRO_SCREENS),
        "tray_items": len(build_status_notifier_menu(ContextLens.AUTO, 0, 0)),
        "env_blocked": env_trace.blocked,
        "netrc_blocked": netrc_trace.blocked,
        "embedders": len(embedders),
        "libsecret_available": LibsecretStore().is_available(),
    }


if __name__ == "__main__":
    if "--gui" in sys.argv:
        raise SystemExit(launch_gtk4_app())
    print(json.dumps(self_check()))
