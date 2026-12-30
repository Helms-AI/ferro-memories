#!/usr/bin/env python3
"""FerroMemories Linux — 1:1 AI-Native CLI == stdio JSON-RPC 2.0 MCP Server (20 verbs).

Uses real `SQLiteBrainStore` (zero seeded/demo data), `inotify_watcher`, `synapse_transports`,
and `libsecret_store`. Emits deterministic `schema_version: 1` JSON on every verb.
"""
from __future__ import annotations

import json
import sys
import time
from pathlib import Path
from typing import Optional

# Ensure sibling modules resolve cleanly when invoked via symlink or launcher script.
_HERE = str(Path(__file__).resolve().parent)
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)

from inotify_watcher import sync_all_sessions
from sqlite_brain_store import (
    AtomKind,
    CONTRACT_ID,
    ContextLens,
    MemoryAtom,
    SQLiteBrainStore,
    TrustRing,
    TrustTier,
    VERSION,
    detect_live_working_context,
    graduate_atom_to_rulebook_md,
)
from synapse_transports import SynapseError, prepare_synapse_envelope

VERBS: tuple[tuple[str, str, str, str], ...] = (
    ("status", "memories_status", "read_only", "Brain counts, lens, freshness & Ring 0-3 health"),
    ("sync", "memories_sync", "local_write", "Incremental byte-offset JSONL sync across harnesses"),
    ("watch", "memories_watch", "local_write", "Run Hippocampus ingestion pass or loop"),
    ("briefing", "memories_briefing", "read_only", "Compact priming cue within --budget-tokens (default 150)"),
    ("search", "memories_search", "read_only", "Hybrid FTS5 BM25F + n-gram vector + graph RRF search"),
    ("get", "memories_get", "read_only", "Expand full atom body, edges, and attribution"),
    ("why", "memories_why", "read_only", "Retrieve Decision and Architecture rationale atoms"),
    ("fix", "memories_fix", "read_only", "Retrieve verified FixPlaybook and Gotcha atoms"),
    ("remember", "memories_remember", "local_write", "Store typed atom through GuardedPipeline + RedactorChain"),
    ("supersede", "memories_supersede", "local_write", "Store newer atom superseding an obsolete atom id"),
    ("pin", "memories_pin", "local_write", "Pin or unpin an atom against synaptic decay"),
    ("forget", "memories_forget", "local_write", "Delete an atom from SQLite store and FTS5"),
    ("graduate", "memories_graduate", "local_write", "Render canonical .rules/<slug>.md YAML draft"),
    ("route-explain", "memories_route_explain", "read_only", "Dry-run 4-layer MemoryRouter and emit RouteTrace"),
    ("sleep", "memories_sleep", "local_write", "Run deterministic REM Sleep consolidation"),
    ("synapse", "memories_synapse", "network_opt_in", "Manage Ring 1-3 Airlock (blocks Ring 0 with E_RING_VIOLATION)"),
    ("tui", "memories_tui", "ui_overlay", "Emit compact terminal summary snapshot"),
    ("mcp", "", "stdio_rpc", "Run stdio JSON-RPC 2.0 MCP server exposing all 1:1 tools"),
    ("help --json", "memories_help_json", "read_only", "Machine-readable verb and schema catalog"),
    ("help --llms", "memories_help_llms", "read_only", "Compact agent cheat sheet"),
)


def help_json_payload() -> dict[str, object]:
    return {
        "schema_version": 1,
        "contract_id": CONTRACT_ID,
        "version": VERSION,
        "platform": "linux",
        "verbs": [
            {"cli": cli, "mcp_tool": tool, "side_effect": eff, "summary": desc}
            for cli, tool, eff, desc in VERBS
        ],
    }


def help_llms_text() -> str:
    lines = [f"# ferro-memories {VERSION} (Linux CLI + stdio MCP)", ""]
    for cli, tool, eff, desc in VERBS:
        t = f" -> {tool}" if tool else ""
        lines.append(f"- `{cli}`{t} [{eff}]: {desc}")
    return "\n".join(lines) + "\n"


def _parse_flags(argv: list[str]) -> tuple[list[str], dict[str, str]]:
    pos: list[str] = []
    flags: dict[str, str] = {}
    i = 0
    while i < len(argv):
        tok = argv[i]
        if tok.startswith("--"):
            key = tok[2:].replace("-", "_")
            if i + 1 < len(argv) and not argv[i + 1].startswith("--"):
                flags[key] = argv[i + 1]
                i += 2
            else:
                flags[key] = "true"
                i += 1
        else:
            pos.append(tok)
            i += 1
    return pos, flags


def dispatch_command(store: SQLiteBrainStore, cmd: str, args: dict[str, str]) -> dict[str, object]:
    if cmd == "status":
        return {"ok": True, "schema_version": 1, "version": VERSION, "contract_id": CONTRACT_ID, "db_path": str(store.db_path or ":memory:"), **store.counts()}

    if cmd == "sync":
        home_override = Path(args["home"]) if "home" in args else None
        events = sync_all_sessions(store, home_override)
        return {
            "ok": True,
            "schema_version": 1,
            "synced_files": len(events),
            "episodes_ingested": sum(e.episodes_count for e in events),
            "fixes_promoted": sum(e.fixes_promoted for e in events),
        }

    if cmd == "watch":
        if args.get("loop") == "true":
            while True:
                sync_all_sessions(store)
                time.sleep(1.5)
        events = sync_all_sessions(store)
        return {"ok": True, "schema_version": 1, "synced_files": len(events)}

    if cmd == "briefing":
        budget = int(args.get("budget_tokens", "150"))
        repo = args.get("repo", "")
        resp = store.hybrid_search(args.get("query", repo or "fix architecture decision"), lens=args.get("lens", ContextLens.AUTO.value), active_repo=repo, budget_tokens=budget)
        return {"ok": True, **resp.to_dict()}

    if cmd in ("search", "why", "fix"):
        preferred = None
        if cmd == "why":
            preferred = {AtomKind.DECISION, AtomKind.ARCHITECTURE}
        elif cmd == "fix":
            preferred = {AtomKind.FIX_PLAYBOOK, AtomKind.GOTCHA}
        budget = int(args.get("budget_tokens", "600"))
        resp = store.hybrid_search(
            args.get("query", ""),
            lens=args.get("lens", ContextLens.AUTO.value),
            active_vault=args.get("vault", ""),
            active_repo=args.get("repo", ""),
            active_file=args.get("file", ""),
            budget_tokens=budget,
            preferred_kinds=preferred,
        )
        return {"ok": True, **resp.to_dict()}

    if cmd == "get":
        atom = store.get_atom(args.get("id", ""))
        if atom is None:
            return {"ok": False, "schema_version": 1, "error": {"code": "E_NOT_FOUND", "message": "Atom not found"}}
        return {"ok": True, "schema_version": 1, "atom": atom.to_full_dict()}

    if cmd == "remember":
        repo_root = Path(args.get("repo_root", "."))
        ctx = detect_live_working_context(repo_root) if repo_root.exists() else None
        cited = [c.strip() for c in args.get("cited", "").split(",") if c.strip()]
        kind_raw = args.get("kind", AtomKind.DECISION.value)
        try:
            kind = AtomKind(kind_raw)
        except ValueError:
            kind = AtomKind.DECISION
        atom_id = args.get("id") or f"atom_{int(time.time() * 1000)}"
        try:
            saved = store.remember(
                MemoryAtom(
                    id=atom_id,
                    kind=kind,
                    title=args.get("title", ""),
                    summary=args.get("summary", ""),
                    body=args.get("body", ""),
                    vault_id=args.get("vault", "personal"),
                    ring=TrustRing(min(3, max(0, int(args.get("ring", "1"))))),
                    harness_id=args.get("harness", "cli"),
                    repo_slug=args.get("repo", ctx.repo_slug if ctx else ""),
                    valid_as_of_commit=args.get("commit", ctx.head_commit if ctx else ""),
                    cited_paths=cited,
                    error_sig=args.get("error_sig", ""),
                    trust_tier=TrustTier.SELF_AUTHORED,
                )
            )
            return {"ok": True, "schema_version": 1, "atom": saved.to_full_dict()}
        except ValueError as exc:
            return {"ok": False, "schema_version": 1, "error": {"code": str(exc), "message": "Blocked by Hard Security Floor"}}

    if cmd == "supersede":
        old_id = args.get("old_id", args.get("id", ""))
        new_id = args.get("new_id") or f"atom_{int(time.time() * 1000)}"
        saved = store.supersede(
            old_id,
            MemoryAtom(
                id=new_id,
                kind=AtomKind(args.get("kind", AtomKind.DECISION.value)),
                title=args.get("title", ""),
                summary=args.get("summary", ""),
                body=args.get("body", ""),
                vault_id=args.get("vault", "personal"),
                ring=TrustRing(min(3, max(0, int(args.get("ring", "1"))))),
                cited_paths=[c.strip() for c in args.get("cited", "").split(",") if c.strip()],
            ),
        )
        return {"ok": True, "schema_version": 1, "superseded": old_id, "atom": saved.to_full_dict()}

    if cmd == "pin":
        pinned = args.get("unpin", "false").lower() != "true"
        atom = store.set_pinned(args.get("id", ""), pinned)
        if atom is None:
            return {"ok": False, "schema_version": 1, "error": {"code": "E_NOT_FOUND", "message": "Atom not found"}}
        return {"ok": True, "schema_version": 1, "atom": atom.to_compact_dict()}

    if cmd == "forget":
        deleted = store.delete_atom(args.get("id", ""))
        return {"ok": deleted, "schema_version": 1, "deleted": deleted}

    if cmd == "graduate":
        atom = store.get_atom(args.get("id", ""))
        if atom is None:
            return {"ok": False, "schema_version": 1, "error": {"code": "E_NOT_FOUND", "message": "Atom not found"}}
        return {"ok": True, "schema_version": 1, "markdown": graduate_atom_to_rulebook_md(atom)}

    if cmd == "route-explain":
        repo_root = Path(args["repo_root"]) if "repo_root" in args else None
        router = store.load_router(repo_root)
        tr = router.route_explain(
            path=args.get("path", ""),
            git_org=args.get("git_org", ""),
            remote_url=args.get("remote_url", ""),
            branch=args.get("branch", ""),
            harness=args.get("harness", ""),
        )
        return {"ok": True, **tr.to_dict()}

    if cmd == "sleep":
        rep = store.run_rem_sleep()
        return {
            "ok": True,
            "schema_version": 1,
            "episodes_ingested": rep.episodes_ingested,
            "noise_lines_stripped": rep.noise_lines_stripped,
            "duplicates_folded": rep.duplicates_folded,
            "atoms_promoted": rep.atoms_promoted,
            "atoms_pruned": rep.atoms_pruned,
        }

    if cmd == "synapse":
        action = args.get("action", "status")
        if action == "status":
            items = store.list_airlock()
            return {"ok": True, "schema_version": 1, "airlock": items, "pending": sum(1 for x in items if not x["approved"]), "ring0_protected": True}
        if action == "airlock":
            return {"ok": True, "schema_version": 1, "airlock": store.list_airlock()}
        if action == "stage":
            atom = store.get_atom(args.get("id", ""))
            if atom is None:
                return {"ok": False, "schema_version": 1, "error": {"code": "E_NOT_FOUND", "message": "Atom not found"}}
            try:
                env = prepare_synapse_envelope(atom, args.get("channel", "default"), store=store)
                return {"ok": True, **env.to_dict()}
            except SynapseError as exc:
                return {"ok": False, "schema_version": 1, "error": {"code": exc.code, "message": exc.message}}
        if action == "approve":
            ok = store.set_airlock_approved(args.get("id", ""), True)
            return {"ok": ok, "schema_version": 1, "approved": ok}
        if action == "reject":
            ok = store.delete_airlock(args.get("id", ""))
            return {"ok": ok, "schema_version": 1, "rejected": ok}
        return {"ok": False, "schema_version": 1, "error": {"code": "E_UNKNOWN_SYNAPSE_ACTION", "message": action}}

    if cmd == "tui":
        return {"ok": True, "schema_version": 1, "mode": "summary", **store.counts()}

    if cmd == "help_json":
        return {"ok": True, **help_json_payload()}

    if cmd == "help_llms":
        return {"ok": True, "schema_version": 1, "text": help_llms_text()}

    return {"ok": False, "schema_version": 1, "error": {"code": "E_UNKNOWN_COMMAND", "message": f"Unknown command: {cmd}"}}


def handle_mcp_request(store: SQLiteBrainStore, req: dict[str, object]) -> Optional[dict[str, object]]:
    method = str(req.get("method", ""))
    req_id = req.get("id")
    if method == "initialize":
        return {
            "jsonrpc": "2.0",
            "id": req_id,
            "result": {
                "protocolVersion": "2024-11-05",
                "serverInfo": {"name": "ferro-memories", "version": VERSION},
                "capabilities": {"tools": {}},
            },
        }
    if method == "ping":
        return {"jsonrpc": "2.0", "id": req_id, "result": {}}
    if method == "tools/list":
        tools = [
            {
                "name": tool,
                "description": desc,
                "inputSchema": {"type": "object", "additionalProperties": True},
            }
            for _cli, tool, _eff, desc in VERBS
            if tool
        ]
        return {"jsonrpc": "2.0", "id": req_id, "result": {"tools": tools}}
    if method == "tools/call":
        params = req.get("params") if isinstance(req.get("params"), dict) else {}
        tool_name = str(params.get("name", ""))
        raw_args = params.get("arguments") if isinstance(params.get("arguments"), dict) else {}
        str_args = {str(k): str(v) for k, v in raw_args.items()}
        cli_map = {tool: cli.replace(" --", "_") for cli, tool, _eff, _desc in VERBS if tool}
        cli_cmd = cli_map.get(tool_name, tool_name)
        res = dispatch_command(store, cli_cmd, str_args)
        return {
            "jsonrpc": "2.0",
            "id": req_id,
            "result": {
                "isError": not bool(res.get("ok", True)),
                "content": [{"type": "text", "text": json.dumps(res)}],
            },
        }
    if req_id is None:
        return None
    return {"jsonrpc": "2.0", "id": req_id, "error": {"code": -32601, "message": f"Method not found: {method}"}}


def run_mcp_loop(store: SQLiteBrainStore) -> None:
    for line in sys.stdin:
        s = line.strip()
        if not s:
            continue
        try:
            req = json.loads(s)
        except json.JSONDecodeError:
            continue
        resp = handle_mcp_request(store, req)
        if resp is not None:
            sys.stdout.write(json.dumps(resp) + "\n")
            sys.stdout.flush()


def main(argv: Optional[list[str]] = None) -> int:
    raw = list(sys.argv[1:] if argv is None else argv)
    if not raw:
        sys.stdout.write(help_llms_text())
        return 0
    if raw[0] in ("--version", "version"):
        sys.stdout.write(f"ferro-memories {VERSION}\n")
        return 0
    cmd = raw[0]
    pos, flags = _parse_flags(raw[1:])
    if cmd in ("help", "--help", "-h"):
        if flags.get("json") == "true":
            sys.stdout.write(json.dumps(help_json_payload(), indent=2) + "\n")
        else:
            sys.stdout.write(help_llms_text())
        return 0

    store_path = Path(flags["store"]) if "store" in flags else None
    store = SQLiteBrainStore(store_path)
    try:
        if cmd == "mcp":
            run_mcp_loop(store)
            return 0
        if cmd == "route-explain" and "path" not in flags and pos:
            flags["path"] = pos[0]
        if cmd in ("search", "why", "fix") and "query" not in flags and pos:
            flags["query"] = " ".join(pos)
        if cmd in ("get", "pin", "forget", "graduate") and "id" not in flags and pos:
            flags["id"] = pos[0]
        if cmd == "synapse" and "action" not in flags and pos:
            flags["action"] = pos[0]
            if len(pos) >= 2 and "id" not in flags:
                flags["id"] = pos[1]
        res = dispatch_command(store, cmd, flags)
        sys.stdout.write(json.dumps(res) + "\n")
        return 0 if bool(res.get("ok", False)) else 1
    finally:
        store.close()


if __name__ == "__main__":
    raise SystemExit(main())
