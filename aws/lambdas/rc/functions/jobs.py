"""convex/jobs.ts (crons are in rc.handlers.worker.CRONS)"""

from __future__ import annotations

from rc import v
from rc.lib.accounts import can_receive_payments
from rc.lib.app_state import set_state
from rc.lib.charges import ensure_charge, is_rent, lease_covers_period
from rc.lib.links import revoke_lease_links
from rc.lib.notifications import notify_due_tomorrow, notify_late
from rc.lib.payments import open_attempt, request_payment
from rc.lib.time import GRACE_DAYS, add_days, mexico_date, mexico_time_ms, period_of
from rc.runtime import internal_mutation

# Hour (Mexico City) at which notifications decided overnight are delivered.
NOTIFY_HOUR = 9

STUCK_CREATED_MS = 5 * 60_000


def _settle_charge_after_expiry(ctx, charge_id: str) -> None:
    """A sent charge whose attempts have all stopped being pending goes back to "expired"."""
    charge = ctx.db.get(charge_id)
    if not charge or charge["status"] != "sent":
        return
    attempts = ctx.db.query("payment_attempts").with_index("by_charge", charge_id).collect()
    if not any(a["status"] == "pending" for a in attempts):
        ctx.db.patch(charge_id, {"status": "expired"})


def _payable_lease(ctx, lease_id: str) -> dict | None:
    """The lease if it is active and its bank account can receive payments, else None."""
    lease = ctx.db.get(lease_id)
    if not lease or lease["status"] != "active":
        return None
    return lease if can_receive_payments(ctx.db.get(lease["bankAccountId"])) else None


@internal_mutation("jobs:midnight", args={})
def midnight(ctx, args):
    now = ctx.now()
    today = mexico_date(now)
    period = period_of(today)
    set_state(ctx, "today", today)

    charges_created = 0
    leases_ended = 0
    for lease in ctx.db.query("leases").with_index("by_status", "active").collect():
        if lease.get("endDate") and lease["endDate"] < today:
            ctx.db.patch(lease["_id"], {"status": "ended"})
            revoke_lease_links(ctx, lease, now)
            leases_ended += 1
            continue
        if lease_covers_period(lease, period) and ensure_charge(ctx, lease, period):
            charges_created += 1

    # Extras are marked late too, by the same rule, so they read "Atrasado" like rent; nothing is sent.
    marked_late = 0
    late_notify_at = mexico_time_ms(today, NOTIFY_HOUR)
    last_due_still_in_grace = add_days(today, -GRACE_DAYS)
    can_pay: dict[str, dict | None] = {}
    for status in ("scheduled", "sent", "expired"):
        overdue = ctx.db.query("charges").with_index("by_status_due", status, lt=last_due_still_in_grace).collect()
        for charge in overdue:
            if charge["graceEndDate"] >= today:
                continue
            if charge["leaseId"] not in can_pay:
                can_pay[charge["leaseId"]] = _payable_lease(ctx, charge["leaseId"])
            lease = can_pay[charge["leaseId"]]
            # A tenant who could not pay (lease over, or the landlord's account not ACTIVE) is never marked late.
            if not lease or (lease.get("endDate") and charge["dueDate"] > lease["endDate"]):
                continue
            ctx.db.patch(charge["_id"], {"status": "late"})
            notify_late(ctx, charge, late_notify_at)
            marked_late += 1

    attempts_expired = 0
    pending = ctx.db.query("payment_attempts").with_index("by_status_expires", "pending", lt=now).collect()
    created = ctx.db.query("payment_attempts").with_index("by_status_expires", "created").collect()
    stuck = [a for a in created if a["createdAt"] < now - STUCK_CREATED_MS]
    for attempt in [*pending, *stuck]:
        ctx.db.patch(attempt["_id"], {"status": "expired"})
        _settle_charge_after_expiry(ctx, attempt["chargeId"])
        attempts_expired += 1

    invites_expired = 0
    for invite in ctx.db.query("invites").collect():
        if invite["status"] == "pending" and invite["expiresAt"] <= now:
            ctx.db.patch(invite["_id"], {"status": "expired"})
            invites_expired += 1

    set_state(ctx, "lastMidnightRun", str(int(now)))
    return {
        "today": today,
        "chargesCreated": charges_created,
        "leasesEnded": leases_ended,
        "markedLate": marked_late,
        "attemptsExpired": attempts_expired,
        "invitesExpired": invites_expired,
    }


@internal_mutation("jobs:morningPushes", args={})
def morning_pushes(ctx, args):
    """08:07: the due-day push and the end-of-grace reminder, each at most once per rent charge
    ("Otros cobros" extras are only ever requested by a person). Without transactions the marker
    on the charge is not enough against an overlapping run, so each (charge, kind) is also claimed
    with `ctx.db.claim` right before the attempt is inserted. A guard refusal is stored as a failed
    attempt."""
    now = ctx.now()
    today = mexico_date(now)
    due = [
        c
        for c in ctx.db.query("charges").with_index("by_due", today).collect()
        if is_rent(c)
        and not c.get("demoLive")
        and c["status"] in ("scheduled", "expired")
        and c.get("autoDuePushAt") is None
    ]
    reminders = [
        c
        for c in ctx.db.query("charges").with_index("by_due", add_days(today, -GRACE_DAYS)).collect()
        if is_rent(c) and not c.get("demoLive") and c["status"] != "paid" and c.get("autoReminderPushAt") is None
    ]

    sent = 0
    refused = 0
    skipped = 0
    candidates = [(c, "cron_due") for c in due] + [(c, "cron_reminder") for c in reminders]
    for charge, initiated_by in candidates:
        marker = {"autoDuePushAt": now} if initiated_by == "cron_due" else {"autoReminderPushAt": now}
        lease = _payable_lease(ctx, charge["leaseId"])
        # Not claimed: once the account is ACTIVE again a later run the same day may still send.
        if not lease:
            skipped += 1
            continue
        if not ctx.db.claim(f"morning:{initiated_by}:{charge['_id']}"):
            skipped += 1  # an overlapping run already took this one
            continue
        if open_attempt(ctx, charge["_id"], "push", now):
            ctx.db.patch(charge["_id"], marker)
            skipped += 1
            continue
        account = ctx.db.get(lease["bankAccountId"])
        tenant = ctx.db.get(charge["tenantId"])
        ctx.db.patch(charge["_id"], marker)
        result = request_payment(
            ctx,
            {
                "charge": charge,
                "lease": lease,
                "account": account,
                "kind": "push",
                "phone": tenant.get("phone") if tenant else None,
                "initiatedBy": initiated_by,
            },
            "record",
        )
        if result.get("refused"):
            refused += 1
        else:
            sent += 1
    set_state(ctx, "lastMorningRun", str(int(now)))
    return {
        "today": today,
        "dueCandidates": len(due),
        "reminderCandidates": len(reminders),
        "sent": sent,
        "refused": refused,
        "skipped": skipped,
    }


@internal_mutation("jobs:dueTomorrowReminders", args={})
def due_tomorrow_reminders(ctx, args):
    """09:00: "Renta por vencer" to the tenant of every unpaid charge (rent and extras) due
    tomorrow. The notifications log keeps a re-run from telling anyone twice."""
    today = mexico_date(ctx.now())
    charges = ctx.db.query("charges").with_index("by_due", add_days(today, 1)).collect()
    leases: dict[str, dict | None] = {}
    queued = 0
    for charge in charges:
        if charge["status"] == "paid":
            continue
        if charge["leaseId"] not in leases:
            leases[charge["leaseId"]] = ctx.db.get(charge["leaseId"])
        lease = leases[charge["leaseId"]]
        if lease and notify_due_tomorrow(ctx, charge, lease):
            queued += 1
    return {"today": today, "candidates": len(charges), "queued": queued}


@internal_mutation("jobs:expireAttempt", args={"attemptId": v.id("payment_attempts")})
def expire_attempt(ctx, args):
    attempt = ctx.db.get(args["attemptId"])
    if not attempt or attempt["status"] != "pending":
        return False
    if attempt.get("expiresAt") is not None and attempt["expiresAt"] > ctx.now():
        return False
    ctx.db.patch(args["attemptId"], {"status": "expired"})
    _settle_charge_after_expiry(ctx, attempt["chargeId"])
    return True
