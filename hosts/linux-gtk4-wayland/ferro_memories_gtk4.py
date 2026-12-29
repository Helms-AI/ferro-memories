#!/usr/bin/env python3
"""FerroMemories Linux GTK4 / Wayland parity host.

Connects to cross-compiled `ferro-memories-core` (`linux-aarch64`) over `stdio_ndjson`
and provides typed parity for:
- All 6 official `@ferro/theme@1` palettes + GTK4 CSS token export
- All 9 cognitive surfaces + StatusNotifierItem Brain HUD menu model
- Fail-closed 4-layer `MemoryRouter`, `libsecret`, and Ring 0-3 Synapse Airlock (`router_and_synapse.py`)
"""
from __future__ import annotations

import json
import subprocess
from dataclasses import dataclass
from pathlib import Path
from typing import Optional

from router_and_synapse import (
    ContextLens,
    EmbedderTierOption,
    MemoryRouter,
    detect_linux_embedders,
)

TARGET_TRIPLE: str = "linux-aarch64"
VERSION: str = "0.1.0"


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

FERRO_SCREENS: tuple[str, ...] = (
    "tray_hud",
    "brain_overview",
    "knowledge_graph",
    "search_debugger",
    "brain_activity_sleep",
    "synapse_mesh",
    "vaults_routing",
    "harness_embedder",
    "settings_cli_mcp",
)


@dataclass(frozen=True)
class CoreRenderEnvelope:
    kind: str
    version: str
    screen: str
    theme: str
    lens: str
    audit_ok: bool


@dataclass(frozen=True)
class TrayAction:
    action_id: str
    label: str
    checked: bool = False


def resolve_theme(theme_id: str) -> FerroThemeTokens:
    for t in FERRO_THEMES:
        if t.id == theme_id:
            return t
    return FERRO_THEMES[0]


def build_status_notifier_menu(active_lens: ContextLens, airlock_pending: int) -> tuple[TrayAction, ...]:
    return (
        TrayAction("open_app", "Open FerroMemories"),
        TrayAction("lens_auto", "Lens: Auto (Repo + Global)", active_lens == ContextLens.AUTO),
        TrayAction("lens_repo", "Lens: This Repo Only", active_lens == ContextLens.REPO_ONLY),
        TrayAction("lens_work", "Lens: All Work Vaults", active_lens == ContextLens.ALL_WORK),
        TrayAction("lens_isolated", "Lens: Isolated Vault", active_lens == ContextLens.ISOLATED),
        TrayAction("run_sleep", "Run REM Sleep Consolidation"),
        TrayAction("open_synapse", f"Synapse Airlock ({airlock_pending} awaiting review)"),
        TrayAction("open_search", "Hybrid Search & Debugger"),
        TrayAction("quit", "Quit FerroMemories"),
    )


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

    def send(self, command: dict[str, str]) -> Optional[CoreRenderEnvelope]:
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
            audit_ok=bool(obj.get("audit_ok", False)),
        )

    def close(self) -> None:
        if self._proc is not None:
            self._proc.terminate()
            self._proc = None


def self_check() -> dict[str, object]:
    router = MemoryRouter()
    env_trace = router.route_explain("/home/dev/repo/.env.production")
    embedders: tuple[EmbedderTierOption, ...] = detect_linux_embedders()
    return {
        "schema_version": 1,
        "version": VERSION,
        "target": TARGET_TRIPLE,
        "themes": len(FERRO_THEMES),
        "screens": len(FERRO_SCREENS),
        "env_blocked": env_trace.blocked,
        "embedders": len(embedders),
    }


if __name__ == "__main__":
    print(json.dumps(self_check()))
