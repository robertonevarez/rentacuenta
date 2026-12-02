"""Hashing, random tokens and constant-time compare (convex/lib/crypto.ts), standard library only."""

from __future__ import annotations

import base64
import hashlib
import hmac
import secrets

from .. import ids


def random_bytes(length: int) -> bytes:
    return secrets.token_bytes(length)


def to_base64(data: bytes) -> str:
    return base64.b64encode(data).decode("ascii")


def from_base64(b64: str) -> bytes:
    return base64.b64decode(b64)


def to_base64_url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).decode("ascii").rstrip("=")


def to_hex(data: bytes) -> str:
    return data.hex()


def new_url_token() -> str:
    """16 random bytes, base64url: 22 characters."""
    return to_base64_url(random_bytes(16))


def new_session_token() -> str:
    """32 random bytes, base64url."""
    return to_base64_url(random_bytes(32))


def sha256_hex(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def pbkdf2(secret: str, salt: bytes, iterations: int) -> bytes:
    return hashlib.pbkdf2_hmac("sha256", secret.encode("utf-8"), salt, iterations, 32)


def hmac_sha256(key: bytes, message: str) -> bytes:
    return hmac.new(key, message.encode("utf-8"), hashlib.sha256).digest()


def constant_time_equal(a: str, b: str) -> bool:
    return hmac.compare_digest(a.encode("utf-8"), b.encode("utf-8"))


def ulid_like(now_ms: float) -> str:
    return ids.ulid(now_ms)
