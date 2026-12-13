"""Demo data for the dev deployment and the stage (convex/demo.ts): landlord Carlos Ramírez with five
rentals, each tenant with an account of their own. Everything is relative to the demo date D. See
docs/architecture.md section 7 "Demo seed"."""

from __future__ import annotations

from rc import v
from rc.lib.app_state import set_state, stored_today
from rc.lib.charges import next_num_ref
from rc.lib.crypto import new_url_token, random_bytes, ulid_like
from rc.lib.demo_cast import DEMO_LANDLORD, DEMO_PHONES, DEMO_TENANTS
from rc.lib.env import pey_mode, public_web_url
from rc.lib.errors import app_error
from rc.lib.pey.fake import fake_id
from rc.lib.time import GRACE_DAYS, add_days, add_months, days_between, due_date_for, is_valid_date, period_of
from rc.lib.validation import is_valid_phone, normalize_phone
from rc.runtime import internal_mutation, internal_query

DEMO_BANK_ACCOUNT = {
    "alias": "Cuenta de rentas",
    "holderName": "Carlos Ramírez",
    "clabe": "012180001234567899",
}

UNIT_ADDRESSES = {
    "ana": "Calle Colima 210, Roma Norte, CDMX",
    "luis": "Calle Colima 210, Roma Norte, CDMX",
    "maria": "Calle Colima 210, Roma Norte, CDMX",
    "jorge": "Calle Francisco Sosa 85, Coyoacán, CDMX",
    "sofia": "Av. Insurgentes Sur 1520, Del Valle, CDMX",
}


def paid_run(from_offset: int, days_after_due: list[int]) -> list[dict]:
    """Months of a plan: `paidDaysAfterDue` is the day offset from the due date (negative = early),
    or None for unpaid; `offset` is the month relative to the demo month."""
    return [{"offset": from_offset + i, "paidDaysAfterDue": d} for i, d in enumerate(days_after_due)]


def last_day_of_month(date: str) -> int:
    return int(due_date_for(period_of(date), 31)[8:10])


def demo_plans(demo_date: str) -> list[dict]:
    """The five rentals for demo date D (day d). When the day of the month makes a scenario impossible
    the nearest equivalent is used:
    - Luis (paid earlier this month): on the 1st his pay day is today, paid today.
    - María (due later this month): on the month's last day she is due today.
    - Jorge (this month past grace): needs d >= 5. On the 1st-4th his pay day is the 1st, still in
      grace this month, and last month is the one overdue.
    - Sofía (not yet due this month): on the month's last day she is due today."""
    d = int(demo_date[8:10])
    last = last_day_of_month(demo_date)
    jorge_this_month_late = d >= 5
    if jorge_this_month_late:
        jorge = {
            "key": "jorge",
            "dueDay": max(1, d - 6),
            "months": [*paid_run(-10, [0, 6, 0, 0, 9, 1, 0, 5, 0, 0]), {"offset": 0, "paidDaysAfterDue": None}],
        }
    else:
        jorge = {
            "key": "jorge",
            "dueDay": 1,
            "months": [
                *paid_run(-10, [0, 6, 0, 0, 9, 1, 0, 5, 0]),
                {"offset": -1, "paidDaysAfterDue": None},
                {"offset": 0, "paidDaysAfterDue": None},
            ],
        }
    return [
        {
            "key": "ana",
            "dueDay": d,
            "months": [
                {"offset": -12, "paidDaysAfterDue": 4},
                *paid_run(-11, [0] * 11),
                {"offset": 0, "paidDaysAfterDue": None, "demoLive": True},
            ],
        },
        {
            "key": "luis",
            "dueDay": max(1, d - 5) if d > 1 else 1,
            "months": paid_run(-8, [0, -1, 0, 0, -2, 0, 0, -1, 0]),
        },
        {
            "key": "maria",
            "dueDay": min(d + 5, last),
            "months": [*paid_run(-6, [0, 0, 5, 0, -1, 0]), {"offset": 0, "paidDaysAfterDue": None}],
        },
        jorge,
        {
            "key": "sofia",
            "dueDay": min(d + 2, last),
            "months": [
                *paid_run(-7, [0, 0, 1, 0, 0, 0]),
                {"offset": -1, "paidDaysAfterDue": None},
                {"offset": 0, "paidDaysAfterDue": None},
            ],
        },
    ]


def instant_on(date: str, seed: int) -> int:
    """An instant on `date` between 08:00 and 20:59 Mexico City time (UTC-6)."""
    import datetime as dt

    hour = 8 + (seed % 13)
    minute = (seed * 17) % 60
    midnight = dt.datetime.fromisoformat(f"{date}T00:00:00+00:00").timestamp() * 1000
    return int(midnight + (6 + hour) * 3_600_000 + minute * 60_000)


def random_digits(length: int) -> str:
    return "".join(str(b % 10) for b in random_bytes(length))


def tracking_key_for(paid_date: str) -> str:
    """Shaped like a SPEI clave de rastreo: bank prefix, date, sequence."""
    return f"MBAN0100{paid_date.replace('-', '')}{random_digits(6)}"


def resolve_demo_date(ctx, demo_date: str | None) -> str:
    if demo_date is None:
        return stored_today(ctx)
    if not is_valid_date(demo_date):
        raise app_error("DATOS_INVALIDOS")
    set_state(ctx, "today", demo_date)
    return demo_date


def user_by_phone(ctx, phone: str):
    return ctx.db.query("users").with_index("by_phone", phone).unique()


def insert_charges(ctx, lease: dict, plan: dict, demo_date: str, bank_account_pey_id: str) -> None:
    period = period_of(demo_date)
    for i, month in enumerate(plan["months"]):
        charge_period = add_months(period, month["offset"])
        due_date = due_date_for(charge_period, plan["dueDay"])
        grace_end_date = add_days(due_date, GRACE_DAYS)
        amount = 1 if month.get("demoLive") and pey_mode() == "live" else lease["rentCentavos"]
        base = {
            "leaseId": lease["_id"],
            "landlordId": lease["landlordId"],
            "tenantId": lease["tenantId"],
            "period": charge_period,
            "dueDate": due_date,
            "graceEndDate": grace_end_date,
            "amountCentavos": amount,
            "numRef": next_num_ref(ctx),
            "seeded": True,
        }
        if month.get("demoLive"):
            base["demoLive"] = True
        if month["paidDaysAfterDue"] is None:
            ctx.db.insert("charges", {**base, "status": "late" if grace_end_date < demo_date else "scheduled"})
            continue
        paid_date = add_days(due_date, month["paidDaysAfterDue"])
        paid_at = instant_on(paid_date, i + plan["dueDay"])
        charge_id = ctx.db.insert("charges", {**base, "status": "paid"})
        payment_id = ctx.db.insert(
            "payments",
            {
                "peyTransactionId": f"seed_{ulid_like(paid_at)}",
                "chargeId": charge_id,
                "type": "seed",
                "amountCentavos": amount,
                "datePaid": paid_at,
                "matchedBy": "none",
                "isDuplicate": False,
                "amountMismatch": False,
                "trackingKey": tracking_key_for(paid_date),
                "bankAccountPeyId": bank_account_pey_id,
                "seeded": True,
            },
        )
        ctx.db.patch(
            charge_id,
            {
                "paidVia": "codi",
                "paidAt": paid_at,
                "paidDate": paid_date,
                "daysLate": max(0, days_between(due_date, paid_date)),
                "paidPaymentId": payment_id,
            },
        )


def insert_deposit(ctx, lease: dict, bank_account_pey_id: str) -> None:
    """Ana's deposit: an "Otros cobros" extra of one month's rent, due and paid through CoDi® on the
    lease's first day, a month before her first rent. Never in the current month, so Cobros' numbers
    stay the same."""
    due_date = lease["startDate"]
    paid_at = instant_on(due_date, 3)
    charge_id = ctx.db.insert(
        "charges",
        {
            "leaseId": lease["_id"],
            "landlordId": lease["landlordId"],
            "tenantId": lease["tenantId"],
            "kind": "extra",
            "category": "deposit",
            "label": "Depósito",
            "period": period_of(due_date),
            "dueDate": due_date,
            "graceEndDate": add_days(due_date, GRACE_DAYS),
            "amountCentavos": lease["rentCentavos"],
            "numRef": next_num_ref(ctx),
            "status": "paid",
            "seeded": True,
        },
    )
    payment_id = ctx.db.insert(
        "payments",
        {
            "peyTransactionId": f"seed_{ulid_like(paid_at)}",
            "chargeId": charge_id,
            "type": "seed",
            "amountCentavos": lease["rentCentavos"],
            "datePaid": paid_at,
            "matchedBy": "none",
            "isDuplicate": False,
            "amountMismatch": False,
            "trackingKey": tracking_key_for(due_date),
            "bankAccountPeyId": bank_account_pey_id,
            "seeded": True,
        },
    )
    ctx.db.patch(charge_id, {"paidVia": "codi", "paidAt": paid_at, "paidDate": due_date, "daysLate": 0, "paidPaymentId": payment_id})


def demo_exists(ctx, ana_phone: str | None = None) -> bool:
    """True when the demo is already seeded; raises when a non-demo account holds a demo phone."""
    ana_phone = ana_phone or DEMO_TENANTS["ana"]["phone"]
    existing = []
    for phone in dict.fromkeys([*DEMO_PHONES, ana_phone]):
        user = user_by_phone(ctx, phone)
        if user:
            existing.append(user)
    if not existing:
        return False
    if all(u.get("seeded") for u in existing):
        return True
    raise RuntimeError(
        f"A non-demo account already uses a demo phone ({', '.join(u['phone'] for u in existing)}); remove it first"
    )


def resolve_ana_phone(ana_phone: str | None) -> str:
    """Ana's celular: the demo default, or the tenant iPhone's real CoDi®-registered number so a live
    "Cobrar ahora" reaches a real bank app."""
    if ana_phone is None:
        return DEMO_TENANTS["ana"]["phone"]
    phone = normalize_phone(ana_phone)
    if not is_valid_phone(phone):
        raise app_error("TELEFONO_INVALIDO")
    return phone


def seed_demo(ctx, demo_date: str, ana_phone: str) -> dict:
    from rc.functions.shareLinks import SHARE_CONSENT_TEXT_VERSION, SHARE_LINK_TTL_MS

    def phone_of(key: str) -> str:
        return ana_phone if key == "ana" else DEMO_TENANTS[key]["phone"]

    now = ctx.now()
    landlord_id = ctx.db.insert("users", {**DEMO_LANDLORD, "createdAt": now, "seeded": True})
    tenant_user_ids: dict[str, str] = {}
    for key, spec in DEMO_TENANTS.items():
        tenant_user_ids[key] = ctx.db.insert(
            "users", {"name": spec["name"], "phone": phone_of(key), "createdAt": now, "seeded": True}
        )

    # The fake client reads the registration time from the id and reports ACTIVE after 30 s, so an
    # id stamped a minute ago keeps the account ACTIVE under the 3-hourly poll.
    pey_bank_account_id = fake_id(now - 60_000)
    bank_account_id = ctx.db.insert(
        "bank_accounts",
        {
            "landlordId": landlord_id,
            "peyBankAccountId": pey_bank_account_id,
            **DEMO_BANK_ACCOUNT,
            "entity": "PERSON",
            "status": "ACTIVE",
            "isPeyTestAccount": False,
            "mode": "fake",
            "lastCheckedAt": now,
            "activatedAt": now,
            "createdAt": now - 60_000,
            "seeded": True,
        },
    )

    start_date = f"{add_months(period_of(demo_date), -13)}-01"
    plans = demo_plans(demo_date)
    for plan in plans:
        spec = DEMO_TENANTS[plan["key"]]
        unit_id = ctx.db.insert(
            "units",
            {
                "landlordId": landlord_id,
                "label": spec["unitLabel"],
                "address": UNIT_ADDRESSES[plan["key"]],
                "createdAt": now,
                "seeded": True,
            },
        )
        tenant_id = ctx.db.insert(
            "tenants",
            {
                "landlordId": landlord_id,
                "name": spec["name"],
                "phone": phone_of(plan["key"]),
                "userId": tenant_user_ids[plan["key"]],
                "createdAt": now,
                "seeded": True,
            },
        )
        lease_id = ctx.db.insert(
            "leases",
            {
                "landlordId": landlord_id,
                "unitId": unit_id,
                "tenantId": tenant_id,
                "bankAccountId": bank_account_id,
                "rentCentavos": spec["rentCentavos"],
                "dueDay": plan["dueDay"],
                "startDate": start_date,
                "status": "active",
                "createdFrom": "landlord",
                "seeded": True,
            },
        )
        ctx.db.insert(
            "tenant_links",
            {
                "tenantId": tenant_id,
                "leaseId": lease_id,
                "token": new_url_token(),
                "createdByUserId": landlord_id,
                "createdAt": now,
                "seeded": True,
            },
        )
        lease = ctx.db.get(lease_id)
        insert_charges(ctx, lease, plan, demo_date, pey_bank_account_id)
        if plan["key"] == "ana":
            insert_deposit(ctx, lease, pey_bank_account_id)
    # Ana's lender link, so /r/<token> has real data on dev (see `links` below).
    ctx.db.insert(
        "share_links",
        {
            "tenantUserId": tenant_user_ids["ana"],
            "token": new_url_token(),
            "label": "Demo",
            "consentAt": now,
            "consentTextVersion": SHARE_CONSENT_TEXT_VERSION,
            "createdAt": now,
            "expiresAt": now + SHARE_LINK_TTL_MS,
            "viewCount": 0,
            "seeded": True,
        },
    )
    return {"demoDate": demo_date, "landlordId": landlord_id, "dueDays": {p["key"]: p["dueDay"] for p in plans}}


def delete_demo(ctx) -> dict:
    """Deletes the demo: every `seeded` row, the demo live charge, everything hanging off a seeded charge
    (attempts, payments, declarations, made during the demo or not), the rows the seeded landlord
    created during the demo, and the seeded users' sessions and sign-in codes. Tenant rows of other
    landlords that were linked to a seeded user are unlinked, not deleted."""
    counts: dict[str, int] = {}

    def delete(table: str, id: str) -> None:
        ctx.db.delete(id)
        counts[table] = counts.get(table, 0) + 1

    seeded_users = [u for u in ctx.db.query("users").collect() if u.get("seeded")]
    user_ids = {u["_id"] for u in seeded_users}

    def owned_by_seeded(row: dict) -> bool:
        return row.get("seeded") is True or row["landlordId"] in user_ids

    charges = [c for c in ctx.db.query("charges").collect() if owned_by_seeded(c) or c.get("demoLive")]
    for charge in charges:
        for table in ("payment_attempts", "payments", "declared_payments"):
            for row in ctx.db.query(table).with_index("by_charge", charge["_id"]).collect():
                delete(table, row["_id"])
        delete("charges", charge["_id"])
    for table in ("payment_attempts", "payments", "declared_payments"):
        for row in ctx.db.query(table).collect():
            if row.get("seeded"):
                delete(table, row["_id"])

    leases = [l for l in ctx.db.query("leases").collect() if owned_by_seeded(l)]
    lease_ids = {l["_id"] for l in leases}
    for link in ctx.db.query("tenant_links").collect():
        if link.get("seeded") or link["leaseId"] in lease_ids or link["createdByUserId"] in user_ids:
            delete("tenant_links", link["_id"])
    for lease in leases:
        delete("leases", lease["_id"])

    for tenant in ctx.db.query("tenants").collect():
        if owned_by_seeded(tenant):
            delete("tenants", tenant["_id"])
        elif tenant.get("userId") and tenant["userId"] in user_ids:
            ctx.db.patch(tenant["_id"], {"userId": None})
    for table in ("units", "bank_accounts"):
        for row in ctx.db.query(table).collect():
            if owned_by_seeded(row):
                delete(table, row["_id"])
    for link in ctx.db.query("share_links").collect():
        if link.get("seeded") or link["tenantUserId"] in user_ids:
            delete("share_links", link["_id"])
    for invite in ctx.db.query("invites").collect():
        if invite.get("seeded") or invite["fromUserId"] in user_ids:
            delete("invites", invite["_id"])

    for user in seeded_users:
        for session in ctx.db.query("sessions").with_index("by_user", user["_id"]).collect():
            delete("sessions", session["_id"])
        for code in ctx.db.query("sms_codes").with_index("by_phone", user["phone"]).collect():
            delete("sms_codes", code["_id"])
        for table in ("push_tokens", "notifications"):
            for row in ctx.db.query(table).with_index("by_user", user["_id"]).collect():
                delete(table, row["_id"])
        delete("users", user["_id"])
    return counts


@internal_mutation("demo:seed", args={"demoDate": v.optional(v.string()), "anaPhone": v.optional(v.string())})
def seed(ctx, args):
    """Internal only. Seeds the demo once; a second run is a no-op (use `reset` to start over)."""
    ana_phone = resolve_ana_phone(args.get("anaPhone"))
    if demo_exists(ctx, ana_phone):
        return {"alreadySeeded": True, "demoDate": stored_today(ctx)}
    demo_date = resolve_demo_date(ctx, args.get("demoDate"))
    return {"alreadySeeded": False, **seed_demo(ctx, demo_date, ana_phone)}


@internal_mutation("demo:reset", args={"demoDate": v.optional(v.string()), "anaPhone": v.optional(v.string())})
def reset(ctx, args):
    """Internal only. Deletes the demo (see `delete_demo`) and seeds it again for `demoDate`."""
    ana_phone = resolve_ana_phone(args.get("anaPhone"))
    demo_date = resolve_demo_date(ctx, args.get("demoDate"))
    deleted = delete_demo(ctx)
    if demo_exists(ctx, ana_phone):
        raise RuntimeError("Demo rows remain after the reset delete")
    return {"deleted": deleted, **seed_demo(ctx, demo_date, ana_phone)}


@internal_query("demo:links", args={})
def links(ctx, args):
    """Internal only. The demo's web links for checking the pages on a deployment: Ana's tenant page
    (/t) and lender report (/r) URLs."""
    ana = next((u for u in ctx.db.query("users").collect() if u.get("seeded") and u["name"] == DEMO_TENANTS["ana"]["name"]), None)
    if not ana:
        return None
    tenant = ctx.db.query("tenants").with_index("by_user", ana["_id"]).first()
    tenant_link = None
    if tenant:
        tenant_link = next(
            (l for l in ctx.db.query("tenant_links").with_index("by_tenant", tenant["_id"]).collect() if l.get("revokedAt") is None),
            None,
        )
    now = ctx.now()
    share_link = next(
        (
            l
            for l in ctx.db.query("share_links").with_index("by_tenant_user", ana["_id"]).order("desc").collect()
            if l.get("revokedAt") is None and l["expiresAt"] > now
        ),
        None,
    )
    base = public_web_url()
    return {
        "tenantToken": tenant_link["token"] if tenant_link else None,
        "tenantUrl": f"{base}/t/{tenant_link['token']}" if tenant_link else None,
        "shareToken": share_link["token"] if share_link else None,
        "reportUrl": f"{base}/r/{share_link['token']}" if share_link else None,
    }
