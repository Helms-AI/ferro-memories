#!/usr/bin/env python3
"""Backwards-compatible re-exports pointing to real Linux storage, libsecret, and Synapse modules."""
from __future__ import annotations

from dataclasses import dataclass

from libsecret_store import LibsecretStore, SecretStoreUnavailableError
from sqlite_brain_store import (
    AirlockMode,
    AtomKind,
    ContextLens,
    MemoryAtom,
    MemoryRouter,
    RedactorChain,
    RepoPolicy,
    RouteRule,
    RouteTrace,
    SQLiteBrainStore,
    TrustRing,
    TrustTier,
    is_hard_excluded_path,
)
from synapse_transports import (
    AgentBusTransport,
    EncryptedFolderWebDavTransport,
    GitRefTransport,
    SynapseEnvelope,
    SynapseError,
    prepare_synapse_envelope,
)


@dataclass(frozen=True)
class EmbedderTierOption:
    id: str
    display_name: str
    tier: str
    download_mb: int
    available: bool
    recommended: bool = False


def detect_linux_embedders() -> tuple[EmbedderTierOption, ...]:
    import shutil
    ollama_ok = shutil.which("ollama") is not None
    return (
        EmbedderTierOption("tier0-bm25-ngram", "BM25F + N-Gram Sparse (Built-in)", "tier0", 0, True, not ollama_ok),
        EmbedderTierOption("tier1b-ollama", "Local Ollama Embedding Runtime", "tier1b", 0, ollama_ok, ollama_ok),
        EmbedderTierOption("tier2-byo-api", "BYO API Key (libsecret)", "tier2", 0, LibsecretStore().is_available(), False),
    )


__all__ = [
    "AgentBusTransport",
    "AirlockMode",
    "AtomKind",
    "ContextLens",
    "EmbedderTierOption",
    "EncryptedFolderWebDavTransport",
    "GitRefTransport",
    "LibsecretStore",
    "MemoryAtom",
    "MemoryRouter",
    "RedactorChain",
    "RepoPolicy",
    "RouteRule",
    "RouteTrace",
    "SQLiteBrainStore",
    "SecretStoreUnavailableError",
    "SynapseEnvelope",
    "SynapseError",
    "TrustRing",
    "TrustTier",
    "detect_linux_embedders",
    "is_hard_excluded_path",
    "prepare_synapse_envelope",
]
