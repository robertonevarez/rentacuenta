"""Push notification copy and queueing (convex/lib/notifications.ts). `Copy` is {"title", "body"};
charges are dicts."""

from __future__ import annotations


from .charges import is_rent
from .leases import lease_allows_payment
from .payments import month_name

NOTIFICATION_KINDS = ("payment_received", "due_tomorrow", "late", "new_charge", "test")
FALLBACK_TENANT_NAME = "Tu inquilino"


def pesos_short(centavos: int) -> str:
    """850_000 -> "$8,500", 35_050 -> "$350.50": the app's `Money.short`."""
    whole, cents = divmod(int(centavos), 100)
    grouped = f"{whole:,}"
    return f"${grouped}" if cents == 0 else f"${grouped}.{cents:02d}"


def _extra_name(charge: dict) -> str:
    return charge.get("label") or "Otro cobro"


def payment_received_copy(tenant_name: str, charge: dict) -> dict:
    amount = pesos_short(charge["amountCentavos"])
    what = f"de la renta de {month_name(charge['period'])}" if is_rent(charge) else f"de {_extra_name(charge)}"
    return {"title": "Pago recibido", "body": f"{tenant_name} pagó {amount} {what}."}


def due_tomorrow_copy(charge: dict) -> dict:
    amount = pesos_short(charge["amountCentavos"])
    if is_rent(charge):
        return {"title": "Renta por vencer", "body": f"Tu renta de {amount} vence mañana."}
    return {"title": "Cobro por vencer", "body": f"Tu cobro de {_extra_name(charge)} de {amount} vence mañana."}


def late_copy(role: str, tenant_name: str, charge: dict) -> dict:
    if is_rent(charge):
        month = month_name(charge["period"])
        if role == "tenant":
            return {"title": "Renta atrasada", "body": f"Tu renta de {month} está atrasada. Puedes pagarla con CoDi® desde la app."}
        return {"title": "Renta atrasada", "body": f"La renta de {month} de {tenant_name} está atrasada."}
    name = _extra_name(charge)
    if role == "tenant":
        return {"title": "Cobro atrasado", "body": f"Tu cobro de {name} está atrasado. Puedes pagarlo con CoDi® desde la app."}
    return {"title": "Cobro atrasado", "body": f"El cobro de {name} de {tenant_name} está atrasado."}


def new_charge_copy(landlord_name: str, charge: dict) -> dict:
    return {
        "title": "Nuevo cobro",
        "body": f"{landlord_name} te agregó un cobro de {_extra_name(charge)} por {pesos_short(charge['amountCentavos'])}.",
    }


def queue_notification(ctx, args: dict) -> str | None:
    """Records one notification and schedules its delivery (never sent inside the mutation).
    Returns None, recording nothing, when the person has no device registered or was already told
    about this charge: each (kind, charge, person) is notified at most once.

    `args`: kind, userId, role?, chargeId?, copy, deliverAt?."""
    device = ctx.db.query("push_tokens").with_index("by_user", args["userId"]).first()
    if not device:
        return None
    if args.get("chargeId"):
        seen = (
            ctx.db.query("notifications")
            .with_index("by_kind_charge_user", args["kind"], args["chargeId"], args["userId"])
            .first()
        )
        if seen:
            return None
    now = ctx.now()
    deliver_at = args.get("deliverAt")
    if deliver_at is None or deliver_at <= now:
        deliver_at = None
    doc = {
        "kind": args["kind"],
        "userId": args["userId"],
        "title": args["copy"]["title"],
        "body": args["copy"]["body"],
        "status": "queued",
        "createdAt": now,
    }
    if args.get("role") is not None:
        doc["role"] = args["role"]
    if args.get("chargeId") is not None:
        doc["chargeId"] = args["chargeId"]
    if deliver_at is not None:
        doc["deliverAt"] = deliver_at
    notification_id = ctx.db.insert("notifications", doc)
    if deliver_at is not None:
        ctx.scheduler.run_at(deliver_at, "push:deliver", {"notificationId": notification_id})
    else:
        ctx.scheduler.run_after(0, "push:deliver", {"notificationId": notification_id})
    return notification_id


def _tenant_user_of(ctx, charge: dict) -> tuple[dict | None, str | None]:
    """The tenant row and, when it is still linked to an account, that account's user id."""
    tenant = ctx.db.get(charge["tenantId"])
    return tenant, (tenant or {}).get("userId")


def notify_payment_received(ctx, charge: dict) -> str | None:
    """"Pago recibido" to the landlord, for a payment that reached the charge through CoDi®."""
    tenant, _ = _tenant_user_of(ctx, charge)
    return queue_notification(
        ctx,
        {
            "kind": "payment_received",
            "userId": charge["landlordId"],
            "role": "landlord",
            "chargeId": charge["_id"],
            "copy": payment_received_copy((tenant or {}).get("name") or FALLBACK_TENANT_NAME, charge),
        },
    )


def notify_due_tomorrow(ctx, charge: dict, lease: dict) -> str | None:
    """"Renta por vencer" to the tenant the day before the due date, while the tenant can still pay it."""
    if charge["status"] == "paid" or lease.get("status") != "active" or not lease_allows_payment(lease, charge):
        return None
    if lease.get("endDate") is not None and charge["dueDate"] > lease["endDate"]:
        return None
    _, user_id = _tenant_user_of(ctx, charge)
    if not user_id:
        return None
    return queue_notification(
        ctx,
        {
            "kind": "due_tomorrow",
            "userId": user_id,
            "role": "tenant",
            "chargeId": charge["_id"],
            "copy": due_tomorrow_copy(charge),
        },
    )


def notify_late(ctx, charge: dict, deliver_at: float) -> None:
    """"Renta atrasada" to the tenant and the landlord, the day the midnight job marks the charge
    late. Delivered at `deliver_at` (09:00) rather than at midnight; a charge paid by then is skipped."""
    tenant, user_id = _tenant_user_of(ctx, charge)
    tenant_name = (tenant or {}).get("name") or FALLBACK_TENANT_NAME
    if user_id:
        queue_notification(
            ctx,
            {
                "kind": "late",
                "userId": user_id,
                "role": "tenant",
                "chargeId": charge["_id"],
                "copy": late_copy("tenant", tenant_name, charge),
                "deliverAt": deliver_at,
            },
        )
    queue_notification(
        ctx,
        {
            "kind": "late",
            "userId": charge["landlordId"],
            "role": "landlord",
            "chargeId": charge["_id"],
            "copy": late_copy("landlord", tenant_name, charge),
            "deliverAt": deliver_at,
        },
    )


def notify_new_charge(ctx, charge: dict, landlord_name: str) -> str | None:
    """"Nuevo cobro" to the tenant when the landlord adds an extra."""
    _, user_id = _tenant_user_of(ctx, charge)
    if not user_id:
        return None
    return queue_notification(
        ctx,
        {
            "kind": "new_charge",
            "userId": user_id,
            "role": "tenant",
            "chargeId": charge["_id"],
            "copy": new_charge_copy(landlord_name, charge),
        },
    )
