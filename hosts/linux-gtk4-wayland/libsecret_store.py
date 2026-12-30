#!/usr/bin/env python3
"""FerroMemories Linux — `libsecret` Credential Binding (Zero Plaintext Disk Fallback).

Uses `gi.repository.Secret` when PyGObject + libsecret are installed, or falls back to
the `secret-tool` CLI. Fails closed with `SecretStoreUnavailableError` if no Secret Service
daemon is reachable — never writes credentials to plaintext files.
"""
from __future__ import annotations

import shutil
import subprocess
from dataclasses import dataclass
from typing import Optional

SERVICE_NAME: str = "ai.helms.ferromemories"


class SecretStoreUnavailableError(RuntimeError):
    """Raised when libsecret / Freedesktop Secret Service is unavailable."""


@dataclass(frozen=True)
class SecretKeyRef:
    account: str
    service: str = SERVICE_NAME


class LibsecretStore:
    """Secure Linux keyring wrapper backed exclusively by libsecret."""

    def __init__(self, service: str = SERVICE_NAME) -> None:
        self._service = service
        self._gi_secret = self._load_gi_secret()

    @staticmethod
    def _load_gi_secret() -> Optional[object]:
        try:
            import gi  # type: ignore[import-not-found]
            gi.require_version("Secret", "1")
            from gi.repository import Secret  # type: ignore[import-not-found]
            return Secret
        except Exception:
            return None

    def is_available(self) -> bool:
        return self._gi_secret is not None or shutil.which("secret-tool") is not None

    def store_secret(self, account: str, secret: str, label: str = "FerroMemories credential") -> None:
        if self._gi_secret is not None:
            schema = self._gi_secret.Schema.new(
                self._service,
                self._gi_secret.SchemaFlags.NONE,
                {"service": self._gi_secret.SchemaAttributeType.STRING, "account": self._gi_secret.SchemaAttributeType.STRING},
            )
            ok = self._gi_secret.password_store_sync(
                schema,
                {"service": self._service, "account": account},
                self._gi_secret.COLLECTION_DEFAULT,
                label,
                secret,
                None,
            )
            if not ok:
                raise SecretStoreUnavailableError("libsecret rejected password_store_sync")
            return
        if shutil.which("secret-tool") is None:
            raise SecretStoreUnavailableError(
                "libsecret is unavailable (no gi.repository.Secret or secret-tool); refusing plaintext fallback."
            )
        proc = subprocess.run(
            ["secret-tool", "store", f"--label={label}", "service", self._service, "account", account],
            input=secret,
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
        if proc.returncode != 0:
            raise SecretStoreUnavailableError(f"secret-tool store failed: {proc.stderr.strip()}")

    def load_secret(self, account: str) -> Optional[str]:
        if self._gi_secret is not None:
            schema = self._gi_secret.Schema.new(
                self._service,
                self._gi_secret.SchemaFlags.NONE,
                {"service": self._service, "account": self._gi_secret.SchemaAttributeType.STRING},
            )
            return self._gi_secret.password_lookup_sync(schema, {"service": self._service, "account": account}, None)
        if shutil.which("secret-tool") is None:
            raise SecretStoreUnavailableError(
                "libsecret is unavailable (no gi.repository.Secret or secret-tool); refusing plaintext fallback."
            )
        proc = subprocess.run(
            ["secret-tool", "lookup", "service", self._service, "account", account],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
        if proc.returncode != 0:
            return None
        return proc.stdout.rstrip("\r\n")

    def delete_secret(self, account: str) -> bool:
        if self._gi_secret is not None:
            schema = self._gi_secret.Schema.new(
                self._service,
                self._gi_secret.SchemaFlags.NONE,
                {"service": self._service, "account": self._gi_secret.SchemaAttributeType.STRING},
            )
            return bool(self._gi_secret.password_clear_sync(schema, {"service": self._service, "account": account}, None))
        if shutil.which("secret-tool") is None:
            raise SecretStoreUnavailableError(
                "libsecret is unavailable (no gi.repository.Secret or secret-tool); refusing plaintext fallback."
            )
        proc = subprocess.run(
            ["secret-tool", "clear", "service", self._service, "account", account],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
        return proc.returncode == 0
