#!/usr/bin/env python3
"""FerroMemories Linux — Cairo 3D Perspective Knowledge Graph Explorer.

Pure-Python 3D math engine (orbit, zoom, 4 topologies, live search filter, BFS shortest path,
label de-collision, dark & ferro-light palettes) with direct Cairo DrawingArea renderer.
"""
from __future__ import annotations

import math
from collections import deque
from dataclasses import dataclass
from typing import Optional

from sqlite_brain_store import GraphEdge, MemoryAtom

TOPOLOGIES: tuple[str, ...] = ("constellation", "radial", "layered", "force_sphere")


@dataclass(frozen=True)
class Vec3:
    x: float
    y: float
    z: float


@dataclass(frozen=True)
class ProjectedNode:
    atom_id: str
    title: str
    kind: str
    screen_x: float
    screen_y: float
    depth: float
    radius: float
    highlighted: bool
    on_path: bool


@dataclass(frozen=True)
class LabelBox:
    x1: float
    y1: float
    x2: float
    y2: float

    def overlaps(self, other: "LabelBox") -> bool:
        return not (self.x2 < other.x1 or self.x1 > other.x2 or self.y2 < other.y1 or self.y1 > other.y2)


def _hex_rgb(hex_color: str) -> tuple[float, float, float]:
    h = hex_color.lstrip("#")
    return (int(h[0:2], 16) / 255.0, int(h[2:4], 16) / 255.0, int(h[4:6], 16) / 255.0)


def compute_layout(atoms: list[MemoryAtom], topology: str = "constellation") -> dict[str, Vec3]:
    n = len(atoms)
    if n == 0:
        return {}
    pos: dict[str, Vec3] = {}
    if topology == "radial":
        for i, a in enumerate(atoms):
            ring_r = 0.8 + float(int(a.ring)) * 0.9
            angle = (2.0 * math.pi * i) / max(1, n)
            pos[a.id] = Vec3(ring_r * math.cos(angle), (float(i % 3) - 1.0) * 0.45, ring_r * math.sin(angle))
    elif topology == "layered":
        for i, a in enumerate(atoms):
            layer_y = (float(int(a.ring)) - 1.5) * 1.1
            angle = (2.0 * math.pi * i) / max(1, n)
            r = 1.6
            pos[a.id] = Vec3(r * math.cos(angle), layer_y, r * math.sin(angle))
    elif topology == "force_sphere":
        golden = math.pi * (3.0 - math.sqrt(5.0))
        for i, a in enumerate(atoms):
            y = 1.0 - (i / float(max(1, n - 1))) * 2.0 if n > 1 else 0.0
            radius = math.sqrt(max(0.0, 1.0 - y * y))
            theta = golden * i
            pos[a.id] = Vec3(math.cos(theta) * radius * 2.1, y * 2.1, math.sin(theta) * radius * 2.1)
    else:  # constellation
        for i, a in enumerate(atoms):
            angle = (2.0 * math.pi * i) / max(1, n)
            r = 1.1 + (i % 4) * 0.55
            pos[a.id] = Vec3(r * math.cos(angle), math.sin(angle * 2.0) * 0.9, r * math.sin(angle))
    return pos


def bfs_shortest_path(edges: list[GraphEdge], start_id: str, goal_id: str) -> list[str]:
    if start_id == goal_id:
        return [start_id]
    adj: dict[str, list[str]] = {}
    for e in edges:
        adj.setdefault(e.from_id, []).append(e.to_id)
        adj.setdefault(e.to_id, []).append(e.from_id)
    queue: deque[list[str]] = deque([[start_id]])
    visited: set[str] = {start_id}
    while queue:
        path = queue.popleft()
        cur = path[-1]
        for nxt in adj.get(cur, ()):
            if nxt == goal_id:
                return [*path, nxt]
            if nxt not in visited:
                visited.add(nxt)
                queue.append([*path, nxt])
    return []


class Graph3DScene:
    """Interactive 3D Knowledge Graph viewport controller with Cairo rendering."""

    def __init__(self) -> None:
        self.yaw: float = 0.4
        self.pitch: float = 0.25
        self.zoom: float = 1.0
        self.topology: str = "constellation"
        self.search_query: str = ""
        self.selected_id: Optional[str] = None
        self.path_target_id: Optional[str] = None
        self.is_dark: bool = True

    def orbit(self, dx: float, dy: float) -> None:
        self.yaw += dx * 0.01
        self.pitch = max(-1.35, min(1.35, self.pitch + dy * 0.01))

    def set_zoom(self, factor: float) -> None:
        self.zoom = max(0.35, min(3.5, factor))

    def set_topology(self, topology: str) -> None:
        if topology in TOPOLOGIES:
            self.topology = topology

    def project(
        self,
        atoms: list[MemoryAtom],
        edges: list[GraphEdge],
        width: float,
        height: float,
    ) -> tuple[list[ProjectedNode], list[tuple[ProjectedNode, ProjectedNode, str, bool]]]:
        coords = compute_layout(atoms, self.topology)
        q = self.search_query.strip().lower()
        path_nodes: set[str] = set()
        if self.selected_id and self.path_target_id:
            path_nodes.update(bfs_shortest_path(edges, self.selected_id, self.path_target_id))

        cy, sy = math.cos(self.yaw), math.sin(self.yaw)
        cp, sp = math.cos(self.pitch), math.sin(self.pitch)
        focal = min(width, height) * 0.45 * self.zoom
        cx, cy_mid = width * 0.5, height * 0.5

        projected: dict[str, ProjectedNode] = {}
        nodes_out: list[ProjectedNode] = []
        for a in atoms:
            v = coords[a.id]
            rx = v.x * cy - v.z * sy
            rz = v.x * sy + v.z * cy
            ry = v.y * cp - rz * sp
            rz2 = v.y * sp + rz * cp
            depth = rz2 + 5.2
            scale = focal / max(0.6, depth)
            sx = cx + rx * scale
            sy_pos = cy_mid - ry * scale
            hl = (not q) or (q in a.title.lower() or q in a.summary.lower() or q in a.error_sig.lower())
            node = ProjectedNode(
                atom_id=a.id,
                title=a.title,
                kind=a.kind.value,
                screen_x=sx,
                screen_y=sy_pos,
                depth=depth,
                radius=max(4.0, min(16.0, (5.5 + a.synaptic_weight * 6.0) * (scale / 100.0))),
                highlighted=hl,
                on_path=a.id in path_nodes,
            )
            projected[a.id] = node
            nodes_out.append(node)

        nodes_out.sort(key=lambda n: n.depth, reverse=True)
        edges_out: list[tuple[ProjectedNode, ProjectedNode, str, bool]] = []
        for e in edges:
            nf = projected.get(e.from_id)
            nt = projected.get(e.to_id)
            if nf is not None and nt is not None:
                edges_out.append((nf, nt, e.relation, e.from_id in path_nodes and e.to_id in path_nodes))
        return nodes_out, edges_out

    def visible_labels(self, nodes: list[ProjectedNode]) -> list[ProjectedNode]:
        """De-collides screen-space node labels greedily by nearest depth."""
        placed: list[LabelBox] = []
        kept: list[ProjectedNode] = []
        for n in sorted(nodes, key=lambda item: (not item.on_path, not item.highlighted, item.depth)):
            w = min(180.0, max(44.0, len(n.title) * 6.2))
            box = LabelBox(n.screen_x + n.radius + 4, n.screen_y - 8, n.screen_x + n.radius + 4 + w, n.screen_y + 10)
            if not any(box.overlaps(existing) for existing in placed):
                placed.append(box)
                kept.append(n)
        return kept

    def render_cairo(
        self,
        ctx: object,
        atoms: list[MemoryAtom],
        edges: list[GraphEdge],
        width: float,
        height: float,
    ) -> None:
        """Draws the 3D knowledge graph onto a Cairo context (`gi.repository.cairo`)."""
        bg = _hex_rgb("#0b0d12" if self.is_dark else "#f8fafc")
        edge_col = _hex_rgb("#334155" if self.is_dark else "#cbd5e1")
        accent = _hex_rgb("#dc2626" if self.is_dark else "#b91c1c")
        text_col = _hex_rgb("#f1f5f9" if self.is_dark else "#0f172a")
        node_col = _hex_rgb("#60a5fa" if self.is_dark else "#1d4ed8")

        ctx.set_source_rgb(*bg)  # type: ignore[attr-defined]
        ctx.rectangle(0, 0, width, height)  # type: ignore[attr-defined]
        ctx.fill()  # type: ignore[attr-defined]

        nodes, p_edges = self.project(atoms, edges, width, height)
        for nf, nt, _rel, on_path in p_edges:
            ctx.set_line_width(2.2 if on_path else 1.0)  # type: ignore[attr-defined]
            ctx.set_source_rgb(*(accent if on_path else edge_col))  # type: ignore[attr-defined]
            ctx.move_to(nf.screen_x, nf.screen_y)  # type: ignore[attr-defined]
            ctx.line_to(nt.screen_x, nt.screen_y)  # type: ignore[attr-defined]
            ctx.stroke()  # type: ignore[attr-defined]

        for n in nodes:
            alpha = 1.0 if n.highlighted or n.on_path else 0.25
            col = accent if (n.on_path or n.atom_id == self.selected_id) else node_col
            ctx.set_source_rgba(col[0], col[1], col[2], alpha)  # type: ignore[attr-defined]
            ctx.arc(n.screen_x, n.screen_y, n.radius, 0, 2.0 * math.pi)  # type: ignore[attr-defined]
            ctx.fill()  # type: ignore[attr-defined]

        ctx.set_font_size(11.0)  # type: ignore[attr-defined]
        for n in self.visible_labels(nodes):
            ctx.set_source_rgba(text_col[0], text_col[1], text_col[2], 0.92 if n.highlighted else 0.35)  # type: ignore[attr-defined]
            ctx.move_to(n.screen_x + n.radius + 5, n.screen_y + 4)  # type: ignore[attr-defined]
            ctx.show_text(n.title[:28])  # type: ignore[attr-defined]
