"""convex/pey/fake.ts: the `deliverWebhook` internal action (the fake client and payload builders
are in rc.lib.pey.fake)."""

from __future__ import annotations

from rc import v
from rc.lib.crypto import ulid_like
from rc.lib.env import pey_mode, webhook_secret
from rc.lib.pey.fake import FAKE_WEBHOOK_ID_PREFIX
from rc.lib.pey.signature import signed_webhook_headers
from rc.runtime import internal_action


@internal_action("pey/fake:deliverWebhook", args={"body": v.string()})
def deliver_webhook(ctx, args):
    """Sends a signed simulated webhook through this deployment's own webhook handler, in-process
    (the same verify + process path as Pey's). Refused outside fake mode, so live mode can never
    sign a simulated payment."""
    if pey_mode() != "fake":
        raise RuntimeError("Simulated webhooks are only allowed in fake mode")
    secret = webhook_secret()
    if not secret:
        raise RuntimeError("PEY_WEBHOOK_SECRET is required")
    from rc.handlers import webhook

    body = args["body"]
    now = ctx.now()
    webhook_id = f"{FAKE_WEBHOOK_ID_PREFIX}{ulid_like(now)}"
    status, _ = webhook.handle(body, signed_webhook_headers(secret, webhook_id, body, now))
    return {"status": status, "webhookId": webhook_id}
