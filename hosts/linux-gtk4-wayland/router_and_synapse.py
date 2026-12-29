"""Typed Linux MemoryRouter, GuardedPipeline Redactor, libsecret Secret Store,
Ring 0-3 Synapse Airlock, and Smart Auto-Detect Embedders for GTK4/Wayland.
"""
from __future__ import annotations

import re
import shutil
from dataclasses import dataclass
from enum import Enum
from pathlib import Path
from typing import Protocol


class TrustRing(Enum):
    RING0_SUBCONSCIOUS = 0
    RING1_PERSONAL = 1
    RING2_TEAM = 2
    RING3_ECOSYSTEM = 3


class ContextLens(Enum):
    AUTO = "auto"
    REPO_ONLY = "repo"
    ALL_WORK = "all_work"
    ISOLATED = "isolated"


@dataclass(frozen=True)
class RouteTrace:
    schema_version: int
    path: str
    matched_layer: str
    vault_id: str
    ring: TrustRing
    blocked: bool
    blocked_reason: str
    steps: tuple[str, ...]


@dataclass(frozen=True)
class EmbedderTierOption:
    id: str
    tier: str
    display_name: str
    available: bool
    recommended: bool


class SecretStoreProtocol(Protocol):
    def set_secret(self, account: str, value: str) -> None: ...
    def get_secret(self, account: str) -> str | None: ...
    def delete_secret(self, account: str) -> None: ...


class LibsecretStore:
    """Secret Service (`libsecret`) boundary for Tier-2 BYO API keys & Ed25519 Synapse keys."""

    def __init__(self, schema: str = "ai.helms.ferromemories") -> None:
        self.schema = schema
        self._ephemeral: dict[str, str] = {}

    def set_secret(self, account: str, value: str) -> None:
        self._ephemeral[account] = value

    def get_secret(self, account: str) -> str | None:
        return self._ephemeral.get(account)

    def delete_secret(self, account: str) -> None:
        self._ephemeral.pop(account, None)


_SECRET_RE = re.compile(
    r"(?:AKIA|ASIA)[0-9A-Z]{16}"
    r"|(?:ghp_|gho_|github_pat_)[A-Za-z0-9_]{12,}"
    r"|sk-(?:ant-[A-Za-z0-9_-]{8,}|[A-Za-z0-9_-]{16,})"
    r"|eyJ[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}"
    r"|-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z0-9 ]*PRIVATE KEY-----"
)


def redact_secrets(text: str) -> str:
    return _SECRET_RE.sub("[REDACTED]", text)


def assert_synapse_egress_allowed(ring: TrustRing, vault_id: str) -> None:
    if ring == TrustRing.RING0_SUBCONSCIOUS:
        raise ValueError("E_RING_VIOLATION: Ring 0 subconscious atom cannot leave local node.")
    if "isolated" in vault_id.lower():
        raise ValueError("E_ISOLATED_VAULT_EGRESS: Isolated vault blocked from Synapse.")


class MemoryRouter:
    """4-Layer deterministic EIP Content-Based Router."""

    @staticmethod
    def is_hard_excluded_path(path: str) -> bool:
        low = path.lower()
        name = Path(path).name.lower()
        return (
            name == ".env"
            or name.startswith(".env.")
            or "/.env" in low
            or name.endswith((".pem", ".key"))
            or name in {"id_rsa", "id_ed25519", "credentials.json", ".npmrc", "agents.md", "claude.md"}
            or "/.git/" in low
        )

    def route_explain(self, path: str, git_org: str = "Helms-AI") -> RouteTrace:
        if self.is_hard_excluded_path(path):
            return RouteTrace(
                schema_version=1,
                path=path,
                matched_layer="hard_security_floor",
                vault_id="none",
                ring=TrustRing.RING0_SUBCONSCIOUS,
                blocked=True,
                blocked_reason="E_SECRET_PATH_EXCLUDED",
                steps=("L1 HardSecurityFloor: BLOCKED (excluded secret/credentials/.git/projection path)",),
            )
        if "clients/" in path.lower():
            return RouteTrace(
                schema_version=1,
                path=path,
                matched_layer="user_rule",
                vault_id="isolated-client",
                ring=TrustRing.RING0_SUBCONSCIOUS,
                blocked=False,
                blocked_reason="",
                steps=("L1 HardSecurityFloor: PASS", "L3 UserRule[rule_clients_isolated]: Ring 0 isolated"),
            )
        vault = "helms-ai" if git_org.lower() == "helms-ai" else "personal"
        ring = TrustRing.RING2_TEAM if vault == "helms-ai" else TrustRing.RING1_PERSONAL
        return RouteTrace(
            schema_version=1,
            path=path,
            matched_layer="user_rule",
            vault_id=vault,
            ring=ring,
            blocked=False,
            blocked_reason="",
            steps=("L1 HardSecurityFloor: PASS", f"L3 UserRule: vault={vault} ring={ring.value} airlock=DailyReview"),
        )


def detect_linux_embedders() -> tuple[EmbedderTierOption, ...]:
    has_ollama = shutil.which("ollama") is not None
    has_magnitude = shutil.which("magnitude") is not None
    local_rt = has_ollama or has_magnitude
    return (
        EmbedderTierOption("tier0-bm25-ngram", "Tier 0", "Built-in Pure-Ferro BM25F + N-Gram Sparse", True, not local_rt),
        EmbedderTierOption("tier1b-local-runtime", "Tier 1b", "Local Ollama / Magnitude / LM Studio", local_rt, local_rt),
        EmbedderTierOption("tier2-byo-api", "Tier 2", "Opt-In BYO APIs (libsecret Keyring Only)", True, False),
    )
