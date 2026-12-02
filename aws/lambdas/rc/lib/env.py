"""Typed accessors over rc.env (Convex convex/lib/env.ts)."""

from __future__ import annotations

import re

from .. import env as _core


def pey_mode() -> str:
    return "live" if _core.get("PEY_MODE") == "live" else "fake"


def app_env() -> str:
    return _core.get("APP_ENV") or "dev"


def one_centavo_only() -> bool:
    return _core.get("PEY_ONE_CENTAVO_ONLY") != "false"


def sms_mode() -> str:
    """"static" (the default) sends no SMS and accepts one fixed code, for the demo. "invite" sends no
    SMS either: each invited phone has its own code (functions/loginCodes.py). Prod is never "static":
    anything but "invite" means "live", so a missing or stray setting can't open every account."""
    if _core.get("SMS_MODE") == "invite":
        return "invite"
    if app_env() == "prod":
        return "live"
    return "live" if _core.get("SMS_MODE") == "live" else "static"


def sms_static_code() -> str:
    configured = _core.get("SMS_STATIC_CODE")
    return configured if configured and re.fullmatch(r"[0-9]{6}", configured) else "123456"


def pin_pepper() -> str:
    """Server-side secret mixed into every stored SMS code hash."""
    pepper = _core.get("PIN_PEPPER")
    if not pepper:
        raise RuntimeError("PIN_PEPPER is not set")
    return pepper


def webhook_secret() -> str | None:
    return _core.get("PEY_WEBHOOK_SECRET") or None


def pey_api_key() -> str | None:
    return _core.get("PEY_API_KEY") or None


def _number(name: str) -> float | None:
    raw = _core.get(name)
    try:
        return float(raw) if raw not in (None, "") else None
    except ValueError:
        return None


def push_expiration_seconds() -> int:
    configured = _number("PEY_PUSH_EXPIRATION_SECONDS")
    return int(configured) if configured is not None and configured >= 360 else 600


def fake_autopay_seconds() -> float:
    """Fake mode only: seconds after which every new pending attempt is paid automatically. 0 = off."""
    configured = _number("FAKE_PEY_AUTOPAY_SECONDS")
    return configured if configured is not None and configured > 0 else 0


def public_web_url() -> str:
    return (_core.get("PUBLIC_WEB_URL") or "https://rentacuenta.com").rstrip("/")


def site_url() -> str | None:
    """This deployment's own base URL (the API Gateway stage URL), Convex's CONVEX_SITE_URL."""
    return _core.get("API_BASE_URL") or None
