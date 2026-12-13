"""Charge helpers (convex/lib/charges.ts). Charges, leases and attempts are plain dicts."""

from __future__ import annotations

import re

from .app_state import get_state, set_state
from .time import GRACE_DAYS, add_days, due_date_for, next_period, period_of

MAX_NUM_REF = 9_999_999

# Keeps "Agua nov 2026 Depto 3"-style CoDi® concepts within 40 characters for most unit labels.
MAX_EXTRA_LABEL_LENGTH = 24

CATEGORY_LABELS = {
    "deposit": "Depósito",
    "maintenance": "Mantenimiento",
    "water": "Agua",
    "electricity": "Luz",
    "gas": "Gas",
}


def is_rent(charge: dict) -> bool:
    """Monthly rent, as opposed to an "Otros cobros" extra. Charges stored before extras have no kind."""
    return charge.get("kind") != "extra"


def extra_label_for(category: str, label: str | None) -> str | None:
    """The stored label of an extra: the category's name, or the trimmed "Otro" text. None when invalid."""
    if category != "other":
        return CATEGORY_LABELS[category]
    trimmed = re.sub(r"\s+", " ", label or "").strip()
    if len(trimmed) == 0 or len(trimmed) > MAX_EXTRA_LABEL_LENGTH:
        return None
    return trimmed


def receipt_concept_for(charge: dict) -> str | None:
    """What a receipt says the money was for: None for rent (the month says it), else the extra's name."""
    if is_rent(charge):
        return None
    if charge.get("category") == "deposit":
        return "Depósito en garantía"
    return charge.get("label") or "Otro cobro"


def rent_charge_for(ctx, lease_id: str, period: str) -> dict | None:
    """The lease's monthly rent charge for `period`, ignoring extras due that month."""
    charges = ctx.db.query("charges").with_index("by_lease_period", lease_id, period).collect()
    return next((c for c in charges if is_rent(c)), None)


def next_num_ref(ctx) -> str:
    seq = int(get_state(ctx, "numRefSeq") or "0")
    for _ in range(1000):
        seq = (seq % MAX_NUM_REF) + 1
        candidate = str(seq)
        in_use = ctx.db.query("charges").with_index("by_num_ref", candidate).first()
        if not in_use:
            set_state(ctx, "numRefSeq", candidate)
            return candidate
    raise RuntimeError("No free numRef found")


def lease_start_date_for(today: str, due_day: int) -> str:
    """The only start date a new lease may have: today, unless this month's pay day has already
    passed, then the 1st of next month, so a new lease never opens with an overdue charge."""
    period = period_of(today)
    if due_date_for(period, due_day) >= today:
        return today
    return f"{next_period(period)}-01"


def due_date_in_lease(lease: dict, due_date: str) -> bool:
    if due_date < lease["startDate"]:
        return False
    if lease.get("endDate") and due_date > lease["endDate"]:
        return False
    return True


def lease_covers_period(lease: dict, period: str) -> bool:
    if lease.get("status") != "active":
        return False
    return due_date_in_lease(lease, due_date_for(period, lease["dueDay"]))


def _charge_terms(lease: dict, period: str) -> dict:
    due_date = due_date_for(period, lease["dueDay"])
    return {"dueDate": due_date, "graceEndDate": add_days(due_date, GRACE_DAYS), "amountCentavos": lease["rentCentavos"]}


def ensure_charge(ctx, lease: dict, period: str) -> str | None:
    """Inserts the lease's rent charge for `period` unless it already exists. Returns the new id or None."""
    if not due_date_in_lease(lease, due_date_for(period, lease["dueDay"])):
        return None
    if rent_charge_for(ctx, lease["_id"], period):
        return None
    return ctx.db.insert(
        "charges",
        {
            "leaseId": lease["_id"],
            "landlordId": lease["landlordId"],
            "tenantId": lease["tenantId"],
            "period": period,
            **_charge_terms(lease, period),
            "numRef": next_num_ref(ctx),
            "status": "scheduled",
        },
    )


def is_charge_editable(ctx, charge: dict) -> bool:
    """Unpaid, never requested or with every request over: safe to re-derive."""
    if charge["status"] not in ("scheduled", "expired"):
        return False
    attempts = ctx.db.query("payment_attempts").with_index("by_charge", charge["_id"]).collect()
    return not any(a["status"] in ("created", "pending") for a in attempts)


def _remove_charge_if_untouched(ctx, charge: dict) -> bool:
    """Editable, and no money or declaration ever pointed at it, so deleting loses no history."""
    if not is_charge_editable(ctx, charge):
        return False
    payment = ctx.db.query("payments").with_index("by_charge", charge["_id"]).first()
    declared = ctx.db.query("declared_payments").with_index("by_charge", charge["_id"]).first()
    if payment or declared:
        return False
    for attempt in ctx.db.query("payment_attempts").with_index("by_charge", charge["_id"]).collect():
        ctx.db.delete(attempt["_id"])
    ctx.db.delete(charge["_id"])
    return True


def remove_charges_after_end(ctx, lease: dict) -> int:
    """Deletes the lease's untouched charges due after its end date."""
    end_date = lease.get("endDate")
    if not end_date:
        return 0
    charges = ctx.db.query("charges").with_index("by_lease_period", lease["_id"], gte=period_of(end_date)).collect()
    removed = 0
    for charge in charges:
        if charge["dueDate"] > end_date and _remove_charge_if_untouched(ctx, charge):
            removed += 1
    return removed


def sync_current_charge(ctx, lease: dict, today: str) -> None:
    """Brings the current period's charge in line with the lease's terms after they change:
    re-derives amount and dates while the charge is still editable, drops it when the lease no
    longer covers the period, and creates it when the lease now does."""
    period = period_of(today)
    charge = rent_charge_for(ctx, lease["_id"], period)
    if not charge:
        if lease_covers_period(lease, period):
            ensure_charge(ctx, lease, period)
        return
    if not lease_covers_period(lease, period):
        _remove_charge_if_untouched(ctx, charge)
        return
    if is_charge_editable(ctx, charge):
        ctx.db.patch(charge["_id"], _charge_terms(lease, period))
