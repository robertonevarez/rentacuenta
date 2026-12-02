"""APNs: configuration, payloads, delivery bookkeeping (convex/lib/apns.ts) and the sender
(convex/apns.ts).

The pure parts need only the standard library. Signing the provider JWT (ES256) uses `cryptography`
and the HTTP/2 POST uses `httpx[http2]`, both imported lazily inside the functions and vendored by
aws/scripts/vendor.sh (aws/requirements-lambda.txt). A sender is any callable
`(tokens: list[str], payload: str) -> list[ApnsResult]` (ApnsResult = {"token", "status", "reason"?}),
so tests inject their own and never touch the network. `make_apns_sender()` builds the real one."""

from __future__ import annotations

import base64
import json
import re
import threading
from typing import Callable

from .. import env as _core

REQUEST_TIMEOUT_SECONDS = 10
# Apple accepts a provider token for an hour and refuses refreshes more often than every 20 minutes.
TOKEN_REUSE_SECONDS = 50 * 60

ApnsSender = Callable[[list, str], list]


def apns_environment() -> str:
    """Device tokens of the server's APNs environment receive pushes; tokens of the other one wait.
    "development" | "production"."""
    return "production" if _core.get("APNS_ENV") == "production" else "development"


def apns_config() -> dict | None:
    """{keyId, teamId, privateKey, bundleId, environment}, or None (fake mode: deliveries are
    recorded, nothing is sent) until all four APNs settings exist."""
    key_id = (_core.get("APNS_KEY_ID") or "").strip()
    team_id = (_core.get("APNS_TEAM_ID") or "").strip()
    private_key = _core.get("APNS_PRIVATE_KEY")
    bundle_id = (_core.get("APNS_BUNDLE_ID") or "").strip()
    if not key_id or not team_id or not private_key or not bundle_id:
        return None
    return {
        "keyId": key_id,
        "teamId": team_id,
        "privateKey": private_key,
        "bundleId": bundle_id,
        "environment": apns_environment(),
    }


def apns_host(environment: str) -> str:
    return "api.push.apple.com" if environment == "production" else "api.sandbox.push.apple.com"


def is_device_token(token: str) -> bool:
    """Lowercase hex, as iOS hands it over: 32 bytes today, longer allowed."""
    return bool(re.fullmatch(r"[0-9a-f]{64,200}", token or ""))


def apns_payload(p: dict) -> str:
    """JSON body for APNs. `p`: title, body, kind, chargeId?, role?."""
    body: dict = {
        "aps": {"alert": {"title": p["title"], "body": p["body"]}, "sound": "default"},
        "kind": p["kind"],
    }
    if p.get("chargeId"):
        body["chargeId"] = p["chargeId"]
    if p.get("role"):
        body["role"] = p["role"]
    return json.dumps(body, separators=(",", ":"), ensure_ascii=False)


def is_dead_token(result: dict) -> bool:
    """APNs says the token will never work again: 410, or 400 BadDeviceToken / Unregistered."""
    if result["status"] == 410:
        return True
    return result["status"] == 400 and result.get("reason") in ("BadDeviceToken", "Unregistered")


def deliver_notification(ctx, notification_id: str, sender: ApnsSender | None, environment: str | None = None) -> str:
    """Delivers one queued notification: skips it when it went stale (the charge got paid before a
    scheduled reminder) or the person has no token for this environment, records it as "fake" when
    there is no sender, otherwise sends and forgets the tokens APNs reports dead. Kept apart from
    the real sender so tests can pass their own. Returns "missing" | "skipped" | "fake" | "failed" | "sent"."""
    environment = environment or apns_environment()
    data = ctx.run_query("push:loadDelivery", {"notificationId": notification_id, "environment": environment})
    if not data:
        return "missing"

    def record(**fields) -> None:
        fields = {k: v for k, v in fields.items() if v is not None}
        ctx.run_mutation("push:recordDelivery", {"notificationId": notification_id, "deadTokens": [], **fields})

    if data.get("stale"):
        record(status="skipped", detail=data["stale"])
        return "skipped"
    if not data["tokens"]:
        record(status="skipped", detail="no_tokens", tokenCount=0)
        return "skipped"
    if sender is None:
        record(status="fake", tokenCount=len(data["tokens"]))
        return "fake"
    payload = apns_payload(data["payload"])
    try:
        results = sender(data["tokens"], payload)
    except Exception as e:  # noqa: BLE001 - a sender failure is recorded, never raised
        record(status="failed", detail=str(e)[:200], tokenCount=len(data["tokens"]), sentCount=0)
        return "failed"
    sent_count = sum(1 for r in results if r["status"] == 200)
    dead_tokens = [r["token"] for r in results if is_dead_token(r)]
    failures = [f"{r['status']}{' ' + r['reason'] if r.get('reason') else ''}" for r in results if r["status"] != 200]
    record(
        status="sent" if sent_count > 0 else "failed",
        detail=", ".join(failures)[:200] if failures else None,
        tokenCount=len(data["tokens"]),
        sentCount=sent_count,
        deadTokens=dead_tokens,
    )
    return "sent" if sent_count > 0 else "failed"


# ---- provider token (JWT) ----


def _b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).decode("ascii").rstrip("=")


def jwt_signing_input(config: dict, issued_at: int) -> str:
    """header.claims of the provider token: kid in the header, iss (team) and iat in the claims."""
    header = _b64url(json.dumps({"alg": "ES256", "kid": config["keyId"]}, separators=(",", ":")).encode())
    claims = _b64url(json.dumps({"iss": config["teamId"], "iat": issued_at}, separators=(",", ":")).encode())
    return f"{header}.{claims}"


def normalize_pem(pem: str) -> str:
    """Accepts the .p8 PEM as pasted (real newlines) or with literal "\\n" from a one-line setting."""
    return pem.replace("\\n", "\n").strip()


def sign_es256(pem: str, message: bytes) -> bytes:
    """Raw r||s (IEEE P1363, 64 bytes) ES256 signature, as JWT wants it."""
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature

    key = serialization.load_pem_private_key(normalize_pem(pem).encode(), password=None)
    der = key.sign(message, ec.ECDSA(hashes.SHA256()))
    r, s = decode_dss_signature(der)
    return r.to_bytes(32, "big") + s.to_bytes(32, "big")


_jwt_cache: dict | None = None
_jwt_lock = threading.Lock()


def provider_token(config: dict, now_s: int, signer: Callable[[str, bytes], bytes] = sign_es256) -> str:
    """ES256 provider token, reused for up to 50 minutes."""
    global _jwt_cache
    with _jwt_lock:
        c = _jwt_cache
        if (
            c
            and c["keyId"] == config["keyId"]
            and c["teamId"] == config["teamId"]
            and now_s - c["issuedAt"] < TOKEN_REUSE_SECONDS
        ):
            return c["jwt"]
        signing_input = jwt_signing_input(config, now_s)
        signature = signer(config["privateKey"], signing_input.encode())
        jwt = f"{signing_input}.{_b64url(signature)}"
        _jwt_cache = {"keyId": config["keyId"], "teamId": config["teamId"], "issuedAt": now_s, "jwt": jwt}
        return jwt


def apns_request_headers(config: dict, jwt: str) -> dict:
    return {
        "authorization": f"bearer {jwt}",
        "apns-topic": config["bundleId"],
        "apns-push-type": "alert",
        "apns-priority": "10",
        "content-type": "application/json",
    }


def send_apns(tokens: list, payload: str, config: dict | None = None, now_s: int | None = None) -> list:
    """Sends one payload to each token over a single HTTP/2 connection (APNs refuses HTTP/1.1).
    Never raises per token: each outcome is {"token", "status", "reason"?} (status 0 = no answer)."""
    import time

    import httpx  # lazy: vendored for the Lambda only

    config = config or apns_config()
    if not config:
        raise RuntimeError("APNs is not configured")
    jwt = provider_token(config, int(time.time()) if now_s is None else now_s)
    headers = apns_request_headers(config, jwt)
    results: list = []
    with httpx.Client(
        http2=True, base_url=f"https://{apns_host(config['environment'])}", timeout=REQUEST_TIMEOUT_SECONDS
    ) as client:
        for token in tokens:
            try:
                response = client.post(f"/3/device/{token}", content=payload.encode("utf-8"), headers=headers)
                reason = None
                if response.text:
                    try:
                        reason = response.json().get("reason")
                    except (ValueError, AttributeError):
                        reason = response.text[:100]
                result = {"token": token, "status": response.status_code}
                if reason:
                    result["reason"] = reason
                results.append(result)
            except Exception as e:  # noqa: BLE001
                results.append({"token": token, "status": 0, "reason": str(e)})
    return results


def make_apns_sender() -> ApnsSender | None:
    """The real sender, or None when APNs is not configured (deliveries are then recorded as fake)."""
    config = apns_config()
    if not config:
        return None
    return lambda tokens, payload: send_apns(tokens, payload, config)
