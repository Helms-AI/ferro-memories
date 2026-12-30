#!/usr/bin/env python3
"""FerroMemories Linux — D-Bus `StatusNotifierItem` / AppIndicator Tray Brain HUD."""
from __future__ import annotations

from dataclasses import dataclass
from typing import Optional

from sqlite_brain_store import ContextLens

SNI_BUS_NAME: str = "org.kde.StatusNotifierItem-ferro-memories"
SNI_OBJECT_PATH: str = "/StatusNotifierItem"
SNI_INTERFACE: str = "org.kde.StatusNotifierItem"


class DbusUnavailableError(RuntimeError):
    """Raised when GDBus / Gio session bus is unavailable."""


@dataclass(frozen=True)
class TrayAction:
    action_id: str
    label: str
    checked: bool = False
    enabled: bool = True


def build_status_notifier_menu(
    active_lens: ContextLens,
    airlock_pending: int,
    atoms_count: int = 0,
) -> tuple[TrayAction, ...]:
    airlock_label = (
        f"Synapse Airlock ({airlock_pending} awaiting review)"
        if airlock_pending > 0
        else "Synapse Airlock (clean)"
    )
    return (
        TrayAction("open_app", f"Open FerroMemories ({atoms_count} atoms)"),
        TrayAction("lens_auto", "Lens: Auto (Repo + Global)", active_lens == ContextLens.AUTO),
        TrayAction("lens_repo", "Lens: This Repo Only", active_lens == ContextLens.REPO_ONLY),
        TrayAction("lens_work", "Lens: All Work Vaults", active_lens == ContextLens.ALL_WORK),
        TrayAction("lens_isolated", "Lens: Isolated Vault", active_lens == ContextLens.ISOLATED),
        TrayAction("run_sleep", "Run REM Sleep Consolidation"),
        TrayAction("open_synapse", airlock_label),
        TrayAction("open_search", "Hybrid Search & Debugger"),
        TrayAction("quit", "Quit FerroMemories"),
    )


class StatusNotifierHost:
    """Registers the FerroMemories Brain HUD on D-Bus `org.kde.StatusNotifierWatcher`."""

    def __init__(self, icon_name: str = "ferro-memories-idle") -> None:
        self.icon_name = icon_name
        self.active_lens: ContextLens = ContextLens.AUTO
        self.airlock_pending: int = 0
        self.atoms_count: int = 0
        self._registered_id: Optional[int] = None

    def set_state(self, active_lens: ContextLens, airlock_pending: int, atoms_count: int) -> None:
        self.active_lens = active_lens
        self.airlock_pending = airlock_pending
        self.atoms_count = atoms_count
        self.icon_name = "ferro-memories-active" if airlock_pending > 0 else "ferro-memories-idle"

    def menu_items(self) -> tuple[TrayAction, ...]:
        return build_status_notifier_menu(self.active_lens, self.airlock_pending, self.atoms_count)

    def register_dbus(self) -> str:
        try:
            from gi.repository import Gio  # type: ignore[import-not-found]
        except Exception as exc:
            raise DbusUnavailableError("PyGObject Gio is unavailable; cannot register StatusNotifierItem") from exc

        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        bus.call_sync(
            "org.kde.StatusNotifierWatcher",
            "/StatusNotifierWatcher",
            "org.kde.StatusNotifierWatcher",
            "RegisterStatusNotifierItem",
            None,
            None,
            Gio.DBusCallFlags.NONE,
            -1,
            None,
        )
        return SNI_BUS_NAME
