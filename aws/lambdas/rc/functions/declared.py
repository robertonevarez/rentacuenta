"""convex/declared.ts"""

from __future__ import annotations

from rc import v
from rc.lib.accounts import can_receive_payments
from rc.lib.app_state import stored_today
from rc.lib.auth import require_user_for_write
from rc.lib.errors import app_error
from rc.lib.payments import is_open_attempt
from rc.lib.time import days_between, is_valid_date
from rc.runtime import mutation

MAX_NOTE_LENGTH = 200


def _owned_charge(ctx, user: dict, charge_id: str) -> dict:
    charge = ctx.db.get(charge_id)
    if not charge or charge["landlordId"] != user["_id"]:
        raise app_error("NO_ENCONTRADO")
    return charge


def _charge_attempts(ctx, charge_id: str) -> list[dict]:
    return ctx.db.query("payment_attempts").with_index("by_charge", charge_id).collect()


def _computed_unpaid_status(ctx, charge: dict, attempts: list[dict], today: str) -> str:
    """The status an unpaid charge would have now, by the same rules as the midnight job: late once
    grace is over (unless the tenant could not pay: lease ended, due after its end, or the account
    not ACTIVE), expired when a request was already sent and is over, otherwise scheduled."""
    lease = ctx.db.get(charge["leaseId"])
    account = ctx.db.get(lease["bankAccountId"]) if lease else None
    could_pay = bool(
        lease
        and lease["status"] == "active"
        and can_receive_payments(account)
        and (lease.get("endDate") is None or charge["dueDate"] <= lease["endDate"])
    )
    if charge["graceEndDate"] < today and could_pay:
        return "late"
    return "expired" if any(a["status"] in ("pending", "expired") for a in attempts) else "scheduled"


@mutation(
    "declared:declare",
    args={
        "sessionToken": v.string(),
        "chargeId": v.id("charges"),
        "paidDate": v.string(),
        "method": v.union(v.literal("efectivo"), v.literal("transferencia"), v.literal("otro")),
        "note": v.optional(v.string()),
    },
)
def declare(ctx, args):
    """Landlord "Marcar como pagado" for rent received outside CoDi® (cash, a transfer). The charge
    shows "Pagado · sin CoDi®" and never counts toward the score or appears on the lender report."""
    user = require_user_for_write(ctx, args["sessionToken"])
    charge = _owned_charge(ctx, user, args["chargeId"])
    today = stored_today(ctx)
    if not is_valid_date(args["paidDate"]) or args["paidDate"] > today:
        raise app_error("DATOS_INVALIDOS")
    note = (args.get("note") or "").strip() or None
    if note and len(note) > MAX_NOTE_LENGTH:
        raise app_error("DATOS_INVALIDOS")
    if charge["status"] == "paid":
        raise app_error("YA_PAGADO")
    now = ctx.now()
    # A request still open could be paid through CoDi® a moment later; the tenant's real payment wins.
    if any(is_open_attempt(a, now) for a in _charge_attempts(ctx, charge["_id"])):
        raise app_error("SOLICITUD_PENDIENTE")
    doc = {
        "chargeId": charge["_id"],
        "leaseId": charge["leaseId"],
        "landlordId": user["_id"],
        "paidDate": args["paidDate"],
        "amountCentavos": charge["amountCentavos"],
        "method": args["method"],
        "declaredAt": now,
    }
    if note:
        doc["note"] = note
    declared_id = ctx.db.insert("declared_payments", doc)
    ctx.db.patch(
        charge["_id"],
        {
            "status": "paid",
            "paidVia": "declared",
            "paidDate": args["paidDate"],
            "daysLate": max(0, days_between(charge["dueDate"], args["paidDate"])),
        },
    )
    return {"declaredPaymentId": declared_id}


@mutation("declared:undo", args={"sessionToken": v.string(), "chargeId": v.id("charges")})
def undo(ctx, args):
    """Undoes the latest declaration and puts the charge back in the status its dates give it."""
    user = require_user_for_write(ctx, args["sessionToken"])
    charge = _owned_charge(ctx, user, args["chargeId"])
    if charge["status"] != "paid" or charge.get("paidVia") != "declared":
        raise app_error("NO_DECLARADO")
    now = ctx.now()
    for row in ctx.db.query("declared_payments").with_index("by_charge", charge["_id"]).collect():
        if row.get("undoneAt") is None:
            ctx.db.patch(row["_id"], {"undoneAt": now})
    status = _computed_unpaid_status(ctx, charge, _charge_attempts(ctx, charge["_id"]), stored_today(ctx))
    ctx.db.patch(
        charge["_id"],
        {"status": status, "paidVia": None, "paidDate": None, "daysLate": None, "paidAt": None},
    )
    return {"status": status}
