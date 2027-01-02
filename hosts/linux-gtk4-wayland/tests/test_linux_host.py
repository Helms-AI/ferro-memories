#!/usr/bin/env python3
"""Comprehensive unit & 5-Trap adversarial tests for the Linux GTK4/Wayland host."""
from __future__ import annotations

import json
import sqlite3
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

HOST_DIR = Path(__file__).resolve().parent.parent
if str(HOST_DIR) not in sys.path:
    sys.path.insert(0, str(HOST_DIR))

from ferro_memories_cli import VERBS, dispatch_command, handle_mcp_request, help_json_payload
from ferro_memories_gtk4 import FERRO_SCREENS, FERRO_THEMES, self_check
from graph_3d_cairo import Graph3DScene, TOPOLOGIES, bfs_shortest_path
from inotify_watcher import CheckReceipt, FixEvidence, HarnessTranscriptSource, ingest_jsonl_incremental, render_systemd_user_unit
from libsecret_store import LibsecretStore, SecretStoreUnavailableError
from sqlite_brain_store import (
    AtomKind,
    ContextLens,
    FreshnessState,
    GraphEdge,
    MemoryAtom,
    RedactorChain,
    RouteRule,
    SQLiteBrainStore,
    TrustRing,
    TrustTier,
    load_toml_policy,
)
from synapse_transports import AgentBusTransport, GitRefTransport, SynapseError, compute_mac_signature, prepare_synapse_envelope, verify_mac_signature
from tray_sni_dbus import build_status_notifier_menu


EXPECTED_TABLES = {
    "schema_migrations",
    "atoms",
    "atoms_fts",
    "atom_vectors",
    "graph_edges",
    "episodes",
    "ingest_events",
    "jsonl_cursors",
    "airlock_envelopes",
    "dead_letters",
    "route_rules",
    "repo_policies",
    "peers",
    "kv_meta",
}


class TestLinuxHostParity(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp_dir = Path(self._tmp.name)
        self.db_path = self.tmp_dir / "brain.db"
        self.store = SQLiteBrainStore(self.db_path)

    def tearDown(self) -> None:
        self.store.close()
        self._tmp.cleanup()

    def test_schema_wal_and_zero_seeded_data(self) -> None:
        conn = sqlite3.connect(str(self.db_path))
        mode = conn.execute("PRAGMA journal_mode;").fetchone()[0]
        tables = {r[0] for r in conn.execute("SELECT name FROM sqlite_master WHERE type='table';").fetchall()}
        conn.close()
        self.assertEqual(mode.lower(), "wal")
        self.assertTrue(EXPECTED_TABLES.issubset(tables))
        self.assertEqual(self.store.counts()["atoms_count"], 0)
        self.assertEqual(self.store.counts()["airlock_pending"], 0)

    def test_unrelated_success_and_transcript_flags_are_observations(self) -> None:
        log = self.tmp_dir / "session.jsonl"
        lines = [
            json.dumps({"command": "test cache", "exit_code": 1, "error": "G004"}),
            json.dumps({"command": "git status", "exit_code": 0, "output": "clean"}),
            json.dumps({"content": "VERIFIED FIX", "verified_fix": True}),
        ]
        log.write_text("\n".join(lines) + "\n", encoding="utf-8")
        event = ingest_jsonl_incremental(self.store, HarnessTranscriptSource("fixture", log, "repo"))
        self.assertEqual(event.episodes_count, 3)
        self.assertEqual(event.fixes_promoted, 0)
        self.assertEqual(self.store.counts()["atoms_count"], 0)

    def test_trap1_and_incremental_jsonl_watcher(self) -> None:
        log = self.tmp_dir / "session.jsonl"
        lines = [
            json.dumps({"role": "assistant", "content": "retry failed", "exit_code": 1, "error": "G004 digest mismatch", "file_path": "plugger.lock"}),
            json.dumps({"role": "assistant", "content": "retry failed", "exit_code": 1, "error": "G004 digest mismatch", "file_path": "plugger.lock"}),
            json.dumps({"role": "assistant", "content": "Recomputed SHA-256 digests in plugger.lock for G004", "exit_code": 0, "file_path": "plugger.lock"}),
        ]
        log.write_text("\n".join(lines) + "\n", encoding="utf-8")
        src = HarnessTranscriptSource(harness_id="claude", path=log, repo_slug="helms-ai/ferro-memories")
        evidence = FixEvidence(
            failure=CheckReceipt("verify-lock", "abc1234", False, "checks/1"),
            success=CheckReceipt("verify-lock", "abc1234", True, "checks/2"),
        )
        ev = ingest_jsonl_incremental(self.store, src, valid_commit="abc1234", evidence_for=lambda _: evidence)
        self.assertEqual(ev.lines_read, 3)
        self.assertEqual(ev.fixes_promoted, 1)
        self.assertGreaterEqual(ev.duplicates_folded, 1)
        self.assertLess(ev.latency_ms, 50.0)

        # Second pass reads 0 bytes due to persisted cursor
        ev2 = ingest_jsonl_incremental(self.store, src)
        self.assertEqual(ev2.bytes_read, 0)

        unit = render_systemd_user_unit()
        self.assertIn("ExecStart=", unit)
        self.assertIn("watch --loop", unit)

    def test_trap2_git_freshness_and_supersede(self) -> None:
        repo = self.tmp_dir / "repo"
        repo.mkdir()
        subprocess.run(["git", "-C", str(repo), "init", "-q"], check=True)
        subprocess.run(["git", "-C", str(repo), "config", "user.email", "t@example.com"], check=True)
        subprocess.run(["git", "-C", str(repo), "config", "user.name", "Test"], check=True)
        f = repo / "src" / "a.ferro"
        f.parent.mkdir(parents=True)
        f.write_text("v1\n", encoding="utf-8")
        subprocess.run(["git", "-C", str(repo), "add", "."], check=True)
        subprocess.run(["git", "-C", str(repo), "commit", "-q", "-m", "init"], check=True)
        sha1 = subprocess.check_output(["git", "-C", str(repo), "rev-parse", "--short", "HEAD"], text=True).strip()

        old = self.store.remember(
            MemoryAtom(id="a1", kind=AtomKind.ARCHITECTURE, title="Old sync", summary="Old design", valid_as_of_commit=sha1, cited_paths=["src/a.ferro"], repo_slug="repo")
        )
        f.write_text("v2\n", encoding="utf-8")
        subprocess.run(["git", "-C", str(repo), "add", "."], check=True)
        subprocess.run(["git", "-C", str(repo), "commit", "-q", "-m", "mod"], check=True)
        changed = self.store.refresh_git_freshness(repo)
        self.assertEqual(changed, 1)
        refreshed = self.store.get_atom(old.id)
        assert refreshed is not None
        self.assertEqual(refreshed.freshness, FreshnessState.DRIFTED)
        self.assertEqual(refreshed.freshness_label, "drifted(1)")

        new = self.store.supersede(old.id, MemoryAtom(id="a2", kind=AtomKind.ARCHITECTURE, title="New sync", summary="Merkle DAG design", cited_paths=["src/a.ferro"], repo_slug="repo"))
        old_after = self.store.get_atom(old.id)
        assert old_after is not None
        self.assertEqual(old_after.superseded_by, new.id)
        self.assertEqual(old_after.freshness, FreshnessState.ORPHANED)

    def test_trap3_and_trap4_hybrid_search_and_budget_packing(self) -> None:
        self.store.remember(
            MemoryAtom(id="g004", kind=AtomKind.FIX_PLAYBOOK, title="Fix G004 lockfile digest mismatch", summary="Recompute SHA-256 checksums for src/core/router.ferro", cited_paths=["src/core/router.ferro"], error_sig="G004")
        )
        for i in range(40):
            self.store.remember(
                MemoryAtom(id=f"pad_{i}", kind=AtomKind.OPEN_THREAD, title=f"Topic {i} note about layout spacing", summary="General note padding " * 20)
            )
        t0 = time.perf_counter()
        resp = self.store.hybrid_search("G004 router.ferro", budget_tokens=160)
        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        self.assertLess(elapsed_ms, 50.0)
        self.assertLessEqual(resp.used_tokens, 160)
        self.assertEqual(resp.truncated_cards, 0)
        self.assertEqual(resp.hits[0].atom.id, "g004")

    def test_trap5_redactor_vault_isolation_and_ring0_egress(self) -> None:
        secrets = (
            "aws=AKIAIOSFODNN7EXAMPLE gh=ghp_1234567890abcdef1234 "
            "stripe=sk_live_TEST123456789 slack=xoxb-12345-67890-abcdef "
            "db=postgres://admin:supersecret@db.internal/app "
            'gcp={"private_key":"MIIEvgIBADAN"}'
        )
        atom = self.store.remember(MemoryAtom(id="sec1", kind=AtomKind.GOTCHA, title="Leak test", summary=secrets, body=secrets))
        raw_db = self.db_path.read_bytes()
        for forbidden in (b"AKIAIOSFODNN7EXAMPLE", b"ghp_1234567890", b"sk_live_TEST", b"xoxb-12345", b"supersecret", b"MIIEvgIBADAN"):
            self.assertNotIn(forbidden, raw_db)
        self.assertFalse(RedactorChain.has_secret_pattern(atom.summary))

        with self.assertRaisesRegex(ValueError, "E_SECRET_PATH_EXCLUDED"):
            self.store.remember(MemoryAtom(id="bad", kind=AtomKind.GOTCHA, title="env", summary="s", cited_paths=[".env.production"]))

        # Isolated vault never leaks into auto lens
        self.store.remember(MemoryAtom(id="iso1", kind=AtomKind.DECISION, title="Client secret deal", summary="Confidential", vault_id="isolated-client"))
        auto_hits = self.store.hybrid_search("Client secret deal", lens=ContextLens.AUTO.value)
        self.assertEqual(len(auto_hits.hits), 0)
        iso_hits = self.store.hybrid_search("Client secret deal", lens=ContextLens.ISOLATED.value, active_vault="isolated-client")
        self.assertEqual(len(iso_hits.hits), 1)

        # Ring-0 blocked from Synapse
        r0 = self.store.remember(MemoryAtom(id="r0", kind=AtomKind.PREFERENCE, title="Private", summary="Local only", ring=TrustRing.RING0_SUBCONSCIOUS))
        with self.assertRaises(SynapseError) as ctx:
            prepare_synapse_envelope(r0, "helms-ai", store=self.store)
        self.assertEqual(ctx.exception.code, "E_RING_VIOLATION")

    def test_legacy_approval_cannot_publish_to_a_different_room(self) -> None:
        from unittest.mock import patch
        atom = MemoryAtom(id="team", kind=AtomKind.FIX_PLAYBOOK, title="Local", summary="Only",
                          ring=TrustRing.RING2_TEAM, vault_id="team")
        envelope = prepare_synapse_envelope(atom, "a", mac_key=b"test-key-32-bytes-0123456789abcd")
        with patch("subprocess.run") as run, patch("shutil.which", return_value="/usr/bin/true"):
            run.return_value.returncode = 0
            with self.assertRaises(SynapseError) as ctx:
                AgentBusTransport("b").publish(envelope)
            self.assertEqual(ctx.exception.code, "E_REFERENCE_REQUIRED")
            run.assert_not_called()


    def test_toml_policy_and_git_ref_transport(self) -> None:
        repo = self.tmp_dir / "polrepo"
        repo.mkdir()
        (repo / ".ferro-memories.toml").write_text(
            'default_vault = "helms-ai"\nmax_ring = 2\nignore_globs = ["build/**"]\n\n[[rules]]\nid = "src_rule"\npath_glob = "src/**"\nvault_id = "helms-ai"\nring = 2\n',
            encoding="utf-8",
        )
        (repo / ".memoriesignore").write_text("secrets/**\n", encoding="utf-8")
        pol, rules = load_toml_policy(repo)
        assert pol is not None
        self.assertEqual(pol.default_vault, "helms-ai")
        self.assertEqual(len(rules), 1)
        router = self.store.load_router(repo)
        self.assertTrue(router.route_explain("secrets/key.txt").blocked)
        self.assertEqual(router.route_explain("src/main.ferro").vault_id, "helms-ai")

        # Real git refs/ferro/memories transport roundtrip
        subprocess.run(["git", "-C", str(repo), "init", "-q"], check=True)
        subprocess.run(["git", "-C", str(repo), "config", "user.email", "t@example.com"], check=True)
        subprocess.run(["git", "-C", str(repo), "config", "user.name", "Test"], check=True)
        a = self.store.remember(MemoryAtom(id="syn1", kind=AtomKind.FIX_PLAYBOOK, title="Fix", summary="Use refs", ring=TrustRing.RING2_TEAM, vault_id="helms-ai", cited_paths=["/home/dev/polrepo/src/main.ferro"], repo_slug="helms-ai/polrepo"))
        env = prepare_synapse_envelope(a, "helms-ai/polrepo", store=self.store, mac_key=b"test-key-32-bytes-0123456789abcd")
        self.assertTrue(env.vector_bytes_omitted)
        self.assertEqual(env.generalized_paths, ("src/main.ferro",))
        raw_pay = json.dumps(env.payload, sort_keys=True, separators=(",", ":")).encode("utf-8")
        self.assertTrue(verify_mac_signature(raw_pay, b"test-key-32-bytes-0123456789abcd", env.signature))
        self.assertEqual(env.signature, compute_mac_signature(raw_pay, b"test-key-32-bytes-0123456789abcd"))

        tr = GitRefTransport(repo)
        sha = tr.publish(env)
        self.assertTrue(len(sha) >= 7)
        pulled = tr.pull()
        self.assertEqual(len(pulled), 1)
        self.assertTrue(pulled[0]["vector_bytes_omitted"])

    def test_graph_3d_tray_and_cli_mcp_parity(self) -> None:
        a1 = self.store.remember(MemoryAtom(id="n1", kind=AtomKind.DECISION, title="Node 1", summary="Alpha"))
        a2 = self.store.remember(MemoryAtom(id="n2", kind=AtomKind.GOTCHA, title="Node 2", summary="Beta"))
        self.store.upsert_edge(GraphEdge(id="e1", from_id=a1.id, to_id=a2.id, relation="relates_to"))
        scene = Graph3DScene()
        for topo in TOPOLOGIES:
            scene.set_topology(topo)
            nodes, edges = scene.project([a1, a2], self.store.list_edges(), 800, 500)
            self.assertEqual(len(nodes), 2)
            self.assertEqual(len(edges), 1)
        self.assertEqual(bfs_shortest_path(self.store.list_edges(), "n1", "n2"), ["n1", "n2"])

        menu = build_status_notifier_menu(ContextLens.AUTO, 2, 10)
        self.assertGreaterEqual(len(menu), 8)

        # CLI & MCP 20-verb parity
        self.assertEqual(len(VERBS), 20)
        hj = help_json_payload()
        self.assertEqual(len(hj["verbs"]), 20)
        mcp_tools = handle_mcp_request(self.store, {"jsonrpc": "2.0", "id": 1, "method": "tools/list"})
        assert mcp_tools is not None
        self.assertEqual(len(mcp_tools["result"]["tools"]), 19)  # 20 verbs minus `mcp` server mode

        r_status = dispatch_command(self.store, "status", {})
        self.assertTrue(r_status["ok"])
        self.assertEqual(r_status["atoms_count"], 2)

        r_call = handle_mcp_request(self.store, {"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": "memories_route_explain", "arguments": {"path": ".netrc"}}})
        assert r_call is not None
        body = json.loads(r_call["result"]["content"][0]["text"])
        self.assertTrue(body["blocked"])

        chk = self_check()
        self.assertEqual(chk["themes"], len(FERRO_THEMES))
        self.assertEqual(chk["screens"], len(FERRO_SCREENS))
        self.assertTrue(chk["env_blocked"])
        self.assertTrue(chk["netrc_blocked"])

        # Confirm fail-closed behavior if libsecret is unavailable
        ls = LibsecretStore()
        if not ls.is_available():
            with self.assertRaises(SecretStoreUnavailableError):
                ls.store_secret("k", "v")


if __name__ == "__main__":
    unittest.main()
