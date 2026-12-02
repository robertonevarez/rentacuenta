"""Standard Webhooks signing and verification (convex/pey/signature.ts)."""

from __future__ import annotations

import re

from ..crypto import constant_time_equal, from_base64, hmac_sha256, to_base64

WEBHOOK_TOLERANCE_SECONDS = 300


def _secret_key(secret: str) -> bytes:
    return from_base64(secret[len("whsec_"):] if secret.startswith("whsec_") else secret)


def sign_webhook(secret: str, id: str, timestamp_seconds: int, body: str) -> str:
    mac = hmac_sha256(_secret_key(secret), f"{id}.{timestamp_seconds}.{body}")
    return f"v1,{to_base64(mac)}"


def verify_webhook(secret: str, headers: dict, raw_body: str, now_ms: float) -> str:
    """Standard Webhooks verification over the raw body. `headers` is {"id", "timestamp",
    "signature"} (values or None). Returns "ok" | "missing_headers" | "stale" | "bad_signature"."""
    wid, timestamp, signature = headers.get("id"), headers.get("timestamp"), headers.get("signature")
    if not wid or not timestamp or not signature:
        return "missing_headers"
    if not re.fullmatch(r"\d+", timestamp) or abs(now_ms / 1000 - int(timestamp)) > WEBHOOK_TOLERANCE_SECONDS:
        return "stale"
    expected = sign_webhook(secret, wid, int(timestamp), raw_body)[len("v1,"):]
    matched = False
    for entry in signature.split(" "):
        version, _, sig = entry.partition(",")
        if version == "v1" and sig and constant_time_equal(sig, expected):
            matched = True
    return "ok" if matched else "bad_signature"


def signed_webhook_headers(secret: str, id: str, body: str, now_ms: float) -> dict:
    timestamp = int(now_ms // 1000)
    return {
        "content-type": "application/json",
        "webhook-id": id,
        "webhook-timestamp": str(timestamp),
        "webhook-signature": sign_webhook(secret, id, timestamp, body),
    }
