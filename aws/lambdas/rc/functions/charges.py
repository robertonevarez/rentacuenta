"""convex/charges.ts"""

from __future__ import annotations

import re
import unicodedata

from rc import v
from rc.lib.accounts import can_receive_payments
from rc.lib.app_state import stored_today
from rc.lib.auth import assert_owned, require_user, require_user_for_write
from rc.lib.charges import extra_label_for, is_rent, next_num_ref
from rc.lib.errors import app_error
from rc.lib.leases import lease_allows_payment
from rc.lib.notifications import notify_new_charge
from rc.lib.payments import is_open_attempt, latest_attempt_of
from rc.lib.status import badge_for
from rc.lib.time import GRACE_DAYS, add_days, is_valid_date, period_of
from rc.lib.validation import is_valid_centavos
from rc.runtime import mutation, query

# Same ceiling as the rent the app accepts: one million pesos.
MAX_EXTRA_CENTAVOS = 100_000_000
RENT_HISTORY_LENGTH = 12
PERIOD_PATTERN = re.compile(r"^\d{4}-\d{2}$")
UNPAID_STATUSES = ["scheduled", "sent", "expired", "late"]

EXTRA_CATEGORY = v.union(*[v.literal(c) for c in ("deposit", "maintenance", "water", "electricity", "gas", "other")])


def _es(s: str) -> tuple:
    """Approximation of localeCompare(_, "es"): accents and case matter only as tie-breakers."""
    base = "".join(c for c in unicodedata.normalize("NFD", s) if not unicodedata.combining(c))
    return (base.casefold(), s.casefold(), s)


def _undefined_dropped(d: dict, *keys: str) -> dict:
    """Convex omits `undefined` fields from results; None here means undefined, so drop those keys."""
    for k in keys:
        if d.get(k) is None:
            d.pop(k, None)
    return d


def _kind_fields(charge: dict) -> dict:
    return _undefined_dropped(
        {"kind": charge.get("kind") or "rent", "category": charge.get("category"), "label": charge.get("label")},
        "category",
        "label",
    )


def _lease_charges(ctx, lease_id: str) -> list[dict]:
    """A lease's last 12 rent charges (newest first) followed by every extra (newest first)."""
    all_ = ctx.db.query("charges").with_index("by_lease_period", lease_id).order("desc").collect()
    rent = [c for c in all_ if is_rent(c)][:RENT_HISTORY_LENGTH]
    extras = [c for c in all_ if not is_rent(c)]
    # newest due date first, then newest created
    extras.sort(key=lambda c: (c["dueDate"], c["_creationTime"]), reverse=True)
    return rent + extras


def _project_history(ctx, charge: dict) -> dict:
    return _undefined_dropped(
        {
            "_id": charge["_id"],
            **_kind_fields(charge),
            "period": charge["period"],
            "dueDate": charge["dueDate"],
            "amountCentavos": charge["amountCentavos"],
            "status": charge["status"],
            "paidVia": charge.get("paidVia"),
            "paidDate": charge.get("paidDate"),
            "badge": badge_for(charge),
            "latestAttempt": latest_attempt_of(ctx, charge["_id"]),
        },
        "paidVia",
        "paidDate",
    )


def _project_row(ctx, charge: dict) -> dict:
    lease = ctx.db.get(charge["leaseId"])
    unit = ctx.db.get(lease["unitId"]) if lease else None
    tenant = ctx.db.get(charge["tenantId"])
    return {
        "row": _undefined_dropped({
            "_id": charge["_id"],
            **_kind_fields(charge),
            "leaseId": charge["leaseId"],
            "unitLabel": unit["label"] if unit else "",
            "tenantName": tenant["name"] if tenant else "",
            "period": charge["period"],
            "dueDate": charge["dueDate"],
            "amountCentavos": charge["amountCentavos"],
            "status": charge["status"],
            "paidVia": charge.get("paidVia"),
            "paidDate": charge.get("paidDate"),
            "badge": badge_for(charge),
            "latestAttempt": latest_attempt_of(ctx, charge["_id"]),
            "leaseEnded": bool(lease and lease["status"] == "ended"),
        }, "paidVia", "paidDate"),
        "leaseActive": bool(lease and lease["status"] == "active"),
        "tenantCanPay": lease is not None and lease_allows_payment(lease, charge),
    }


def _sort_rows(rows: list[dict]) -> None:
    rows.sort(key=lambda r: (r["dueDate"], _es(r["unitLabel"])))


@query("charges:listForLandlord", args={"sessionToken": v.string(), "period": v.optional(v.string())})
def list_for_landlord(ctx, args):
    """Landlord home ("Cobros"). `rows` is the shown month only; `overdue` is every unpaid charge
    from an earlier month the tenant can still pay, oldest first. Never includes score data."""
    user = require_user(ctx, args["sessionToken"])
    today = stored_today(ctx)
    p = args.get("period")
    period = p if p and PERIOD_PATTERN.match(p) else period_of(today)
    charges = ctx.db.query("charges").with_index("by_landlord_period", user["_id"], period).collect()
    rows = [_project_row(ctx, c)["row"] for c in charges]
    _sort_rows(rows)

    earlier: list[dict] = []
    for status in UNPAID_STATUSES:
        earlier.extend(
            ctx.db.query("charges").with_index("by_landlord_status_period", user["_id"], status, lt=period).collect()
        )
    projected = [_project_row(ctx, c) for c in earlier]
    overdue = [r["row"] for r in projected if r["tenantCanPay"]]
    _sort_rows(overdue)
    # Historial's row on Cobros shows once there is a month before the current one to look back on.
    earliest = ctx.db.query("charges").with_index("by_landlord_period", user["_id"], lt=period_of(today)).first()
    return {"today": today, "period": period, "rows": rows, "overdue": overdue, "hasHistory": earliest is not None}


@query("charges:listForLandlordMonth", args={"sessionToken": v.string(), "period": v.string()})
def list_for_landlord_month(ctx, args):
    """Historial, one month: every charge whose period is `period`, earliest due first."""
    user = require_user(ctx, args["sessionToken"])
    if not PERIOD_PATTERN.match(args["period"]):
        raise app_error("DATOS_INVALIDOS")
    today = stored_today(ctx)
    charges = ctx.db.query("charges").with_index("by_landlord_period", user["_id"], args["period"]).collect()
    rows = [_project_row(ctx, c)["row"] for c in charges]
    _sort_rows(rows)
    return {"today": today, "period": args["period"], "rows": rows}


@query("charges:historyForLandlord", args={"sessionToken": v.string()})
def history_for_landlord(ctx, args):
    """Historial: what the landlord collected month by month, newest first, plus per-year totals."""
    user = require_user(ctx, args["sessionToken"])
    today = stored_today(ctx)
    period = period_of(today)
    charges = ctx.db.query("charges").with_index("by_landlord_period", user["_id"], lte=period).order("desc").collect()
    months: list[dict] = []
    for charge in charges:
        month = months[-1] if months else None
        if month is None or month["period"] != charge["period"]:
            month = {
                "period": charge["period"],
                "collectedCentavos": 0,
                "dueCentavos": 0,
                "chargeCount": 0,
                "paidCount": 0,
                "lateCount": 0,
            }
            months.append(month)
        month["chargeCount"] += 1
        month["dueCentavos"] += charge["amountCentavos"]
        if charge["status"] == "paid":
            month["paidCount"] += 1
            month["collectedCentavos"] += charge["amountCentavos"]
        elif charge["status"] == "late":
            month["lateCount"] += 1
    years: list[dict] = []
    for month in months:
        year = month["period"][:4]
        total = years[-1] if years else None
        if total is None or total["year"] != year:
            total = {"year": year, "collectedCentavos": 0, "dueCentavos": 0}
            years.append(total)
        total["collectedCentavos"] += month["collectedCentavos"]
        total["dueCentavos"] += month["dueCentavos"]
    return {"today": today, "period": period, "months": months, "years": years}


@query("charges:getForLandlord", args={"sessionToken": v.string(), "chargeId": v.id("charges")})
def get_for_landlord(ctx, args):
    """Charge detail for its landlord: the Cobros row plus the active declaration, if any."""
    user = require_user(ctx, args["sessionToken"])
    charge = assert_owned(ctx.db.get(args["chargeId"]), user)
    projected = _project_row(ctx, charge)
    declarations = ctx.db.query("declared_payments").with_index("by_charge", charge["_id"]).collect()
    active = None
    if charge.get("paidVia") == "declared":
        active = next((d for d in declarations if d.get("undoneAt") is None), None)
    return _undefined_dropped(
        {
            **projected["row"],
            "leaseActive": projected["leaseActive"],
            "graceEndDate": charge.get("graceEndDate"),
            "daysLate": charge.get("daysLate"),
            "declared": (
                _undefined_dropped(
                    {
                        "paidDate": active["paidDate"],
                        "method": active["method"],
                        "note": active.get("note"),
                        "declaredAt": active["declaredAt"],
                    },
                    "note",
                )
                if active
                else None
            ),
        },
        "graceEndDate",
        "daysLate",
    )


@query("charges:listForLease", args={"sessionToken": v.string(), "leaseId": v.id("leases")})
def list_for_lease(ctx, args):
    """Rental detail: the lease's last 12 rent charges, newest first, then every extra."""
    user = require_user(ctx, args["sessionToken"])
    assert_owned(ctx.db.get(args["leaseId"]), user)
    return [_project_history(ctx, c) for c in _lease_charges(ctx, args["leaseId"])]


@query("charges:listForTenant", args={"sessionToken": v.string()})
def list_for_tenant(ctx, args):
    """Rentals the signed-in person pays or paid, active first. Never includes the landlord's
    phone or CLABE."""
    user = require_user(ctx, args["sessionToken"])
    rentals = []
    for tenant in ctx.db.query("tenants").with_index("by_user", user["_id"]).collect():
        for lease in ctx.db.query("leases").with_index("by_tenant", tenant["_id"]).collect():
            unit = ctx.db.get(lease["unitId"])
            landlord = ctx.db.get(lease["landlordId"])
            charges = _lease_charges(ctx, lease["_id"])
            rentals.append(
                {
                    "leaseId": lease["_id"],
                    "unitLabel": unit["label"] if unit else "",
                    "landlordName": landlord["name"] if landlord else "",
                    "rentCentavos": lease["rentCentavos"],
                    "dueDay": lease["dueDay"],
                    "startDate": lease["startDate"],
                    **({"endDate": lease["endDate"]} if lease.get("endDate") is not None else {}),
                    "status": lease["status"],
                    "charges": [
                        {
                            **_project_history(ctx, c),
                            "payable": c["status"] != "paid" and lease_allows_payment(lease, c),
                        }
                        for c in charges
                    ],
                }
            )
    rentals.sort(key=lambda r: (int(r["status"] != "active"), _es(r["unitLabel"])))
    return rentals


@mutation(
    "charges:createExtra",
    args={
        "sessionToken": v.string(),
        "leaseId": v.id("leases"),
        "category": EXTRA_CATEGORY,
        "label": v.optional(v.string()),
        "amountCentavos": v.number(),
        "dueDate": v.string(),
    },
)
def create_extra(ctx, args):
    """"Nuevo cobro" ("Otros cobros"): a one-off charge on the landlord's active lease."""
    user = require_user_for_write(ctx, args["sessionToken"])
    lease = assert_owned(ctx.db.get(args["leaseId"]), user)
    if lease["status"] != "active":
        raise app_error("RENTA_TERMINADA")
    label = extra_label_for(args["category"], args.get("label"))
    if label is None:
        raise app_error("DATOS_INVALIDOS")
    amount = args["amountCentavos"]
    if not is_valid_centavos(amount) or amount > MAX_EXTRA_CENTAVOS:
        raise app_error("DATOS_INVALIDOS")
    today = stored_today(ctx)
    due_date = args["dueDate"]
    if not is_valid_date(due_date) or due_date < add_days(today, -366) or due_date > add_days(today, 366):
        raise app_error("DATOS_INVALIDOS")
    if lease.get("endDate") is not None and due_date > lease["endDate"]:
        raise app_error("DATOS_INVALIDOS")
    grace_end_date = add_days(due_date, GRACE_DAYS)
    account = ctx.db.get(lease["bankAccountId"])
    # Same rule as the midnight job, so a back-dated extra does not read "Pendiente" until tomorrow.
    status = "late" if grace_end_date < today and can_receive_payments(account) else "scheduled"
    charge_id = ctx.db.insert(
        "charges",
        {
            "leaseId": lease["_id"],
            "landlordId": lease["landlordId"],
            "tenantId": lease["tenantId"],
            "kind": "extra",
            "category": args["category"],
            "label": label,
            "period": period_of(due_date),
            "dueDate": due_date,
            "graceEndDate": grace_end_date,
            "amountCentavos": amount,
            "numRef": next_num_ref(ctx),
            "status": status,
        },
    )
    notify_new_charge(ctx, ctx.db.get(charge_id), user["name"])
    return charge_id


@mutation("charges:deleteExtra", args={"sessionToken": v.string(), "chargeId": v.id("charges")})
def delete_extra(ctx, args):
    """"Eliminar cobro": deletes an unpaid extra with no request in flight, with its closed requests
    and undone declarations. Rent charges and anything money already reached are refused."""
    user = require_user_for_write(ctx, args["sessionToken"])
    charge = assert_owned(ctx.db.get(args["chargeId"]), user)
    if is_rent(charge):
        raise app_error("DATOS_INVALIDOS")
    if charge["status"] == "paid":
        raise app_error("YA_PAGADO")
    attempts = ctx.db.query("payment_attempts").with_index("by_charge", charge["_id"]).collect()
    payment = ctx.db.query("payments").with_index("by_charge", charge["_id"]).first()
    declarations = ctx.db.query("declared_payments").with_index("by_charge", charge["_id"]).collect()
    now = ctx.now()
    if any(is_open_attempt(a, now) for a in attempts):
        raise app_error("SOLICITUD_PENDIENTE")
    if payment:
        raise app_error("YA_PAGADO")
    for attempt in attempts:
        ctx.db.delete(attempt["_id"])
    for declaration in declarations:
        ctx.db.delete(declaration["_id"])
    ctx.db.delete(charge["_id"])
    return None
