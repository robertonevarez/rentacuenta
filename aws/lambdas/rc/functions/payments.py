"""convex/payments.ts"""

from __future__ import annotations

from rc import v
from rc.lib.auth import require_user_for_write
from rc.lib.errors import app_error
from rc.lib.leases import lease_allows_payment
from rc.lib.payments import charge_context, open_attempt, request_payment
from rc.runtime import mutation


@mutation(
    "payments:cobrarAhora",
    args={
        "sessionToken": v.string(),
        "chargeId": v.id("charges"),
        "kind": v.union(v.literal("push"), v.literal("qr")),
    },
)
def cobrar_ahora(ctx, args):
    """Landlord "Cobrar ahora": a push to the tenant's celular, or a QR shown on the landlord's phone.
    An open QR for the charge is returned instead of creating another."""
    user = require_user_for_write(ctx, args["sessionToken"])
    charge = ctx.db.get(args["chargeId"])
    if not charge or charge["landlordId"] != user["_id"]:
        raise app_error("NO_ENCONTRADO")
    lease, account = charge_context(ctx, charge)
    if lease["status"] != "active":
        raise app_error("RENTA_TERMINADA")
    if charge["status"] == "paid":
        raise app_error("YA_PAGADO")
    common = {
        "charge": charge,
        "lease": lease,
        "account": account,
        "initiatedBy": "landlord",
        "initiatedByUserId": user["_id"],
    }
    if args["kind"] == "qr":
        open_ = open_attempt(ctx, charge["_id"], "qr", ctx.now())
        if open_:
            return {"attemptId": open_["_id"]}
        return {"attemptId": request_payment(ctx, {**common, "kind": "qr"}, "throw")["attemptId"]}
    tenant = ctx.db.get(charge["tenantId"])
    phone = tenant.get("phone") if tenant else None
    return {"attemptId": request_payment(ctx, {**common, "kind": "push", "phone": phone}, "throw")["attemptId"]}


@mutation("payments:pagarPush", args={"sessionToken": v.string(), "chargeId": v.id("charges")})
def pagar_push(ctx, args):
    """Tenant "Pagar" in the app: a push to the caller's own celular only. Charges due on or before
    an ended lease's end date can still be paid."""
    user = require_user_for_write(ctx, args["sessionToken"])
    charge = ctx.db.get(args["chargeId"])
    tenant = ctx.db.get(charge["tenantId"]) if charge else None
    if not charge or not tenant or tenant.get("userId") != user["_id"]:
        raise app_error("NO_ENCONTRADO")
    lease, account = charge_context(ctx, charge)
    if not lease_allows_payment(lease, charge):
        raise app_error("RENTA_TERMINADA")
    if charge["status"] == "paid":
        raise app_error("YA_PAGADO")
    result = request_payment(
        ctx,
        {
            "charge": charge,
            "lease": lease,
            "account": account,
            "kind": "push",
            "phone": user["phone"],
            "initiatedBy": "tenant_app",
            "initiatedByUserId": user["_id"],
        },
        "throw",
    )
    return {"attemptId": result["attemptId"]}
