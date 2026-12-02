"""convex/pey/attempts.ts"""

from __future__ import annotations

from rc import v
from rc.lib.env import app_env
from rc.lib.payments import allow_list_phones, open_attempt
from rc.runtime import internal_mutation, internal_query


@internal_query("pey/attempts:loadForSend", args={"attemptId": v.id("payment_attempts")})
def load_for_send(ctx, args):
    """Everything the send action needs, read in one go."""
    attempt = ctx.db.get(args["attemptId"])
    charge = ctx.db.get(attempt["chargeId"]) if attempt else None
    lease = ctx.db.get(charge["leaseId"]) if charge else None
    account = ctx.db.get(lease["bankAccountId"]) if lease else None
    unit = ctx.db.get(lease["unitId"]) if lease else None
    if not attempt or not charge or not lease or not account:
        return None
    other = open_attempt(ctx, charge["_id"], attempt["kind"], ctx.now(), attempt["_id"])
    return {
        "attempt": attempt,
        "charge": charge,
        "lease": lease,
        "account": account,
        "unitLabel": unit["label"] if unit else "",
        "hasPendingAttemptOfKind": other is not None,
        "allowList": allow_list_phones(ctx),
        "env": app_env(),
    }


@internal_mutation(
    "pey/attempts:markPending",
    args={
        "attemptId": v.id("payment_attempts"),
        "peyTransactionId": v.optional(v.string()),
        "peyCodiId": v.optional(v.string()),
        "peyQrId": v.optional(v.string()),
        "qrString": v.optional(v.string()),
    },
)
def mark_pending(ctx, args):
    """Pey accepted the request. Only a `created` attempt moves; anything else was settled meanwhile."""
    attempt_id = args["attemptId"]
    attempt = ctx.db.get(attempt_id)
    if not attempt or attempt["status"] != "created":
        return False
    ids = {k: val for k, val in args.items() if k != "attemptId" and val is not None}
    now = ctx.now()
    expires_at = now + attempt["expirationSeconds"] * 1000
    ctx.db.patch(attempt_id, {**ids, "status": "pending", "sentAt": now, "expiresAt": expires_at})
    charge = ctx.db.get(attempt["chargeId"])
    # A late charge stays late; the attempt itself shows that a request is out.
    if charge and charge["status"] in ("scheduled", "expired"):
        ctx.db.patch(charge["_id"], {"status": "sent"})
    ctx.scheduler.run_at(expires_at + 60_000, "jobs:expireAttempt", {"attemptId": attempt_id})
    return True


@internal_mutation(
    "pey/attempts:markFailed",
    args={
        "attemptId": v.id("payment_attempts"),
        "failureCode": v.string(),
        "failureMessage": v.optional(v.string()),
        "peyRequestId": v.optional(v.string()),
    },
)
def mark_failed(ctx, args):
    attempt = ctx.db.get(args["attemptId"])
    if not attempt or attempt["status"] != "created":
        return False
    failure = {k: val for k, val in args.items() if k != "attemptId" and val is not None}
    ctx.db.patch(args["attemptId"], {**failure, "status": "failed"})
    return True
