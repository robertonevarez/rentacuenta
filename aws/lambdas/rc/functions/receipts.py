"""convex/receipts.ts"""

from __future__ import annotations

from rc import v
from rc.lib.auth import require_user
from rc.lib.charges import receipt_concept_for
from rc.lib.errors import app_error
from rc.lib.payments import assert_can_see_charge, period_label
from rc.runtime import query


@query("receipts:get", args={"sessionToken": v.string(), "chargeId": v.id("charges")})
def get(ctx, args):
    """What the device needs to draw a PDF receipt for a paid charge, for its landlord or linked
    tenant. `concept` is None for rent and the extra's name otherwise. No CLABE and no phones."""
    user = require_user(ctx, args["sessionToken"])
    charge, tenant = assert_can_see_charge(ctx, ctx.db.get(args["chargeId"]), user)
    if charge["status"] != "paid" or not charge.get("paidVia"):
        raise app_error("NO_ENCONTRADO")
    lease = ctx.db.get(charge["leaseId"])
    landlord = ctx.db.get(charge["landlordId"])
    payment = ctx.db.get(charge["paidPaymentId"]) if charge.get("paidPaymentId") else None
    unit = ctx.db.get(lease["unitId"]) if lease else None
    attempt = ctx.db.get(payment["attemptId"]) if payment and payment.get("attemptId") else None
    codi = charge["paidVia"] == "codi"
    out = {
        "folio": f"RC-{charge['numRef']}",
        "landlordName": landlord["name"] if landlord else "",
        "tenantName": tenant["name"] if tenant else "",
        "unitLabel": unit["label"] if unit else "",
        "kind": charge.get("kind") or "rent",
        "concept": receipt_concept_for(charge),
        "period": charge["period"],
        "periodLabel": period_label(charge["period"]),
        "amountCentavos": charge["amountCentavos"],
        "paidAt": charge.get("paidAt"),
        "paidDate": charge.get("paidDate") or "",
        "paidVia": charge["paidVia"],
        "dueDate": charge["dueDate"],
        "daysLate": charge.get("daysLate") or 0,
        "trackingKey": (payment or {}).get("trackingKey") if codi else None,
        "codiFolio": (attempt or {}).get("peyCodiId") if codi else None,
    }
    # Convex omits undefined fields (paidAt, trackingKey, codiFolio; concept is a real null).
    return {k: val for k, val in out.items() if val is not None or k == "concept"}
