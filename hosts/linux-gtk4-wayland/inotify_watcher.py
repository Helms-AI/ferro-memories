#!/usr/bin/env python3
"""FerroMemories Linux — Incremental Byte-Offset JSONL Watcher & systemd User Unit Installer.

Supports Claude Code, Codex CLI, Antigravity, OpenCode, and Cursor session transcripts.
Stores cursors in SQLite `jsonl_cursors` and writes real `IngestEvent` rows into `ingest_events`.
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import sys
import threading
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, Optional

from sqlite_brain_store import (
    AtomKind,
    EpisodicTurn,
    IngestEvent,
    MemoryAtom,
    RedactorChain,
    SQLiteBrainStore,
    TrustRing,
    TrustTier,
    is_hard_excluded_path,
)


@dataclass(frozen=True)
class HarnessTranscriptSource:
    harness_id: str
    path: Path
    repo_slug: str = ""


_PATH_HINT_RE = re.compile(r"([A-Za-z0-9_.\-]+(?:/[A-Za-z0-9_.\-]+)+\.(?:ferro|py|swift|cs|ts|tsx|js|rs|go|md|toml|json|xaml|lock))")
_ERR_SIG_RE = re.compile(r"\b(E_[A-Z0-9_]+|G\d{3}|ERR_[A-Z0-9_]+|error\[E\d+\]|TypeError|ValueError|AssertionError|exit code [1-9]\d*)\b")


def discover_harness_sessions(home: Optional[Path] = None) -> list[HarnessTranscriptSource]:
    h = home or Path.home()
    sources: list[HarnessTranscriptSource] = []
    specs: tuple[tuple[str, str], ...] = (
        ("claude", ".claude/projects/**/*.jsonl"),
        ("codex", ".codex/sessions/**/*.jsonl"),
        ("antigravity", ".gemini/antigravity/brain/*/.system_generated/logs/transcript.jsonl"),
        ("opencode", ".opencode/**/*.jsonl"),
        ("opencode", ".local/share/opencode/**/*.jsonl"),
        ("cursor", ".cursor/projects/**/*.jsonl"),
        ("cursor", ".config/Cursor/User/workspaceStorage/**/*.jsonl"),
    )
    for harness_id, pattern in specs:
        for p in sorted(h.glob(pattern)):
            if p.is_file() and not is_hard_excluded_path(str(p)):
                sources.append(HarnessTranscriptSource(harness_id=harness_id, path=p, repo_slug=p.parent.name))
    return sources


def _extract_text_from_event(obj: dict[str, object]) -> tuple[str, Optional[int], str]:
    """Extract (text, exit_code, cited_path) across Claude/Codex/Antigravity/OpenCode/Cursor JSONL schemas."""
    parts: list[str] = []
    exit_code: Optional[int] = None
    cited = ""

    for key in ("text", "content", "message", "output", "stdout", "stderr", "error", "command", "summary"):
        val = obj.get(key)
        if isinstance(val, str):
            parts.append(val)
        elif isinstance(val, list):
            for item in val:
                if isinstance(item, dict):
                    t = item.get("text") or item.get("content") or item.get("output")
                    if isinstance(t, str):
                        parts.append(t)
                elif isinstance(item, str):
                    parts.append(item)
        elif isinstance(val, dict):
            nested = val.get("content") or val.get("text") or val.get("output")
            if isinstance(nested, str):
                parts.append(nested)
            elif isinstance(nested, list):
                for item in nested:
                    if isinstance(item, dict) and isinstance(item.get("text"), str):
                        parts.append(item["text"])

    for code_key in ("exit_code", "exitCode", "returncode", "code"):
        cv = obj.get(code_key)
        if isinstance(cv, int):
            exit_code = cv
            break

    for path_key in ("file_path", "path", "cited_path", "file"):
        pv = obj.get(path_key)
        if isinstance(pv, str) and not is_hard_excluded_path(pv):
            cited = pv
            break

    text = "\n".join(parts)
    if not cited:
        m = _PATH_HINT_RE.search(text)
        if m and not is_hard_excluded_path(m.group(1)):
            cited = m.group(1)
    return text, exit_code, cited


@dataclass(frozen=True)
class CheckReceipt:
    check: str
    revision: str
    passed: bool
    reference: str


@dataclass(frozen=True)
class FixEvidence:
    """Trusted adapter receipts for a specific episode, never parsed from transcript content."""

    failure: CheckReceipt
    success: CheckReceipt

    def matches(self, revision: str) -> bool:
        return (
            not self.failure.passed and self.success.passed
            and self.failure.check == self.success.check
            and self.failure.revision == self.success.revision == revision
            and self.failure.reference != self.success.reference
            and all(re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9._:/-]{0,255}", value)
                    for value in (self.failure.check, revision, self.failure.reference, self.success.reference))
        )


def ingest_jsonl_incremental(
    store: SQLiteBrainStore,
    source: HarnessTranscriptSource,
    valid_commit: str = "",
    evidence_for: Optional[Callable[[str], Optional[FixEvidence]]] = None,
) -> IngestEvent:
    """Reads only newly appended bytes from `source.path` using SQLite `jsonl_cursors`."""
    t0 = time.perf_counter()
    path_str = str(source.path)
    cursor = store.get_cursor(path_str)
    file_size = source.path.stat().st_size
    if file_size < cursor:
        cursor = 0  # file truncated/rotated

    with source.path.open("rb") as fh:
        fh.seek(cursor)
        chunk = fh.read()
    new_offset = cursor + len(chunk)

    lines_read = 0
    episodes_count = 0
    fixes_promoted = 0
    noise_stripped = 0
    duplicates_folded = 0
    seen_failures: set[str] = set()

    for raw_line in chunk.decode("utf-8", errors="replace").splitlines():
        line = raw_line.strip()
        if not line:
            continue
        lines_read += 1
        try:
            obj = json.loads(line)
        except json.JSONDecodeError:
            continue
        if not isinstance(obj, dict):
            continue

        text, exit_code, cited = _extract_text_from_event(obj)
        if not text:
            continue

        raw_lines = text.splitlines()
        if len(raw_lines) > 25:
            noise_stripped += len(raw_lines) - 25
            compact = "\n".join(raw_lines[:10])
        else:
            compact = text

        redacted = RedactorChain.redact_text(compact).text
        err_match = _ERR_SIG_RE.search(redacted)
        err_sig = err_match.group(1) if err_match else ""
        is_failure = (exit_code is not None and exit_code != 0) or bool(obj.get("is_error"))

        if is_failure:
            fail_key = f"{err_sig}|{cited}"
            if fail_key in seen_failures:
                duplicates_folded += 1
            else:
                seen_failures.add(fail_key)
        ep_id = f"ep_{hashlib.blake2b(f'{path_str}:{cursor}:{lines_read}'.encode(), digest_size=6).hexdigest()}"
        evidence = evidence_for(ep_id) if evidence_for is not None else None
        verified_fix = exit_code == 0 and not is_failure and evidence is not None and evidence.matches(valid_commit)
        title = redacted.splitlines()[0][:120] if redacted else f"{source.harness_id} turn {lines_read}"
        store.append_episode(
            EpisodicTurn(
                id=ep_id,
                harness_id=source.harness_id,
                repo_slug=source.repo_slug,
                title=title,
                raw_output=redacted[:2000],
                verified_fix=verified_fix,
                error_sig=err_sig,
                cited_path=cited,
                byte_offset=new_offset,
            )
        )
        episodes_count += 1

        if verified_fix and (not cited or not is_hard_excluded_path(cited)):
            fix_id = f"fix_{hashlib.blake2b(f'{ep_id}|{title}'.encode(), digest_size=6).hexdigest()}"
            store.remember(
                MemoryAtom(
                    id=fix_id,
                    kind=AtomKind.FIX_PLAYBOOK,
                    title=f"Verified Fix ({err_sig or 'resolved'}): {title[:80]}",
                    summary=redacted[:320],
                    body=redacted[:2000],
                    vault_id="personal",
                    ring=TrustRing.RING1_PERSONAL,
                    harness_id=source.harness_id,
                    repo_slug=source.repo_slug,
                    valid_as_of_commit=valid_commit,
                    cited_paths=[cited] if cited else [],
                    error_sig=err_sig,
                    trust_tier=TrustTier.SELF_AUTHORED,
                )
            )
            fixes_promoted += 1

    store.set_cursor(path_str, new_offset, source.harness_id, source.repo_slug)
    latency_ms = (time.perf_counter() - t0) * 1000.0
    ev = IngestEvent(
        id=f"ing_{hashlib.blake2b(f'{path_str}:{new_offset}:{time.time_ns()}'.encode(), digest_size=6).hexdigest()}",
        harness_id=source.harness_id,
        source_path=path_str,
        repo_slug=source.repo_slug,
        lines_read=lines_read,
        bytes_read=len(chunk),
        episodes_count=episodes_count,
        fixes_promoted=fixes_promoted,
        noise_stripped=noise_stripped,
        duplicates_folded=duplicates_folded,
        byte_offset=new_offset,
        latency_ms=latency_ms,
    )
    if len(chunk) > 0:
        store.record_ingest_event(ev)
    return ev


def sync_all_sessions(store: SQLiteBrainStore, home: Optional[Path] = None) -> list[IngestEvent]:
    events: list[IngestEvent] = []
    for src in discover_harness_sessions(home):
        if src.path.stat().st_size > store.get_cursor(str(src.path)):
            events.append(ingest_jsonl_incremental(store, src))
    return events


class TranscriptWatcher:
    """Background watcher polling harness JSONL sources (uses inotify on Linux when available)."""

    def __init__(
        self,
        store: SQLiteBrainStore,
        poll_interval_s: float = 1.5,
        on_event: Optional[Callable[[IngestEvent], None]] = None,
    ) -> None:
        self._store = store
        self._poll_interval_s = poll_interval_s
        self._on_event = on_event
        self._stop = threading.Event()
        self._thread: Optional[threading.Thread] = None

    def start(self) -> None:
        if self._thread is not None and self._thread.is_alive():
            return
        self._stop.clear()
        self._thread = threading.Thread(target=self._run, daemon=True, name="ferro-memories-watcher")
        self._thread.start()

    def stop(self) -> None:
        self._stop.set()
        if self._thread is not None:
            self._thread.join(timeout=3.0)
            self._thread = None

    def _run(self) -> None:
        while not self._stop.is_set():
            for ev in sync_all_sessions(self._store):
                if self._on_event is not None:
                    self._on_event(ev)
            self._stop.wait(self._poll_interval_s)


def render_systemd_user_unit(cli_path: Optional[Path] = None) -> str:
    exec_cmd = f"{sys.executable} {cli_path}" if cli_path else f"{sys.executable} {Path(__file__).resolve().parent / 'ferro_memories_cli.py'}"
    return (
        "[Unit]\n"
        "Description=FerroMemories Local Cognitive Memory Watcher\n"
        "After=default.target\n\n"
        "[Service]\n"
        "Type=simple\n"
        f"ExecStart={exec_cmd} watch --loop\n"
        "Restart=on-failure\n"
        "RestartSec=5\n\n"
        "[Install]\n"
        "WantedBy=default.target\n"
    )


def install_systemd_user_unit(unit_dir: Optional[Path] = None, cli_path: Optional[Path] = None) -> Path:
    target_dir = unit_dir or (Path.home() / ".config" / "systemd" / "user")
    target_dir.mkdir(parents=True, exist_ok=True)
    unit_path = target_dir / "ferro-memories.service"
    unit_path.write_text(render_systemd_user_unit(cli_path), encoding="utf-8")
    return unit_path
