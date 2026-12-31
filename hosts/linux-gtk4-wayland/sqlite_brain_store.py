#!/usr/bin/env python3
"""FerroMemories Linux — ACID SQLite WAL + FTS5 Brain Store, Redactor, Router & Git Freshness.

Matches the macOS `SQLiteBrainStore.swift` schema column-for-column (`~/.ferro-memories/brain.db`).
Zero seeded/demo data by default. Zero secret bytes persisted.
"""
from __future__ import annotations

import fnmatch
import hashlib
import json
import math
import os
import re
import sqlite3
import subprocess
import time
import tomllib
from dataclasses import dataclass, field
from enum import Enum
from pathlib import Path
from typing import Optional

CONTRACT_ID: str = "@ferro/memories@1"
SYNAPSE_CONTRACT_ID: str = "@ferro/synapse-transport@1"
VERSION: str = "0.2.0"


class AtomKind(str, Enum):
    DECISION = "Decision"
    GOTCHA = "Gotcha"
    FIX_PLAYBOOK = "FixPlaybook"
    ARCHITECTURE = "Architecture"
    PREFERENCE = "Preference"
    OPEN_THREAD = "OpenThread"


class TrustRing(int, Enum):
    RING0_SUBCONSCIOUS = 0
    RING1_PERSONAL = 1
    RING2_TEAM = 2
    RING3_ECOSYSTEM = 3


class FreshnessState(str, Enum):
    FRESH = "fresh"
    AGED = "aged"
    DRIFTED = "drifted"
    ORPHANED = "orphaned"


class AirlockMode(str, Enum):
    LOCAL_ONLY = "LocalOnly"
    DAILY_REVIEW = "DailyReview"
    AUTO_VERIFIED_FIX = "AutoVerifiedFix"
    BLOCKED = "Blocked"


class TrustTier(str, Enum):
    SELF_AUTHORED = "self"
    CODEOWNERS = "codeowners"
    CORROBORATED = "corroborated"
    SINGLE_PEER = "peer"
    EXTERNAL_PACK = "external_pack"


class ContextLens(str, Enum):
    AUTO = "auto"
    REPO_ONLY = "repo"
    VAULT = "vault"
    ALL_WORK = "all_work"
    ISOLATED = "isolated"


TRUST_WEIGHTS: dict[TrustTier, float] = {
    TrustTier.SELF_AUTHORED: 1.00,
    TrustTier.CODEOWNERS: 0.90,
    TrustTier.CORROBORATED: 0.82,
    TrustTier.SINGLE_PEER: 0.68,
    TrustTier.EXTERNAL_PACK: 0.55,
}

FRESHNESS_WEIGHTS: dict[FreshnessState, float] = {
    FreshnessState.FRESH: 1.00,
    FreshnessState.AGED: 0.75,
    FreshnessState.DRIFTED: 0.35,
    FreshnessState.ORPHANED: 0.05,
}


@dataclass(frozen=True)
class RedactionOutcome:
    text: str
    count: int
    labels: tuple[str, ...] = ()


@dataclass
class MemoryAtom:
    id: str
    kind: AtomKind
    title: str
    summary: str
    body: str = ""
    vault_id: str = "personal"
    ring: TrustRing = TrustRing.RING1_PERSONAL
    harness_id: str = "cli"
    repo_slug: str = ""
    valid_as_of_commit: str = ""
    cited_paths: list[str] = field(default_factory=list)
    error_sig: str = ""
    confidence: float = 0.92
    synaptic_weight: float = 0.75
    recall_count: int = 0
    pinned: bool = False
    corroboration_count: int = 0
    trust_tier: TrustTier = TrustTier.SELF_AUTHORED
    superseded_by: Optional[str] = None
    freshness: FreshnessState = FreshnessState.FRESH
    drifted_file_count: int = 0
    created_at: float = field(default_factory=time.time)
    last_recalled_at: float = field(default_factory=time.time)
    content_hash: str = ""

    def __post_init__(self) -> None:
        if not self.content_hash:
            self.content_hash = compute_content_hash(self.kind.value, self.title, self.summary)

    @property
    def freshness_label(self) -> str:
        if self.freshness == FreshnessState.DRIFTED:
            return f"drifted({max(1, self.drifted_file_count)})"
        return self.freshness.value

    @property
    def card_tokens(self) -> int:
        cited = " ".join(self.cited_paths)
        return 14 + estimate_tokens(self.title) + estimate_tokens(self.summary) + estimate_tokens(cited)

    def to_compact_dict(self) -> dict[str, object]:
        return {
            "id": self.id,
            "content_hash": self.content_hash,
            "kind": self.kind.value,
            "title": self.title,
            "summary": self.summary,
            "vault_id": self.vault_id,
            "ring": int(self.ring),
            "harness_id": self.harness_id,
            "repo_slug": self.repo_slug,
            "valid_as_of_commit": self.valid_as_of_commit,
            "cited_paths": list(self.cited_paths),
            "error_sig": self.error_sig,
            "freshness": self.freshness_label,
            "trust_tier": self.trust_tier.value,
            "synaptic_weight": round(self.synaptic_weight, 4),
            "recall_count": self.recall_count,
            "pinned": self.pinned,
            "superseded_by": self.superseded_by,
            "token_estimate": self.card_tokens,
        }

    def to_full_dict(self) -> dict[str, object]:
        d = self.to_compact_dict()
        d["body"] = self.body
        d["confidence"] = round(self.confidence, 4)
        d["corroboration_count"] = self.corroboration_count
        d["created_at"] = self.created_at
        d["last_recalled_at"] = self.last_recalled_at
        return d


@dataclass(frozen=True)
class GraphEdge:
    id: str
    from_id: str
    to_id: str
    relation: str
    weight: float = 1.0
    created_at: float = field(default_factory=time.time)


@dataclass(frozen=True)
class EpisodicTurn:
    id: str
    harness_id: str
    repo_slug: str
    title: str
    raw_output: str
    verified_fix: bool = False
    error_sig: str = ""
    cited_path: str = ""
    byte_offset: int = 0
    timestamp: float = field(default_factory=time.time)


@dataclass(frozen=True)
class IngestEvent:
    id: str
    harness_id: str
    source_path: str
    repo_slug: str
    lines_read: int
    bytes_read: int
    episodes_count: int
    fixes_promoted: int
    noise_stripped: int
    duplicates_folded: int
    byte_offset: int
    latency_ms: float
    timestamp: float = field(default_factory=time.time)


@dataclass(frozen=True)
class DeadLetterRecord:
    id: str
    reason: str
    atom_id: str
    detail: str
    timestamp: float = field(default_factory=time.time)


@dataclass(frozen=True)
class RouteRule:
    id: str
    git_org: str = ""
    remote_url: str = ""
    path_glob: str = ""
    branch: str = ""
    harness: str = ""
    atom_kind: str = ""
    tag: str = ""
    vault_id: str = "personal"
    ring: TrustRing = TrustRing.RING1_PERSONAL
    retention_ttl_days: int = 90
    airlock_mode: AirlockMode = AirlockMode.DAILY_REVIEW
    isolated: bool = False

    def to_dict(self) -> dict[str, object]:
        return {
            "id": self.id,
            "git_org": self.git_org,
            "remote_url": self.remote_url,
            "path_glob": self.path_glob,
            "branch": self.branch,
            "harness": self.harness,
            "atom_kind": self.atom_kind,
            "tag": self.tag,
            "vault_id": self.vault_id,
            "ring": int(self.ring),
            "retention_ttl_days": self.retention_ttl_days,
            "airlock_mode": self.airlock_mode.value,
            "isolated": self.isolated,
        }

    @classmethod
    def from_dict(cls, data: dict[str, object]) -> "RouteRule":
        return cls(
            id=str(data.get("id", "rule")),
            git_org=str(data.get("git_org", "")),
            remote_url=str(data.get("remote_url", "")),
            path_glob=str(data.get("path_glob", data.get("path_contains", ""))),
            branch=str(data.get("branch", "")),
            harness=str(data.get("harness", "")),
            atom_kind=str(data.get("atom_kind", "")),
            tag=str(data.get("tag", "")),
            vault_id=str(data.get("vault_id", "personal")),
            ring=TrustRing(min(3, max(0, int(data.get("ring", 1))))),
            retention_ttl_days=int(data.get("retention_ttl_days", 90)),
            airlock_mode=AirlockMode(str(data.get("airlock_mode", AirlockMode.DAILY_REVIEW.value))),
            isolated=bool(data.get("isolated", False)),
        )


@dataclass(frozen=True)
class RepoPolicy:
    repo_match: str
    default_vault: str = "personal"
    max_ring: TrustRing = TrustRing.RING2_TEAM
    synapse_channel: str = ""
    ignore_globs: tuple[str, ...] = ()

    def to_dict(self) -> dict[str, object]:
        return {
            "repo_match": self.repo_match,
            "default_vault": self.default_vault,
            "max_ring": int(self.max_ring),
            "synapse_channel": self.synapse_channel,
            "ignore_globs": list(self.ignore_globs),
        }

    @classmethod
    def from_dict(cls, data: dict[str, object]) -> "RepoPolicy":
        return cls(
            repo_match=str(data.get("repo_match", "")),
            default_vault=str(data.get("default_vault", "personal")),
            max_ring=TrustRing(min(3, max(0, int(data.get("max_ring", 2))))),
            synapse_channel=str(data.get("synapse_channel", "")),
            ignore_globs=tuple(str(g) for g in data.get("ignore_globs", []) if isinstance(g, str)),
        )


@dataclass(frozen=True)
class RouteTrace:
    path: str
    matched_layer: str
    matched_rule_id: str
    vault_id: str
    ring: TrustRing
    retention_ttl_days: int
    airlock_mode: AirlockMode
    blocked: bool
    blocked_reason: str
    steps: tuple[str, ...]
    schema_version: int = 1

    def to_dict(self) -> dict[str, object]:
        return {
            "schema_version": self.schema_version,
            "path": self.path,
            "matched_layer": self.matched_layer,
            "matched_rule_id": self.matched_rule_id,
            "vault_id": self.vault_id,
            "ring": int(self.ring),
            "retention_ttl_days": self.retention_ttl_days,
            "airlock_mode": self.airlock_mode.value,
            "blocked": self.blocked,
            "blocked_reason": self.blocked_reason,
            "steps": list(self.steps),
        }


@dataclass(frozen=True)
class WorkingContext:
    repo_slug: str = ""
    repo_root: str = ""
    branch: str = ""
    head_commit: str = ""
    remote_url: str = ""
    active_file: str = ""
    active_error_sig: str = ""
    codeowners: tuple[str, ...] = ()


@dataclass(frozen=True)
class ScoreBreakdown:
    bm25: float
    vector: float
    graph: float
    freshness: float
    trust: float
    rrf: float

    def to_dict(self) -> dict[str, float]:
        return {
            "bm25": round(self.bm25, 4),
            "vector": round(self.vector, 4),
            "graph": round(self.graph, 4),
            "freshness": round(self.freshness, 4),
            "trust": round(self.trust, 4),
            "rrf": round(self.rrf, 4),
        }


@dataclass(frozen=True)
class SearchHit:
    atom: MemoryAtom
    scores: ScoreBreakdown
    card_tokens: int
    freshness: str
    source_attribution: str

    def to_dict(self) -> dict[str, object]:
        return {
            "card_tokens": self.card_tokens,
            "freshness": self.freshness,
            "source_attribution": self.source_attribution,
            "scores": self.scores.to_dict(),
            "atom": self.atom.to_compact_dict(),
        }


@dataclass(frozen=True)
class SearchResponse:
    query: str
    lens: str
    budget_tokens: int
    used_tokens: int
    truncated_cards: int
    omitted_count: int
    latency_ms: float
    hits: tuple[SearchHit, ...]
    schema_version: int = 1
    contract_id: str = CONTRACT_ID

    def to_dict(self) -> dict[str, object]:
        return {
            "schema_version": self.schema_version,
            "contract_id": self.contract_id,
            "query": self.query,
            "lens": self.lens,
            "budget_tokens": self.budget_tokens,
            "used_tokens": self.used_tokens,
            "truncated_cards": self.truncated_cards,
            "omitted_count": self.omitted_count,
            "latency_ms": round(self.latency_ms, 3),
            "hits": [h.to_dict() for h in self.hits],
        }


@dataclass(frozen=True)
class SleepReport:
    episodes_ingested: int
    noise_lines_stripped: int
    duplicates_folded: int
    atoms_promoted: int
    atoms_pruned: int
    airlock_staged: int = 0


def estimate_tokens(text: str) -> int:
    n = len(text)
    return 0 if n == 0 else (n + 3) // 4


def compute_content_hash(kind: str, title: str, summary: str) -> str:
    raw = f"{kind}|{title}|{summary}".encode("utf-8")
    digest = hashlib.blake2b(raw, digest_size=32).hexdigest()
    return f"blake2b:{digest}"


_TOKEN_RE = re.compile(r"[A-Za-z0-9_.\-/]+")


def tokenize_code(text: str) -> list[str]:
    out: list[str] = []
    for tok in _TOKEN_RE.findall(text.lower()):
        if len(tok) >= 2:
            out.append(tok)
            for part in re.split(r"[_.\-/]+", tok):
                if len(part) >= 2 and part != tok:
                    out.append(part)
    return out


def _char_ngrams_vec(text: str, dims: int = 128) -> list[float]:
    low = text.lower()
    vec = [0.0] * dims
    if len(low) < 3:
        for ch in low:
            vec[ord(ch) % dims] += 1.0
    else:
        for i in range(len(low) - 2):
            gram = low[i : i + 3]
            h = int.from_bytes(hashlib.blake2b(gram.encode("utf-8"), digest_size=4).digest(), "little")
            sign = 1.0 if (h & 0x80000000) == 0 else -1.0
            vec[h % dims] += sign
    norm = math.sqrt(sum(v * v for v in vec))
    return [v / norm for v in vec] if norm > 0.0 else vec


def _cosine(a: list[float], b: list[float]) -> float:
    return sum(x * y for x, y in zip(a, b))


# ---- Expanded Fail-Closed RedactorChain (Zero Secret Bytes Invariant) ----

_REDACT_PATTERNS: tuple[tuple[str, re.Pattern[str], str], ...] = (
    ("PEM_KEY", re.compile(r"-----BEGIN [A-Z0-9 ]+-----.*?-----END [A-Z0-9 ]+-----", re.DOTALL), "[REDACTED:PEM_KEY]"),
    ("GCP_KEY", re.compile(r'("private_key"\s*:\s*)"(?!\[REDACTED:GCP_KEY\])[^"]+"'), r'\1"[REDACTED:GCP_KEY]"'),
    ("DB_CREDS", re.compile(r"((?:postgres|postgresql|mysql|mongodb\+srv|mongodb|redis)://)(?!\[REDACTED:DB_CREDS\]@)[^\s\"'@]+@"), r"\1[REDACTED:DB_CREDS]@"),
    ("AWS_KEY", re.compile(r"\b(?:AKIA|ASIA)[A-Z0-9]{8,}\b"), "[REDACTED:AWS_KEY]"),
    ("AWS_SECRET", re.compile(r"(?i)(aws_secret_access_key\s*[:=]\s*['\"]?)(?!\[REDACTED:)[A-Za-z0-9/+=]{20,}(['\"]?)"), r"\1[REDACTED:AWS_SECRET]\2"),
    ("GH_TOKEN", re.compile(r"\b(?:github_pat_[A-Za-z0-9_]{12,}|gh[po]_[A-Za-z0-9]{12,})\b"), "[REDACTED:GH_TOKEN]"),
    ("STRIPE_KEY", re.compile(r"\b(?:sk_live_|rk_live_)[A-Za-z0-9]{8,}\b"), "[REDACTED:STRIPE_KEY]"),
    ("STRIPE_WEBHOOK", re.compile(r"\bwhsec_[A-Za-z0-9]{8,}\b"), "[REDACTED:STRIPE_WEBHOOK]"),
    ("SLACK_TOKEN", re.compile(r"\bxox[baprs]-[A-Za-z0-9\-]{8,}\b"), "[REDACTED:SLACK_TOKEN]"),
    ("API_KEY", re.compile(r"\bsk-(?:ant-)?[A-Za-z0-9\-_]{8,}\b"), "[REDACTED:API_KEY]"),
    ("JWT", re.compile(r"\beyJ[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]*\b"), "[REDACTED:JWT]"),
    ("BEARER", re.compile(r"(Bearer\s+)(?!\[REDACTED:TOKEN\])[A-Za-z0-9._\-+/=]{8,}"), r"\1[REDACTED:TOKEN]"),
    ("NETRC_PASS", re.compile(r"(?im)(\bmachine\s+\S+.*?\bpassword\s+)(?!\[REDACTED:NETRC_PASS\])\S+"), r"\1[REDACTED:NETRC_PASS]"),
)

_HIGH_ENTROPY_ASSIGN_RE = re.compile(
    r"(?i)\b(token|secret|password|api_key|apikey|access_key)\s*([:=])\s*(['\"]?)([A-Za-z0-9+/=_\-]{18,})(\3)"
)


def _shannon_entropy(s: str) -> float:
    if not s:
        return 0.0
    counts: dict[str, int] = {}
    for ch in s:
        counts[ch] = counts.get(ch, 0) + 1
    n = float(len(s))
    return -sum((c / n) * math.log2(c / n) for c in counts.values())


class RedactorChain:
    """Fail-closed Hard Security Floor secret/PII redactor. Cannot be disabled."""

    @staticmethod
    def redact_text(text: str) -> RedactionOutcome:
        if not text:
            return RedactionOutcome(text="", count=0)
        out = text
        total = 0
        labels: list[str] = []
        for label, pat, repl in _REDACT_PATTERNS:
            out, n = pat.subn(repl, out)
            if n > 0:
                total += n
                labels.append(label)

        def _entropy_sub(m: re.Match[str]) -> str:
            nonlocal total
            val = m.group(4)
            if val.startswith("[REDACTED:") or _shannon_entropy(val) < 3.5:
                return m.group(0)
            total += 1
            if "HIGH_ENTROPY" not in labels:
                labels.append("HIGH_ENTROPY")
            return f"{m.group(1)}{m.group(2)}{m.group(3)}[REDACTED:HIGH_ENTROPY]{m.group(5)}"

        out = _HIGH_ENTROPY_ASSIGN_RE.sub(_entropy_sub, out)
        return RedactionOutcome(text=out, count=total, labels=tuple(labels))

    @staticmethod
    def has_secret_pattern(text: str) -> bool:
        return RedactorChain.redact_text(text).count > 0


# ---- Path Generalization & Hard Security Floor ----

def generalize_local_path(raw: str, repo_slug: str = "") -> str:
    p = raw
    if repo_slug:
        needle = f"/{repo_slug}/"
        if needle in p:
            return p.split(needle, 1)[1]
        if "/" in repo_slug:
            leaf = repo_slug.split("/", 1)[1]
            lneedle = f"/{leaf}/"
            if lneedle in p:
                return p.split(lneedle, 1)[1]
    for prefix in ("/Users/", "/home/"):
        if p.startswith(prefix):
            rest = p[len(prefix) :]
            if "/" in rest:
                return rest.split("/", 1)[1]
    return p


def generalize_text_paths(text: str, repo_slug: str = "") -> str:
    return re.sub(
        r"/(?:Users|home)/[^\s\"')]+",
        lambda m: generalize_local_path(m.group(0), repo_slug),
        text,
    )


def _glob_match(path: str, pattern: str) -> bool:
    norm_p = path.replace("\\", "/").lstrip("./")
    norm_pat = pattern.replace("\\", "/").lstrip("./")
    if not norm_pat:
        return True
    if norm_pat.endswith("/"):
        return norm_pat in norm_p or norm_p.startswith(norm_pat)
    if "**" in norm_pat:
        regex = "^" + re.escape(norm_pat).replace(r"\*\*/", "(?:.*/)?").replace(r"\*\*", ".*").replace(r"\*", "[^/]*").replace(r"\?", ".") + "$"
        return re.match(regex, norm_p) is not None
    if "*" not in norm_pat and "?" not in norm_pat:
        return norm_pat in norm_p
    return fnmatch.fnmatch(norm_p, norm_pat) or fnmatch.fnmatch(Path(norm_p).name, norm_pat)


def is_hard_excluded_path(path: str) -> bool:
    norm = path.replace("\\", "/")
    name = Path(norm).name
    if name == ".env" or name.startswith(".env.") or "/.env" in norm:
        return True
    if norm.endswith((".pem", ".key", ".p12", ".pfx")) or "id_rsa" in norm or "id_ed25519" in norm:
        return True
    if norm.startswith(".git/") or "/.git/" in norm:
        return True
    if any(tok in norm for tok in ("credentials.json", ".npmrc", ".netrc", ".aws/credentials", ".kube/config", "service-account")):
        return True
    if name in ("AGENTS.md", "CLAUDE.md") or "/.claude/rules/" in norm or "/.agents/rules/" in norm:
        return True
    return False


def is_isolated_vault_id(vault_id: str) -> bool:
    return "isolated" in vault_id.lower()


def load_toml_policy(repo_root: Path) -> tuple[Optional[RepoPolicy], list[RouteRule]]:
    toml_path = repo_root / ".ferro-memories.toml"
    ignore_path = repo_root / ".memoriesignore"
    ignore_globs: list[str] = []
    if ignore_path.is_file():
        for raw in ignore_path.read_text(encoding="utf-8", errors="ignore").splitlines():
            line = raw.strip()
            if line and not line.startswith("#"):
                ignore_globs.append(line)

    policy: Optional[RepoPolicy] = None
    rules: list[RouteRule] = []
    if toml_path.is_file():
        data = tomllib.loads(toml_path.read_text(encoding="utf-8"))
        t_ignores = data.get("ignore_globs", [])
        if isinstance(t_ignores, list):
            ignore_globs.extend(str(x) for x in t_ignores)
        policy = RepoPolicy(
            repo_match="",
            default_vault=str(data.get("default_vault", "personal")),
            max_ring=TrustRing(min(3, max(0, int(data.get("max_ring", 2))))),
            synapse_channel=str(data.get("synapse_channel", "")),
            ignore_globs=tuple(dict.fromkeys(ignore_globs)),
        )
        raw_rules = data.get("rules", [])
        if isinstance(raw_rules, list):
            for idx, item in enumerate(raw_rules):
                if isinstance(item, dict):
                    item_copy = dict(item)
                    item_copy.setdefault("id", f"toml_rule_{idx}")
                    rules.append(RouteRule.from_dict(item_copy))
    elif ignore_globs:
        policy = RepoPolicy(repo_match="", ignore_globs=tuple(ignore_globs))
    return policy, rules


# ---- Real Git Freshness & WorkingContext Engine ----

def _run_git(repo_root: Path, *args: str) -> Optional[str]:
    try:
        r = subprocess.run(
            ["git", "-C", str(repo_root), *args],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
        if r.returncode != 0:
            return None
        return r.stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return None


def parse_codeowners(repo_root: Path) -> tuple[str, ...]:
    for rel in ("CODEOWNERS", ".github/CODEOWNERS", "docs/CODEOWNERS"):
        p = repo_root / rel
        if p.is_file():
            patterns: list[str] = []
            for raw in p.read_text(encoding="utf-8", errors="ignore").splitlines():
                line = raw.strip()
                if line and not line.startswith("#"):
                    patterns.append(line.split()[0])
            return tuple(patterns)
    return ()


def detect_live_working_context(repo_root: Path) -> WorkingContext:
    root_str = _run_git(repo_root, "rev-parse", "--show-toplevel") or str(repo_root)
    root = Path(root_str)
    head = _run_git(root, "rev-parse", "--short", "HEAD") or ""
    branch = _run_git(root, "rev-parse", "--abbrev-ref", "HEAD") or ""
    remote = _run_git(root, "remote", "get-url", "origin") or ""
    repo_slug = root.name
    if remote:
        m = re.search(r"[:/]([^/]+/[^/]+?)(?:\.git)?$", remote)
        if m:
            repo_slug = m.group(1)
    return WorkingContext(
        repo_slug=repo_slug,
        repo_root=str(root),
        branch=branch,
        head_commit=head,
        remote_url=remote,
        codeowners=parse_codeowners(root),
    )


# ---- 4-Layer EIP Content-Based MemoryRouter ----

class MemoryRouter:
    def __init__(
        self,
        repo_policies: Optional[list[RepoPolicy]] = None,
        user_rules: Optional[list[RouteRule]] = None,
    ) -> None:
        self.repo_policies: list[RepoPolicy] = list(repo_policies) if repo_policies is not None else []
        self.user_rules: list[RouteRule] = list(user_rules) if user_rules is not None else []

    def route_explain(
        self,
        path: str,
        git_org: str = "",
        remote_url: str = "",
        branch: str = "",
        harness: str = "",
        atom_kind: str = "",
        tag: str = "",
    ) -> RouteTrace:
        steps: list[str] = []
        if is_hard_excluded_path(path):
            steps.append("L1 HardSecurityFloor: BLOCKED (excluded secret/credentials/.git/projection path)")
            return RouteTrace(
                path=path,
                matched_layer="hard_security_floor",
                matched_rule_id="floor_secret_path",
                vault_id="none",
                ring=TrustRing.RING0_SUBCONSCIOUS,
                retention_ttl_days=0,
                airlock_mode=AirlockMode.BLOCKED,
                blocked=True,
                blocked_reason="E_SECRET_PATH_EXCLUDED",
                steps=tuple(steps),
            )
        steps.append("L1 HardSecurityFloor: PASS")

        matched_layer = "default"
        matched_rule_id = "default_local"
        vault_id = "personal"
        ring = TrustRing.RING1_PERSONAL
        max_ring = TrustRing.RING3_ECOSYSTEM
        ttl = 90
        airlock = AirlockMode.DAILY_REVIEW

        for pol in self.repo_policies:
            if not pol.repo_match or pol.repo_match in path or pol.repo_match in remote_url:
                for ig in pol.ignore_globs:
                    if _glob_match(path, ig):
                        steps.append(f"L2 .memoriesignore: BLOCKED by {ig}")
                        return RouteTrace(
                            path=path,
                            matched_layer="in_repo_policy",
                            matched_rule_id=f"ignore:{ig}",
                            vault_id="none",
                            ring=TrustRing.RING0_SUBCONSCIOUS,
                            retention_ttl_days=0,
                            airlock_mode=AirlockMode.BLOCKED,
                            blocked=True,
                            blocked_reason="E_REPO_IGNORED",
                            steps=tuple(steps),
                        )
                matched_layer = "in_repo_policy"
                matched_rule_id = ".ferro-memories.toml"
                vault_id = pol.default_vault
                max_ring = pol.max_ring
                ring = min(ring, max_ring)
                steps.append(f"L2 .ferro-memories.toml: vault={vault_id} max_ring={int(max_ring)}")
                break

        for r in self.user_rules:
            if r.git_org and r.git_org != git_org:
                continue
            if r.remote_url and r.remote_url not in remote_url:
                continue
            if r.path_glob and not _glob_match(path, r.path_glob):
                continue
            if r.branch and r.branch != branch:
                continue
            if r.harness and r.harness != harness:
                continue
            if r.atom_kind and r.atom_kind != atom_kind:
                continue
            if r.tag and r.tag != tag:
                continue
            matched_layer = "user_rule"
            matched_rule_id = r.id
            vault_id = r.vault_id
            ring = TrustRing(min(int(r.ring), int(max_ring)))
            ttl = r.retention_ttl_days
            airlock = r.airlock_mode
            steps.append(f"L3 UserRule[{r.id}]: vault={vault_id} ring={int(ring)} airlock={airlock.value}")
            break

        iso = is_isolated_vault_id(vault_id)
        steps.append(f"L4 LensCheck: isolated={str(iso).lower()}")
        return RouteTrace(
            path=path,
            matched_layer=matched_layer,
            matched_rule_id=matched_rule_id,
            vault_id=vault_id,
            ring=ring,
            retention_ttl_days=ttl,
            airlock_mode=airlock,
            blocked=False,
            blocked_reason="",
            steps=tuple(steps),
        )

    @staticmethod
    def atom_visible_in_lens(atom: MemoryAtom, lens: str, active_vault: str = "", active_repo: str = "") -> bool:
        iso = is_isolated_vault_id(atom.vault_id)
        if lens == ContextLens.ISOLATED.value:
            return atom.vault_id == active_vault if active_vault else iso
        if iso:
            return False
        if lens == ContextLens.REPO_ONLY.value:
            return bool(active_repo) and atom.repo_slug == active_repo
        if lens == ContextLens.VAULT.value:
            return atom.vault_id == active_vault
        if lens == ContextLens.ALL_WORK.value:
            return atom.vault_id != "personal"
        return True


def graduate_atom_to_rulebook_md(atom: MemoryAtom) -> str:
    paths_yaml = json.dumps(atom.cited_paths) if atom.cited_paths else '["**/*"]'
    desc = atom.title.replace('"', "'")
    return (
        "---\n"
        f'description: "{desc}"\n'
        "mode: model_decision\n"
        f"paths: {paths_yaml}\n"
        "priority: 70\n"
        f"source_atom_id: {atom.id}\n"
        "---\n\n"
        f"# {atom.title}\n\n"
        f"{atom.summary}\n\n"
        f"{atom.body}\n"
    ).strip() + "\n"


# ---- ACID Multi-Process SQLite WAL + FTS5 BrainStore ----

def default_db_path() -> Path:
    return Path.home() / ".ferro-memories" / "brain.db"


class SQLiteBrainStore:
    """Thread/process-safe SQLite WAL + FTS5 store matching macOS schema exactly."""

    def __init__(self, db_path: Optional[Path | str] = None) -> None:
        if db_path is None:
            self.db_path: Optional[Path] = default_db_path()
            self.db_path.parent.mkdir(parents=True, exist_ok=True)
            conn_str = str(self.db_path)
        elif str(db_path) == ":memory:":
            self.db_path = None
            conn_str = ":memory:"
        else:
            self.db_path = Path(db_path)
            self.db_path.parent.mkdir(parents=True, exist_ok=True)
            conn_str = str(self.db_path)

        self._conn = sqlite3.connect(conn_str, timeout=5.0, check_same_thread=False)
        self._conn.row_factory = sqlite3.Row
        self._conn.execute("PRAGMA busy_timeout = 5000;")
        self._conn.execute("PRAGMA foreign_keys = ON;")
        if self.db_path is not None:
            self._conn.execute("PRAGMA journal_mode = WAL;")
            self._conn.execute("PRAGMA synchronous = NORMAL;")
        self._migrate()
        self._vec_cache: dict[str, list[float]] = {}

    def close(self) -> None:
        self._conn.close()

    def _migrate(self) -> None:
        self._conn.executescript(
            f"""
            CREATE TABLE IF NOT EXISTS schema_migrations (
                version INTEGER PRIMARY KEY,
                applied_at REAL NOT NULL
            );
            CREATE TABLE IF NOT EXISTS atoms (
                id TEXT PRIMARY KEY,
                content_hash TEXT NOT NULL,
                kind TEXT NOT NULL,
                title TEXT NOT NULL,
                summary TEXT NOT NULL,
                body TEXT NOT NULL,
                vault_id TEXT NOT NULL,
                ring INTEGER NOT NULL,
                harness_id TEXT NOT NULL,
                repo_slug TEXT NOT NULL,
                valid_as_of_commit TEXT NOT NULL,
                cited_paths_json TEXT NOT NULL,
                error_sig TEXT NOT NULL,
                confidence REAL NOT NULL,
                synaptic_weight REAL NOT NULL,
                recall_count INTEGER NOT NULL,
                pinned INTEGER NOT NULL,
                corroboration_count INTEGER NOT NULL,
                trust_tier TEXT NOT NULL,
                superseded_by TEXT,
                freshness TEXT NOT NULL,
                drifted_file_count INTEGER NOT NULL,
                created_at REAL NOT NULL,
                last_recalled_at REAL NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_atoms_vault ON atoms(vault_id);
            CREATE INDEX IF NOT EXISTS idx_atoms_repo ON atoms(repo_slug);
            CREATE INDEX IF NOT EXISTS idx_atoms_hash ON atoms(content_hash);
            CREATE INDEX IF NOT EXISTS idx_atoms_freshness ON atoms(freshness);

            CREATE VIRTUAL TABLE IF NOT EXISTS atoms_fts USING fts5(
                id UNINDEXED,
                title,
                summary,
                body,
                error_sig,
                cited_paths,
                tokenize = "unicode61 tokenchars '_.-/'"
            );

            CREATE TABLE IF NOT EXISTS atom_vectors (
                atom_id TEXT NOT NULL,
                embedder_id TEXT NOT NULL,
                dims INTEGER NOT NULL,
                quantization TEXT NOT NULL,
                blob BLOB NOT NULL,
                scale REAL NOT NULL,
                updated_at REAL NOT NULL,
                PRIMARY KEY (atom_id, embedder_id),
                FOREIGN KEY (atom_id) REFERENCES atoms(id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS graph_edges (
                id TEXT PRIMARY KEY,
                from_id TEXT NOT NULL,
                to_id TEXT NOT NULL,
                relation TEXT NOT NULL,
                weight REAL NOT NULL,
                created_at REAL NOT NULL,
                UNIQUE(from_id, to_id, relation)
            );
            CREATE INDEX IF NOT EXISTS idx_edges_from ON graph_edges(from_id);
            CREATE INDEX IF NOT EXISTS idx_edges_to ON graph_edges(to_id);

            CREATE TABLE IF NOT EXISTS episodes (
                id TEXT PRIMARY KEY,
                harness_id TEXT NOT NULL,
                repo_slug TEXT NOT NULL,
                title TEXT NOT NULL,
                raw_output TEXT NOT NULL,
                verified_fix INTEGER NOT NULL,
                error_sig TEXT NOT NULL,
                cited_path TEXT NOT NULL,
                byte_offset INTEGER NOT NULL,
                timestamp REAL NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_episodes_ts ON episodes(timestamp DESC);

            CREATE TABLE IF NOT EXISTS ingest_events (
                id TEXT PRIMARY KEY,
                harness_id TEXT NOT NULL,
                source_path TEXT NOT NULL,
                repo_slug TEXT NOT NULL,
                lines_read INTEGER NOT NULL,
                bytes_read INTEGER NOT NULL,
                episodes_count INTEGER NOT NULL,
                fixes_promoted INTEGER NOT NULL,
                noise_stripped INTEGER NOT NULL,
                duplicates_folded INTEGER NOT NULL,
                byte_offset INTEGER NOT NULL,
                latency_ms REAL NOT NULL,
                timestamp REAL NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_ingest_ts ON ingest_events(timestamp DESC);

            CREATE TABLE IF NOT EXISTS jsonl_cursors (
                path TEXT PRIMARY KEY,
                byte_offset INTEGER NOT NULL,
                harness_id TEXT NOT NULL,
                repo_slug TEXT NOT NULL,
                updated_at REAL NOT NULL
            );

            CREATE TABLE IF NOT EXISTS airlock_envelopes (
                atom_hash TEXT PRIMARY KEY,
                payload_json TEXT NOT NULL,
                approved INTEGER NOT NULL,
                created_at REAL NOT NULL
            );

            CREATE TABLE IF NOT EXISTS dead_letters (
                id TEXT PRIMARY KEY,
                reason TEXT NOT NULL,
                atom_id TEXT NOT NULL,
                detail TEXT NOT NULL,
                timestamp REAL NOT NULL
            );

            CREATE TABLE IF NOT EXISTS route_rules (
                id TEXT PRIMARY KEY,
                sort_order INTEGER NOT NULL,
                rule_json TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS repo_policies (
                repo_match TEXT PRIMARY KEY,
                policy_json TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS peers (
                id TEXT PRIMARY KEY,
                peer_json TEXT NOT NULL,
                updated_at REAL NOT NULL
            );

            CREATE TABLE IF NOT EXISTS kv_meta (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL,
                updated_at REAL NOT NULL
            );

            INSERT OR IGNORE INTO schema_migrations(version, applied_at) VALUES (1, {time.time()});
            """
        )
        self._conn.commit()

    def _row_to_atom(self, row: sqlite3.Row) -> MemoryAtom:
        return MemoryAtom(
            id=str(row["id"]),
            content_hash=str(row["content_hash"]),
            kind=AtomKind(str(row["kind"])),
            title=str(row["title"]),
            summary=str(row["summary"]),
            body=str(row["body"]),
            vault_id=str(row["vault_id"]),
            ring=TrustRing(int(row["ring"])),
            harness_id=str(row["harness_id"]),
            repo_slug=str(row["repo_slug"]),
            valid_as_of_commit=str(row["valid_as_of_commit"]),
            cited_paths=list(json.loads(str(row["cited_paths_json"]))),
            error_sig=str(row["error_sig"]),
            confidence=float(row["confidence"]),
            synaptic_weight=float(row["synaptic_weight"]),
            recall_count=int(row["recall_count"]),
            pinned=bool(row["pinned"]),
            corroboration_count=int(row["corroboration_count"]),
            trust_tier=TrustTier(str(row["trust_tier"])),
            superseded_by=str(row["superseded_by"]) if row["superseded_by"] is not None else None,
            freshness=FreshnessState(str(row["freshness"])),
            drifted_file_count=int(row["drifted_file_count"]),
            created_at=float(row["created_at"]),
            last_recalled_at=float(row["last_recalled_at"]),
        )

    def remember(self, atom: MemoryAtom) -> MemoryAtom:
        """Fail-closed GuardedPipeline ingestion: blocks excluded paths, redacts secrets, persists WAL + FTS5."""
        for cp in atom.cited_paths:
            if is_hard_excluded_path(cp):
                self.push_dead_letter("E_SECRET_PATH_EXCLUDED", atom.id, f"Blocked excluded path: {cp}")
                raise ValueError("E_SECRET_PATH_EXCLUDED")

        rt = RedactorChain.redact_text(atom.title)
        rs = RedactorChain.redact_text(atom.summary)
        rb = RedactorChain.redact_text(atom.body)
        re_sig = RedactorChain.redact_text(atom.error_sig)
        total_red = rt.count + rs.count + rb.count + re_sig.count
        if total_red > 0:
            self.increment_meta_int("redactions_applied", total_red)

        clean = MemoryAtom(
            id=atom.id,
            kind=atom.kind,
            title=rt.text,
            summary=rs.text,
            body=rb.text,
            vault_id=atom.vault_id,
            ring=atom.ring,
            harness_id=atom.harness_id,
            repo_slug=atom.repo_slug,
            valid_as_of_commit=atom.valid_as_of_commit,
            cited_paths=list(atom.cited_paths),
            error_sig=re_sig.text,
            confidence=atom.confidence,
            synaptic_weight=atom.synaptic_weight,
            recall_count=atom.recall_count,
            pinned=atom.pinned,
            corroboration_count=atom.corroboration_count,
            trust_tier=atom.trust_tier,
            superseded_by=atom.superseded_by,
            freshness=atom.freshness,
            drifted_file_count=atom.drifted_file_count,
            created_at=atom.created_at,
            last_recalled_at=atom.last_recalled_at,
            content_hash=compute_content_hash(atom.kind.value, rt.text, rs.text),
        )
        with self._conn:
            self._conn.execute(
                """
                INSERT INTO atoms (
                    id, content_hash, kind, title, summary, body, vault_id, ring,
                    harness_id, repo_slug, valid_as_of_commit, cited_paths_json, error_sig,
                    confidence, synaptic_weight, recall_count, pinned, corroboration_count,
                    trust_tier, superseded_by, freshness, drifted_file_count, created_at, last_recalled_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    content_hash=excluded.content_hash, kind=excluded.kind, title=excluded.title,
                    summary=excluded.summary, body=excluded.body, vault_id=excluded.vault_id,
                    ring=excluded.ring, harness_id=excluded.harness_id, repo_slug=excluded.repo_slug,
                    valid_as_of_commit=excluded.valid_as_of_commit, cited_paths_json=excluded.cited_paths_json,
                    error_sig=excluded.error_sig, confidence=excluded.confidence,
                    synaptic_weight=excluded.synaptic_weight, recall_count=excluded.recall_count,
                    pinned=excluded.pinned, corroboration_count=excluded.corroboration_count,
                    trust_tier=excluded.trust_tier, superseded_by=excluded.superseded_by,
                    freshness=excluded.freshness, drifted_file_count=excluded.drifted_file_count,
                    created_at=excluded.created_at, last_recalled_at=excluded.last_recalled_at;
                """,
                (
                    clean.id,
                    clean.content_hash,
                    clean.kind.value,
                    clean.title,
                    clean.summary,
                    clean.body,
                    clean.vault_id,
                    int(clean.ring),
                    clean.harness_id,
                    clean.repo_slug,
                    clean.valid_as_of_commit,
                    json.dumps(clean.cited_paths),
                    clean.error_sig,
                    clean.confidence,
                    clean.synaptic_weight,
                    clean.recall_count,
                    1 if clean.pinned else 0,
                    clean.corroboration_count,
                    clean.trust_tier.value,
                    clean.superseded_by,
                    clean.freshness.value,
                    clean.drifted_file_count,
                    clean.created_at,
                    clean.last_recalled_at,
                ),
            )
            self._conn.execute("DELETE FROM atoms_fts WHERE id = ?;", (clean.id,))
            self._conn.execute(
                "INSERT INTO atoms_fts (id, title, summary, body, error_sig, cited_paths) VALUES (?, ?, ?, ?, ?, ?);",
                (clean.id, clean.title, clean.summary, clean.body, clean.error_sig, " ".join(clean.cited_paths)),
            )
        self._vec_cache[clean.id] = _char_ngrams_vec(f"{clean.title} {clean.summary} {clean.error_sig} {' '.join(clean.cited_paths)}")
        return clean

    def get_atom(self, atom_id: str) -> Optional[MemoryAtom]:
        row = self._conn.execute("SELECT * FROM atoms WHERE id = ?;", (atom_id,)).fetchone()
        return self._row_to_atom(row) if row is not None else None

    def list_atoms(self) -> list[MemoryAtom]:
        rows = self._conn.execute("SELECT * FROM atoms ORDER BY created_at DESC;").fetchall()
        return [self._row_to_atom(r) for r in rows]

    def delete_atom(self, atom_id: str) -> bool:
        with self._conn:
            cur = self._conn.execute("DELETE FROM atoms WHERE id = ?;", (atom_id,))
            self._conn.execute("DELETE FROM atoms_fts WHERE id = ?;", (atom_id,))
        self._vec_cache.pop(atom_id, None)
        return cur.rowcount > 0

    def set_pinned(self, atom_id: str, pinned: bool) -> Optional[MemoryAtom]:
        with self._conn:
            cur = self._conn.execute("UPDATE atoms SET pinned = ? WHERE id = ?;", (1 if pinned else 0, atom_id))
            if cur.rowcount == 0:
                return None
        return self.get_atom(atom_id)

    def supersede(self, old_id: str, new_atom: MemoryAtom) -> MemoryAtom:
        saved = self.remember(new_atom)
        with self._conn:
            self._conn.execute(
                "UPDATE atoms SET superseded_by = ?, freshness = ? WHERE id = ?;",
                (saved.id, FreshnessState.ORPHANED.value, old_id),
            )
        self.upsert_edge(GraphEdge(id=f"edge_{saved.id}_sup_{old_id}", from_id=saved.id, to_id=old_id, relation="supersedes", weight=1.0))
        return saved

    def refresh_git_freshness(self, repo_root: Path) -> int:
        ctx = detect_live_working_context(repo_root)
        if not ctx.head_commit:
            return 0
        updated = 0
        for atom in self.list_atoms():
            if not atom.valid_as_of_commit or not atom.cited_paths:
                continue
            if atom.superseded_by:
                continue
            if ctx.repo_slug and atom.repo_slug and atom.repo_slug != ctx.repo_slug:
                continue
            diff_out = _run_git(repo_root, "diff", "--name-status", f"{atom.valid_as_of_commit}..HEAD")
            if diff_out is None:
                continue
            deleted_files: set[str] = set()
            modified_files: set[str] = set()
            for line in diff_out.splitlines():
                parts = line.split("\t")
                if len(parts) < 2:
                    continue
                status, fpath = parts[0], parts[1]
                if status.startswith("D"):
                    deleted_files.add(fpath)
                else:
                    modified_files.add(fpath)
            hit_del = [p for p in atom.cited_paths if p in deleted_files]
            hit_mod = [p for p in atom.cited_paths if p in modified_files]
            if hit_del:
                new_fresh, dcount = FreshnessState.ORPHANED, len(hit_del) + len(hit_mod)
            elif hit_mod:
                new_fresh, dcount = FreshnessState.DRIFTED, len(hit_mod)
            else:
                new_fresh, dcount = FreshnessState.FRESH, 0
            if new_fresh != atom.freshness or dcount != atom.drifted_file_count:
                with self._conn:
                    self._conn.execute(
                        "UPDATE atoms SET freshness = ?, drifted_file_count = ? WHERE id = ?;",
                        (new_fresh.value, dcount, atom.id),
                    )
                updated += 1
        return updated

    # ---- Graph Edges ----

    def upsert_edge(self, edge: GraphEdge) -> None:
        with self._conn:
            self._conn.execute(
                """
                INSERT INTO graph_edges (id, from_id, to_id, relation, weight, created_at)
                VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT(from_id, to_id, relation) DO UPDATE SET
                    weight=excluded.weight, created_at=excluded.created_at;
                """,
                (edge.id, edge.from_id, edge.to_id, edge.relation, edge.weight, edge.created_at),
            )

    def list_edges(self) -> list[GraphEdge]:
        rows = self._conn.execute("SELECT * FROM graph_edges ORDER BY created_at DESC;").fetchall()
        return [
            GraphEdge(
                id=str(r["id"]),
                from_id=str(r["from_id"]),
                to_id=str(r["to_id"]),
                relation=str(r["relation"]),
                weight=float(r["weight"]),
                created_at=float(r["created_at"]),
            )
            for r in rows
        ]

    # ---- Episodes, Ingest Events & Cursors ----

    def append_episode(self, ep: EpisodicTurn) -> None:
        clean_title = RedactorChain.redact_text(ep.title).text
        clean_raw = RedactorChain.redact_text(ep.raw_output).text
        with self._conn:
            self._conn.execute(
                """
                INSERT OR REPLACE INTO episodes (
                    id, harness_id, repo_slug, title, raw_output, verified_fix, error_sig, cited_path, byte_offset, timestamp
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
                """,
                (
                    ep.id,
                    ep.harness_id,
                    ep.repo_slug,
                    clean_title,
                    clean_raw,
                    1 if ep.verified_fix else 0,
                    RedactorChain.redact_text(ep.error_sig).text,
                    ep.cited_path,
                    ep.byte_offset,
                    ep.timestamp,
                ),
            )

    def list_episodes(self, limit: int = 200) -> list[EpisodicTurn]:
        rows = self._conn.execute("SELECT * FROM episodes ORDER BY timestamp DESC LIMIT ?;", (limit,)).fetchall()
        return [
            EpisodicTurn(
                id=str(r["id"]),
                harness_id=str(r["harness_id"]),
                repo_slug=str(r["repo_slug"]),
                title=str(r["title"]),
                raw_output=str(r["raw_output"]),
                verified_fix=False,  # Legacy booleans lack the check receipts required for replay.
                error_sig=str(r["error_sig"]),
                cited_path=str(r["cited_path"]),
                byte_offset=int(r["byte_offset"]),
                timestamp=float(r["timestamp"]),
            )
            for r in rows
        ]

    def record_ingest_event(self, ev: IngestEvent) -> None:
        with self._conn:
            self._conn.execute(
                """
                INSERT OR REPLACE INTO ingest_events (
                    id, harness_id, source_path, repo_slug, lines_read, bytes_read,
                    episodes_count, fixes_promoted, noise_stripped, duplicates_folded,
                    byte_offset, latency_ms, timestamp
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
                """,
                (
                    ev.id, ev.harness_id, ev.source_path, ev.repo_slug, ev.lines_read, ev.bytes_read,
                    ev.episodes_count, ev.fixes_promoted, ev.noise_stripped, ev.duplicates_folded,
                    ev.byte_offset, ev.latency_ms, ev.timestamp,
                ),
            )

    def list_ingest_events(self, limit: int = 100) -> list[IngestEvent]:
        rows = self._conn.execute("SELECT * FROM ingest_events ORDER BY timestamp DESC LIMIT ?;", (limit,)).fetchall()
        return [
            IngestEvent(
                id=str(r["id"]), harness_id=str(r["harness_id"]), source_path=str(r["source_path"]),
                repo_slug=str(r["repo_slug"]), lines_read=int(r["lines_read"]), bytes_read=int(r["bytes_read"]),
                episodes_count=int(r["episodes_count"]), fixes_promoted=int(r["fixes_promoted"]),
                noise_stripped=int(r["noise_stripped"]), duplicates_folded=int(r["duplicates_folded"]),
                byte_offset=int(r["byte_offset"]), latency_ms=float(r["latency_ms"]), timestamp=float(r["timestamp"]),
            )
            for r in rows
        ]

    def get_cursor(self, path: str) -> int:
        row = self._conn.execute("SELECT byte_offset FROM jsonl_cursors WHERE path = ?;", (path,)).fetchone()
        return int(row["byte_offset"]) if row is not None else 0

    def set_cursor(self, path: str, byte_offset: int, harness_id: str, repo_slug: str = "") -> None:
        with self._conn:
            self._conn.execute(
                """
                INSERT INTO jsonl_cursors (path, byte_offset, harness_id, repo_slug, updated_at)
                VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(path) DO UPDATE SET
                    byte_offset=excluded.byte_offset, harness_id=excluded.harness_id,
                    repo_slug=excluded.repo_slug, updated_at=excluded.updated_at;
                """,
                (path, byte_offset, harness_id, repo_slug, time.time()),
            )

    # ---- Airlock, DLQ, Rules, Policies, Peers & Meta ----

    def stage_airlock(self, atom_hash: str, payload: dict[str, object], approved: bool = False) -> None:
        with self._conn:
            self._conn.execute(
                """
                INSERT INTO airlock_envelopes (atom_hash, payload_json, approved, created_at)
                VALUES (?, ?, ?, ?)
                ON CONFLICT(atom_hash) DO UPDATE SET payload_json=excluded.payload_json, approved=excluded.approved;
                """,
                (atom_hash, json.dumps(payload), 1 if approved else 0, time.time()),
            )

    def list_airlock(self) -> list[dict[str, object]]:
        rows = self._conn.execute("SELECT atom_hash, payload_json, approved, created_at FROM airlock_envelopes ORDER BY created_at DESC;").fetchall()
        return [
            {
                "atom_hash": str(r["atom_hash"]),
                "payload": json.loads(str(r["payload_json"])),
                "approved": bool(r["approved"]),
                "created_at": float(r["created_at"]),
            }
            for r in rows
        ]

    def set_airlock_approved(self, atom_hash: str, approved: bool) -> bool:
        with self._conn:
            cur = self._conn.execute("UPDATE airlock_envelopes SET approved = ? WHERE atom_hash = ?;", (1 if approved else 0, atom_hash))
        return cur.rowcount > 0

    def delete_airlock(self, atom_hash: str) -> bool:
        with self._conn:
            cur = self._conn.execute("DELETE FROM airlock_envelopes WHERE atom_hash = ?;", (atom_hash,))
        return cur.rowcount > 0

    def push_dead_letter(self, reason: str, atom_id: str, detail: str) -> None:
        dlq_id = f"dlq_{int(time.time() * 1000)}_{atom_id}"
        with self._conn:
            self._conn.execute(
                "INSERT INTO dead_letters (id, reason, atom_id, detail, timestamp) VALUES (?, ?, ?, ?, ?);",
                (dlq_id, reason, atom_id, detail, time.time()),
            )

    def list_dead_letters(self, limit: int = 100) -> list[DeadLetterRecord]:
        rows = self._conn.execute("SELECT * FROM dead_letters ORDER BY timestamp DESC LIMIT ?;", (limit,)).fetchall()
        return [
            DeadLetterRecord(id=str(r["id"]), reason=str(r["reason"]), atom_id=str(r["atom_id"]), detail=str(r["detail"]), timestamp=float(r["timestamp"]))
            for r in rows
        ]

    def list_route_rules(self) -> list[RouteRule]:
        rows = self._conn.execute("SELECT rule_json FROM route_rules ORDER BY sort_order ASC;").fetchall()
        return [RouteRule.from_dict(json.loads(str(r["rule_json"]))) for r in rows]

    def save_route_rules(self, rules: list[RouteRule]) -> None:
        with self._conn:
            self._conn.execute("DELETE FROM route_rules;")
            for idx, r in enumerate(rules):
                self._conn.execute(
                    "INSERT INTO route_rules (id, sort_order, rule_json) VALUES (?, ?, ?);",
                    (r.id, idx, json.dumps(r.to_dict())),
                )

    def upsert_repo_policy(self, policy: RepoPolicy) -> None:
        with self._conn:
            self._conn.execute(
                "INSERT INTO repo_policies (repo_match, policy_json) VALUES (?, ?) ON CONFLICT(repo_match) DO UPDATE SET policy_json=excluded.policy_json;",
                (policy.repo_match, json.dumps(policy.to_dict())),
            )

    def list_repo_policies(self) -> list[RepoPolicy]:
        rows = self._conn.execute("SELECT policy_json FROM repo_policies;").fetchall()
        return [RepoPolicy.from_dict(json.loads(str(r["policy_json"]))) for r in rows]

    def upsert_peer(self, peer_id: str, peer: dict[str, object]) -> None:
        with self._conn:
            self._conn.execute(
                "INSERT INTO peers (id, peer_json, updated_at) VALUES (?, ?, ?) ON CONFLICT(id) DO UPDATE SET peer_json=excluded.peer_json, updated_at=excluded.updated_at;",
                (peer_id, json.dumps(peer), time.time()),
            )

    def list_peers(self) -> list[dict[str, object]]:
        rows = self._conn.execute("SELECT peer_json FROM peers ORDER BY updated_at DESC;").fetchall()
        return [json.loads(str(r["peer_json"])) for r in rows]

    def get_meta(self, key: str, default: str = "") -> str:
        row = self._conn.execute("SELECT value FROM kv_meta WHERE key = ?;", (key,)).fetchone()
        return str(row["value"]) if row is not None else default

    def set_meta(self, key: str, value: str) -> None:
        with self._conn:
            self._conn.execute(
                "INSERT INTO kv_meta (key, value, updated_at) VALUES (?, ?, ?) ON CONFLICT(key) DO UPDATE SET value=excluded.value, updated_at=excluded.updated_at;",
                (key, value, time.time()),
            )

    def increment_meta_int(self, key: str, delta: int) -> int:
        new_val = int(self.get_meta(key, "0")) + delta
        self.set_meta(key, str(new_val))
        return new_val

    def load_router(self, repo_root: Optional[Path] = None) -> MemoryRouter:
        policies = self.list_repo_policies()
        rules = self.list_route_rules()
        if repo_root is not None:
            toml_pol, toml_rules = load_toml_policy(repo_root)
            if toml_pol is not None:
                policies = [toml_pol, *policies]
            if toml_rules:
                rules = [*toml_rules, *rules]
        return MemoryRouter(repo_policies=policies, user_rules=rules)

    def counts(self) -> dict[str, int]:
        atoms = int(self._conn.execute("SELECT COUNT(*) FROM atoms;").fetchone()[0])
        edges = int(self._conn.execute("SELECT COUNT(*) FROM graph_edges;").fetchone()[0])
        episodes = int(self._conn.execute("SELECT COUNT(*) FROM episodes;").fetchone()[0])
        airlock_pending = int(self._conn.execute("SELECT COUNT(*) FROM airlock_envelopes WHERE approved = 0;").fetchone()[0])
        dlq = int(self._conn.execute("SELECT COUNT(*) FROM dead_letters;").fetchone()[0])
        redactions = int(self.get_meta("redactions_applied", "0"))
        return {
            "atoms_count": atoms,
            "edges_count": edges,
            "episodes_count": episodes,
            "airlock_pending": airlock_pending,
            "dead_letters_count": dlq,
            "redactions_applied": redactions,
        }

    # ---- Hybrid FTS5 BM25F + N-Gram Vector + Graph RRF Search ----

    def hybrid_search(
        self,
        query: str,
        lens: str = ContextLens.AUTO.value,
        active_vault: str = "",
        active_repo: str = "",
        active_file: str = "",
        budget_tokens: int = 600,
        limit: int = 20,
        preferred_kinds: Optional[set[AtomKind]] = None,
    ) -> SearchResponse:
        t0 = time.perf_counter()
        atoms = self.list_atoms()
        if not atoms:
            return SearchResponse(query=query, lens=lens, budget_tokens=budget_tokens, used_tokens=0, truncated_cards=0, omitted_count=0, latency_ms=(time.perf_counter() - t0) * 1000.0, hits=())

        q_tokens = tokenize_code(query)[:12]
        fts_scores: dict[str, float] = {}
        if q_tokens:
            match_expr = " OR ".join(f'"{t.replace(chr(34), chr(34) * 2)}"*' for t in q_tokens)
            try:
                rows = self._conn.execute(
                    "SELECT id, bm25(atoms_fts, 0.0, 3.0, 2.0, 1.0, 5.0, 3.0) AS rank FROM atoms_fts WHERE atoms_fts MATCH ? ORDER BY rank LIMIT 80;",
                    (match_expr,),
                ).fetchall()
                for r in rows:
                    pos = max(0.0, -float(r["rank"]))
                    fts_scores[str(r["id"])] = pos / (1.0 + pos)
            except sqlite3.OperationalError:
                pass

        q_vec = _char_ngrams_vec(query)
        scored: list[tuple[MemoryAtom, ScoreBreakdown]] = []
        for a in atoms:
            if not MemoryRouter.atom_visible_in_lens(a, lens, active_vault, active_repo):
                continue
            bm25 = fts_scores.get(a.id, 0.0)
            a_vec = self._vec_cache.get(a.id)
            if a_vec is None:
                a_vec = _char_ngrams_vec(f"{a.title} {a.summary} {a.error_sig} {' '.join(a.cited_paths)}")
                self._vec_cache[a.id] = a_vec
            vec_sim = max(0.0, _cosine(q_vec, a_vec))
            graph_boost = 0.0
            if active_file and any(active_file in cp or cp in active_file for cp in a.cited_paths):
                graph_boost = 0.75
            if preferred_kinds and a.kind in preferred_kinds:
                graph_boost = min(1.0, graph_boost + 0.35)
            fresh_w = FRESHNESS_WEIGHTS.get(a.freshness, 0.5)
            trust_w = TRUST_WEIGHTS.get(a.trust_tier, 0.5)
            if a.superseded_by:
                fresh_w = min(fresh_w, 0.05)
            rrf = (0.42 * bm25 + 0.24 * vec_sim + 0.14 * graph_boost + 0.12 * fresh_w + 0.08 * trust_w)
            if q_tokens and bm25 == 0.0 and vec_sim < 0.15 and graph_boost == 0.0:
                continue
            scored.append((a, ScoreBreakdown(bm25=bm25, vector=vec_sim, graph=graph_boost, freshness=fresh_w, trust=trust_w, rrf=rrf)))

        scored.sort(key=lambda item: item[1].rrf, reverse=True)
        packed: list[SearchHit] = []
        used = 0
        omitted = 0
        for a, sc in scored:
            if len(packed) >= limit:
                omitted += 1
                continue
            tok = a.card_tokens
            if used + tok <= budget_tokens:
                used += tok
                packed.append(
                    SearchHit(
                        atom=a,
                        scores=sc,
                        card_tokens=tok,
                        freshness=a.freshness_label,
                        source_attribution=f"{a.harness_id}@{a.valid_as_of_commit or 'local'}",
                    )
                )
            else:
                omitted += 1

        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        return SearchResponse(
            query=query,
            lens=lens,
            budget_tokens=budget_tokens,
            used_tokens=used,
            truncated_cards=0,
            omitted_count=omitted,
            latency_ms=elapsed_ms,
            hits=tuple(packed),
        )

    # ---- Deterministic REM Sleep Consolidation ----

    def run_rem_sleep(self, repo_slug: str = "", commit: str = "") -> SleepReport:
        episodes = self.list_episodes(limit=1000)
        seen_sigs: set[str] = set()
        noise_stripped = 0
        duplicates_folded = 0
        promoted = 0
        for ep in episodes:
            raw_lines = ep.raw_output.splitlines()
            if len(raw_lines) > 20:
                noise_stripped += len(raw_lines) - 20
            sig_key = f"{ep.error_sig}|{ep.cited_path}"
            if not ep.verified_fix:
                if sig_key in seen_sigs:
                    duplicates_folded += 1
                else:
                    seen_sigs.add(sig_key)
                continue
            atom_id = f"fix_{hashlib.blake2b(f'{ep.id}|{ep.title}'.encode(), digest_size=6).hexdigest()}"
            if self.get_atom(atom_id) is None:
                clean_summary = "\n".join(line for line in raw_lines[:8] if "cache_chunk_blob_padding" not in line).strip() or ep.title
                self.remember(
                    MemoryAtom(
                        id=atom_id,
                        kind=AtomKind.FIX_PLAYBOOK,
                        title=ep.title,
                        summary=clean_summary[:320],
                        body=clean_summary,
                        vault_id="personal",
                        ring=TrustRing.RING1_PERSONAL,
                        harness_id=ep.harness_id,
                        repo_slug=repo_slug or ep.repo_slug,
                        valid_as_of_commit=commit,
                        cited_paths=[ep.cited_path] if ep.cited_path else [],
                        error_sig=ep.error_sig,
                        trust_tier=TrustTier.SELF_AUTHORED,
                    )
                )
                promoted += 1

        # Mild synaptic decay on unpinned atoms
        pruned = 0
        cutoff = time.time() - (90 * 86400)
        for a in self.list_atoms():
            if not a.pinned and a.last_recalled_at < cutoff and a.synaptic_weight < 0.15:
                if self.delete_atom(a.id):
                    pruned += 1
        return SleepReport(
            episodes_ingested=len(episodes),
            noise_lines_stripped=noise_stripped,
            duplicates_folded=duplicates_folded,
            atoms_promoted=promoted,
            atoms_pruned=pruned,
        )
