"""Session checks (convex/lib/auth.ts). Sessions are looked up by the SHA-256 of the token."""

from __future__ import annotations

from .crypto import sha256_hex
from .errors import app_error

SESSION_TTL_MS = 180 * 86_400_000
TOUCH_INTERVAL_MS = 86_400_000


def _find_session(ctx, session_token: str):
    """(session, user) or None."""
    if not session_token:
        return None
    token_hash = sha256_hex(session_token)
    session = ctx.db.query("sessions").with_index("by_token_hash", token_hash).unique()
    if not session or session["expiresAt"] <= ctx.now():
        return None
    user = ctx.db.get(session["userId"])
    if not user:
        return None
    return session, user


def require_user(ctx, session_token: str) -> dict:
    found = _find_session(ctx, session_token)
    if not found:
        raise app_error("NO_AUTORIZADO")
    return found[1]


def _renew_session(ctx, session: dict, now: float) -> float:
    """Sliding expiry: a session used again gets a fresh 180 days. Written at most once a day, so the
    renewal costs one write per active day, not one per call."""
    if now - session["lastUsedAt"] <= TOUCH_INTERVAL_MS:
        return session["expiresAt"]
    expires_at = now + SESSION_TTL_MS
    ctx.db.patch(session["_id"], {"lastUsedAt": now, "expiresAt": expires_at})
    return expires_at


def require_user_for_write(ctx, session_token: str) -> dict:
    """Mutation variant that also renews the session (see _renew_session)."""
    found = _find_session(ctx, session_token)
    if not found:
        raise app_error("NO_AUTORIZADO")
    _renew_session(ctx, found[0], ctx.now())
    return found[1]


def renew_session_for(ctx, session_token: str) -> float:
    """Renews the session and returns its expiry; for app launches that only read."""
    found = _find_session(ctx, session_token)
    if not found:
        raise app_error("NO_AUTORIZADO")
    return _renew_session(ctx, found[0], ctx.now())


def assert_owned(doc: dict | None, user: dict) -> dict:
    if not doc or doc.get("landlordId") != user["_id"]:
        raise app_error("NO_ENCONTRADO")
    return doc
