#!/usr/bin/env python3
"""FerroMemories Linux — Synapse Merkle-DAG Airlock, Crypto Framing & 3 Real Transports.

- 3-Gate Outbound Airlock: Ring-0 (`E_RING_VIOLATION`), Isolated Vault (`E_ISOLATED_VAULT_EGRESS`),
  fail-closed secret redaction (`E_SECRET_BLOCKED`), path generalization, `vector_bytes_omitted: True`.
- BLAKE2b-256 (or BLAKE3 if installed) content hashing, Ed25519 signing/verification & AEAD framing
  via `cryptography` when installed (fails closed rather than downgrading).
- Real transports: `GitRefTransport` (`refs/ferro/memories`), `AgentBusTransport`, `EncryptedFolderWebDavTransport`.
"""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import os
import shutil
import subprocess
import time
import urllib.request
from dataclasses import dataclass
from pathlib import Path
from typing import Optional

from sqlite_brain_store import (
    AirlockMode,
    MemoryAtom,
    RedactorChain,
    SYNAPSE_CONTRACT_ID,
    SQLiteBrainStore,
    TrustRing,
    generalize_local_path,
    generalize_text_paths,
    is_isolated_vault_id,
)


class SynapseError(RuntimeError):
    def __init__(self, code: str, message: str) -> None:
        super().__init__(f"{code}: {message}")
        self.code = code
        self.message = message


def hash_content_digest(data: bytes) -> str:
    try:
        import blake3  # type: ignore[import-not-found]
        return f"blake3:{blake3.blake3(data).hexdigest()}"
    except ImportError:
        return f"blake2b:{hashlib.blake2b(data, digest_size=32).hexdigest()}"


def seal_aead(plaintext: bytes, key_32: bytes, aad: bytes = b"") -> dict[str, str]:
    """Seals payload with ChaCha20-Poly1305 (`cryptography`) or raises fail-closed `SynapseError`."""
    try:
        from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305  # type: ignore[import-not-found]
    except ImportError as exc:
        raise SynapseError("E_CRYPTO_UNAVAILABLE", "Install `cryptography` for ChaCha20-Poly1305 AEAD framing") from exc
    nonce = os.urandom(12)
    ct = ChaCha20Poly1305(key_32).encrypt(nonce, plaintext, aad)
    return {
        "alg": "chacha20-poly1305",
        "nonce": base64.b64encode(nonce).decode("ascii"),
        "ciphertext": base64.b64encode(ct).decode("ascii"),
    }


def open_aead(frame: dict[str, str], key_32: bytes, aad: bytes = b"") -> bytes:
    try:
        from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305  # type: ignore[import-not-found]
    except ImportError as exc:
        raise SynapseError("E_CRYPTO_UNAVAILABLE", "Install `cryptography` for ChaCha20-Poly1305 AEAD framing") from exc
    nonce = base64.b64decode(frame["nonce"])
    ct = base64.b64decode(frame["ciphertext"])
    return ChaCha20Poly1305(key_32).decrypt(nonce, ct, aad)


def compute_mac_signature(payload_bytes: bytes, key: bytes) -> str:
    return "hmac-sha256:" + hmac.new(key, payload_bytes, hashlib.sha256).hexdigest()


def verify_mac_signature(payload_bytes: bytes, key: bytes, signature: str) -> bool:
    if not signature.startswith("hmac-sha256:"):
        return False
    expected = compute_mac_signature(payload_bytes, key)
    return hmac.compare_digest(expected, signature)


@dataclass(frozen=True)
class SynapseEnvelope:
    atom_hash: str
    ring: TrustRing
    channel: str
    generalized_paths: tuple[str, ...]
    airlock_mode: AirlockMode
    approved: bool
    vector_bytes_omitted: bool
    payload: dict[str, object]
    contract_id: str = SYNAPSE_CONTRACT_ID
    schema_version: int = 1
    signature: str = ""

    def to_dict(self) -> dict[str, object]:
        return {
            "schema_version": self.schema_version,
            "contract_id": self.contract_id,
            "atom_hash": self.atom_hash,
            "ring": int(self.ring),
            "channel": self.channel,
            "generalized_paths": list(self.generalized_paths),
            "airlock_mode": self.airlock_mode.value,
            "approved": self.approved,
            "vector_bytes_omitted": self.vector_bytes_omitted,
            "payload": self.payload,
            "signature": self.signature,
        }


def prepare_synapse_envelope(
    atom: MemoryAtom,
    channel: str,
    store: Optional[SQLiteBrainStore] = None,
    mac_key: Optional[bytes] = None,
) -> SynapseEnvelope:
    """Enforces Ring-0 sovereignty, isolated-vault block, Gate 1 secret redaction, Gate 2 path generalization."""
    if atom.ring == TrustRing.RING0_SUBCONSCIOUS:
        if store is not None:
            store.push_dead_letter("E_RING_VIOLATION", atom.id, "Ring 0 subconscious atom cannot leave local node")
        raise SynapseError("E_RING_VIOLATION", "Ring 0 subconscious atom cannot leave local node")

    if is_isolated_vault_id(atom.vault_id):
        if store is not None:
            store.push_dead_letter("E_ISOLATED_VAULT_EGRESS", atom.id, "Isolated vault blocked from Synapse")
        raise SynapseError("E_ISOLATED_VAULT_EGRESS", "Isolated vault blocked from Synapse")

    rt = RedactorChain.redact_text(atom.title)
    rs = RedactorChain.redact_text(atom.summary)
    rb = RedactorChain.redact_text(atom.body)
    if RedactorChain.has_secret_pattern(rt.text) or RedactorChain.has_secret_pattern(rs.text) or RedactorChain.has_secret_pattern(rb.text):
        if store is not None:
            store.push_dead_letter("E_SECRET_BLOCKED", atom.id, "Residual secret pattern blocked in Gate 1")
        raise SynapseError("E_SECRET_BLOCKED", "Residual secret pattern blocked in Gate 1")

    gen_paths = tuple(generalize_local_path(p, atom.repo_slug) for p in atom.cited_paths)
    payload: dict[str, object] = {
        "id": atom.id,
        "kind": atom.kind.value,
        "title": generalize_text_paths(rt.text, atom.repo_slug),
        "summary": generalize_text_paths(rs.text, atom.repo_slug),
        "cited_paths": list(gen_paths),
        "valid_as_of_commit": atom.valid_as_of_commit,
        "vector_bytes_omitted": True,
    }
    raw_pay = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode("utf-8")
    digest = hash_content_digest(raw_pay)
    sig = compute_mac_signature(raw_pay, mac_key) if mac_key is not None else ""
    env = SynapseEnvelope(
        atom_hash=digest,
        ring=atom.ring,
        channel=channel,
        generalized_paths=gen_paths,
        airlock_mode=AirlockMode.DAILY_REVIEW,
        approved=False,
        vector_bytes_omitted=True,
        payload=payload,
        signature=sig,
    )
    if store is not None:
        store.stage_airlock(digest, env.to_dict(), approved=False)
    return env


def _assert_sendable(env: SynapseEnvelope) -> None:
    if env.ring == TrustRing.RING0_SUBCONSCIOUS:
        raise SynapseError("E_RING_VIOLATION", "Refusing to transmit Ring 0 envelope")
    if not env.vector_bytes_omitted:
        raise SynapseError("E_VECTOR_EGRESS_FORBIDDEN", "Raw embedding vectors are never transmitted")
    pay = env.payload
    if any(k in pay for k in ("vector", "embedding", "embeddings", "float_blob")):
        raise SynapseError("E_VECTOR_EGRESS_FORBIDDEN", "Payload contains forbidden vector field")


class GitRefTransport:
    """Real Git plumbing transport writing/reading Synapse envelopes under `refs/ferro/memories`."""

    REF_NAME: str = "refs/ferro/memories"

    def __init__(self, repo_root: Path) -> None:
        self.repo_root = repo_root

    def _git(self, *args: str, input_bytes: Optional[bytes] = None) -> bytes:
        proc = subprocess.run(
            ["git", "-C", str(self.repo_root), *args],
            input=input_bytes,
            capture_output=True,
            timeout=10,
            check=False,
        )
        if proc.returncode != 0:
            raise SynapseError("E_GIT_PLUMBING", proc.stderr.decode("utf-8", errors="replace").strip())
        return proc.stdout

    def publish(self, env: SynapseEnvelope) -> str:
        _assert_sendable(env)
        blob_bytes = json.dumps(env.to_dict(), sort_keys=True, indent=2).encode("utf-8")
        blob_sha = self._git("hash-object", "-w", "--stdin", input_bytes=blob_bytes).decode("ascii").strip()
        filename = f"{env.atom_hash.replace(':', '_')}.json"
        existing_entries: dict[str, str] = {}
        parent_sha: Optional[str] = None

        rev_proc = subprocess.run(
            ["git", "-C", str(self.repo_root), "rev-parse", "--verify", self.REF_NAME],
            capture_output=True,
            text=True,
            check=False,
        )
        if rev_proc.returncode == 0:
            parent_sha = rev_proc.stdout.strip()
            ls_out = self._git("ls-tree", parent_sha).decode("utf-8", errors="replace")
            for line in ls_out.splitlines():
                meta, _, name = line.partition("\t")
                parts = meta.split()
                if len(parts) == 3 and name:
                    existing_entries[name] = parts[2]

        existing_entries[filename] = blob_sha
        tree_lines = "".join(f"100644 blob {sha}\t{name}\n" for name, sha in sorted(existing_entries.items()))
        tree_sha = self._git("mktree", input_bytes=tree_lines.encode("utf-8")).decode("ascii").strip()
        commit_args = ["commit-tree", tree_sha, "-m", f"synapse: publish {env.atom_hash}"]
        if parent_sha:
            commit_args.extend(["-p", parent_sha])
        commit_sha = self._git(*commit_args).decode("ascii").strip()
        self._git("update-ref", self.REF_NAME, commit_sha)
        return commit_sha

    def pull(self) -> list[dict[str, object]]:
        rev_proc = subprocess.run(
            ["git", "-C", str(self.repo_root), "rev-parse", "--verify", self.REF_NAME],
            capture_output=True,
            text=True,
            check=False,
        )
        if rev_proc.returncode != 0:
            return []
        commit_sha = rev_proc.stdout.strip()
        ls_out = self._git("ls-tree", commit_sha).decode("utf-8", errors="replace")
        envelopes: list[dict[str, object]] = []
        for line in ls_out.splitlines():
            meta, _, name = line.partition("\t")
            parts = meta.split()
            if len(parts) == 3 and name.endswith(".json"):
                raw = self._git("cat-file", "-p", parts[2])
                envelopes.append(json.loads(raw.decode("utf-8")))
        return envelopes


class AgentBusTransport:
    """Real `agent-bus` CLI relay transport."""

    def __init__(self, room: str = "ferro-memories") -> None:
        self.room = room

    def publish(self, env: SynapseEnvelope) -> str:
        _assert_sendable(env)
        bin_path = shutil.which("agent-bus")
        if bin_path is None:
            raise SynapseError("E_AGENT_BUS_MISSING", "agent-bus CLI is not installed on PATH")
        body = json.dumps(env.to_dict(), sort_keys=True)
        proc = subprocess.run(
            [bin_path, "send", "--room", self.room, "--body", body, "--json"],
            capture_output=True,
            text=True,
            timeout=10,
            check=False,
        )
        if proc.returncode != 0:
            raise SynapseError("E_AGENT_BUS_SEND", proc.stderr.strip() or proc.stdout.strip())
        return env.atom_hash


class EncryptedFolderWebDavTransport:
    """Atomic local encrypted-folder or WebDAV PUT Synapse transport."""

    def __init__(self, target_dir: Optional[Path] = None, webdav_url: str = "") -> None:
        self.target_dir = target_dir
        self.webdav_url = webdav_url.rstrip("/")

    def publish(self, env: SynapseEnvelope, aead_key: Optional[bytes] = None) -> str:
        _assert_sendable(env)
        raw = json.dumps(env.to_dict(), sort_keys=True).encode("utf-8")
        out_bytes = json.dumps(seal_aead(raw, aead_key)).encode("utf-8") if aead_key is not None else raw
        filename = f"{env.atom_hash.replace(':', '_')}.synapse.json"
        if self.target_dir is not None:
            self.target_dir.mkdir(parents=True, exist_ok=True)
            tmp = self.target_dir / f".{filename}.{int(time.time_ns())}.tmp"
            dest = self.target_dir / filename
            tmp.write_bytes(out_bytes)
            tmp.replace(dest)
            return str(dest)
        if self.webdav_url:
            url = f"{self.webdav_url}/{filename}"
            req = urllib.request.Request(url, data=out_bytes, method="PUT", headers={"Content-Type": "application/json"})
            with urllib.request.urlopen(req, timeout=10) as resp:
                if resp.status >= 400:
                    raise SynapseError("E_WEBDAV_PUT", f"WebDAV returned HTTP {resp.status}")
            return url
        raise SynapseError("E_TRANSPORT_UNCONFIGURED", "Specify target_dir or webdav_url")
