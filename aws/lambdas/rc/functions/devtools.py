"""convex/devtools.ts: fake-mode helpers for simulated payments."""

from __future__ import annotations

import json

from rc import v
from rc.lib.auth import require_user_for_write
from rc.lib.env import app_env, pey_mode
from rc.lib.errors import app_error
from rc.lib.payments import concept_for_charge
from rc.lib.pey.fake import payment_payload
from rc.runtime import internal_mutation, mutation


def schedule_payment_webhook(ctx, attempt: dict, charge: dict) -> None:
    """Schedules the signed webhook Pey would send when the payer approves the attempt."""
    lease = ctx.db.get(charge["leaseId"])
    account = unit = None
    if lease:
        account = ctx.db.get(lease["bankAccountId"])
        unit = ctx.db.get(lease["unitId"])
    body = json.dumps(
        payment_payload(
            {
                "kind": attempt["kind"],
                "amountCentavos": attempt["amountCentavos"],
                "numRef": attempt["numRef"],
                "concept": concept_for_charge(charge, unit["label"] if unit else ""),
                "peyTransactionId": attempt.get("peyTransactionId"),
                "peyQrId": attempt.get("peyQrId"),
                "bankAccountId": account.get("peyBankAccountId") if account else None,
                "datePaidMs": ctx.now(),
                "externalMetadata": {"chargeId": charge["_id"], "attemptId": attempt["_id"], "env": app_env()},
            }
        )
    )
    ctx.scheduler.run_after(0, "pey/fake:deliverWebhook", {"body": body})


@mutation("devtools:simulatePayment", args={"sessionToken": v.string(), "attemptId": v.id("payment_attempts")})
def simulate_payment(ctx, args):
    """Fake mode only: Pey "pays" a pending attempt by sending a signed webhook to this deployment."""
    if pey_mode() != "fake":
        raise app_error("SOLO_MODO_FAKE")
    user = require_user_for_write(ctx, args["sessionToken"])
    attempt = ctx.db.get(args["attemptId"])
    charge = ctx.db.get(attempt["chargeId"]) if attempt else None
    if not attempt or not charge:
        raise app_error("NO_ENCONTRADO")
    tenant = ctx.db.get(charge["tenantId"])
    if charge["landlordId"] != user["_id"] and (tenant or {}).get("userId") != user["_id"]:
        raise app_error("NO_ENCONTRADO")
    if attempt["status"] != "pending":
        raise app_error("DATOS_INVALIDOS")
    schedule_payment_webhook(ctx, attempt, charge)
    return None


@internal_mutation("devtools:autopay", args={"attemptId": v.id("payment_attempts")})
def autopay(ctx, args):
    """`FAKE_PEY_AUTOPAY_SECONDS`: pays a fake attempt that is still pending when its timer fires."""
    if pey_mode() != "fake":
        return False
    attempt = ctx.db.get(args["attemptId"])
    charge = ctx.db.get(attempt["chargeId"]) if attempt else None
    if not attempt or not charge or attempt["status"] != "pending" or attempt.get("mode") != "fake":
        return False
    if charge["status"] == "paid":
        return False
    schedule_payment_webhook(ctx, attempt, charge)
    return True
