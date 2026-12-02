"""POST /pey/webhook: Pey's webhook (Standard Webhooks), port of convex/http.ts.

`handler` is the API Gateway Lambda entry; `handle(raw_body, headers)` is the same logic over a raw
body and a headers dict, also used in-process by rc.functions.pey.fake.deliverWebhook.
"""

from __future__ import annotations

import base64
import json

from ..lib.env import webhook_secret
from ..lib.pey.fake import FAKE_WEBHOOK_ID_PREFIX
from ..lib.pey.signature import verify_webhook
from .common import kick_immediate, runtime


def handle(raw_body: str, headers: dict) -> tuple[int, dict]:
    lowered = {str(k).lower(): v for k, v in (headers or {}).items()}
    signed = {
        "id": lowered.get("webhook-id"),
        "timestamp": lowered.get("webhook-timestamp"),
        "signature": lowered.get("webhook-signature"),
    }
    if not signed["id"] or not signed["timestamp"] or not signed["signature"]:
        return 400, {"error": "missing_headers"}
    secret = webhook_secret()
    if not secret:
        print(json.dumps({"level": "error", "msg": "PEY_WEBHOOK_SECRET is not set; rejecting webhook"}))
        return 500, {"error": "not_configured"}
    rt = runtime()
    verified = verify_webhook(secret, signed, raw_body, rt.now())
    if verified != "ok":
        print(json.dumps({"level": "warn", "msg": f"Rejected webhook {signed['id']}: {verified}"}))
        return 401, {"error": verified}
    try:
        json.loads(raw_body)
    except ValueError:
        print(json.dumps({"level": "warn", "msg": f"Webhook {signed['id']} has an invalid JSON body"}))
        return 400, {"error": "invalid_json"}
    try:
        result = rt.call(
            "pey/webhook:process",
            {
                "webhookId": signed["id"],
                "rawBody": raw_body,
                "simulated": signed["id"].startswith(FAKE_WEBHOOK_ID_PREFIX),
            },
            internal=True,
            expect="mutation",
        )
    except Exception as e:  # noqa: BLE001
        print(json.dumps({"level": "error", "msg": f"Webhook {signed['id']} failed", "error": repr(e)}))
        return 500, {"error": "processing_failed"}
    # Zero-delay jobs (the push notification) run right away, like Convex's scheduler would.
    try:
        kick_immediate(rt)
    except Exception as e:  # noqa: BLE001 - the payment is recorded; the 1-minute tick picks jobs up
        print(json.dumps({"level": "error", "msg": "kicking scheduled jobs failed", "error": repr(e)}))
    return 200, {"outcome": result["outcome"]}


def handler(event, context):
    body = event.get("body") or ""
    if event.get("isBase64Encoded") and body:
        body = base64.b64decode(body).decode("utf-8")
    status, payload = handle(body, event.get("headers") or {})
    return {
        "statusCode": status,
        "headers": {"content-type": "application/json"},
        "body": json.dumps(payload),
    }
