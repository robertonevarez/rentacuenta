"""convex/attempts.ts"""

from __future__ import annotations

from rc import v
from rc.lib.auth import require_user
from rc.lib.errors import app_error
from rc.lib.payments import assert_can_see_charge
from rc.runtime import query


@query("attempts:get", args={"sessionToken": v.string(), "attemptId": v.id("payment_attempts")})
def get(ctx, args):
    """One payment request, polled by the "Cobrar ahora" sheet and "Pagar" for the QR, the countdown
    and the moment the charge turns paid. For the charge's landlord or linked tenant only. Never
    carries the CLABE, phones or Pey's raw error text."""
    user = require_user(ctx, args["sessionToken"])
    attempt = ctx.db.get(args["attemptId"])
    if not attempt:
        raise app_error("NO_ENCONTRADO")
    charge, tenant = assert_can_see_charge(ctx, ctx.db.get(attempt["chargeId"]), user)
    lease = ctx.db.get(charge["leaseId"])
    unit = ctx.db.get(lease["unitId"]) if lease else None
    paid_at = attempt.get("paidAt")
    out = {
        "_id": attempt["_id"],
        "kind": attempt["kind"],
        "status": attempt["status"],
        "qrString": attempt.get("qrString"),
        "expiresAt": attempt.get("expiresAt"),
        "failureCode": attempt.get("failureCode"),
        "amountCentavos": attempt["amountCentavos"],
        "chargeId": charge["_id"],
        "chargeStatus": charge["status"],
        "paidAt": paid_at if paid_at is not None else charge.get("paidAt"),
        "tenantName": tenant["name"] if tenant else "",
        "unitLabel": unit["label"] if unit else "",
        "chargeKind": charge.get("kind") or "rent",
        "chargeLabel": charge.get("label"),
        "chargePeriod": charge["period"],
    }
    # Convex omits undefined fields.
    return {k: val for k, val in out.items() if val is not None}
