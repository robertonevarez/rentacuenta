"""convex/score.ts plus the database layer of convex/lib/tenantScore.ts (the pure part lives in
rc.lib.tenant_score). Only score:mine and reports/shareLinks may use these helpers."""

from __future__ import annotations

from rc import v
from rc.lib.app_state import stored_today
from rc.lib.auth import require_user
from rc.lib.charges import is_rent
from rc.lib.payments import period_label
from rc.lib.score import compute_score, score_history
from rc.lib.tenant_score import next_step
from rc.runtime import query


def tenant_rentals(ctx, user_id: str) -> dict:
    """Score inputs of one tenant user: every tenant row linked to the user, across landlords, with
    their leases (active and ended) and every rent charge. "Otros cobros" extras never count."""
    tenant_rows = ctx.db.query("tenants").with_index("by_user", user_id).collect()
    leases: list[dict] = []
    charges: list[dict] = []
    for tenant in tenant_rows:
        leases.extend(ctx.db.query("leases").with_index("by_tenant", tenant["_id"]).collect())
        charges.extend(c for c in ctx.db.query("charges").with_index("by_tenant", tenant["_id"]).collect() if is_rent(c))
    return {"hasRentals": len(tenant_rows) > 0, "leases": leases, "charges": charges}


def score_for_user(ctx, user_id: str, today: str) -> dict:
    r = tenant_rentals(ctx, user_id)
    return {"hasRentals": r["hasRentals"], **compute_score(r["charges"], today)}


def score_details_for_user(ctx, user_id: str, today: str) -> dict:
    r = tenant_rentals(ctx, user_id)
    rentals = [
        {"lease": lease, "charges": [c for c in r["charges"] if c["leaseId"] == lease["_id"]]} for lease in r["leases"]
    ]
    return {
        "hasRentals": r["hasRentals"],
        **compute_score(r["charges"], today),
        "history": score_history(r["charges"], today),
        "nextStep": next_step(rentals, today),
    }


def month_view(m: dict) -> dict:
    out = {"period": m["period"], "periodLabel": period_label(m["period"]), "dueDate": m["dueDate"]}
    if m.get("paidDate") is not None:
        out["paidDate"] = m["paidDate"]
    out.update(paid=m["paid"], onTime=m["onTime"], daysLate=m["daysLate"], amountCentavos=m["amountCentavos"])
    return out


@query("score:mine", args={"sessionToken": v.string()})
def mine(ctx, args):
    """"Mi puntaje": the signed-in person's rent score over every charge of every tenant row linked
    to their account. `score` is null until a month counts."""
    user = require_user(ctx, args["sessionToken"])
    today = stored_today(ctx)
    result = score_details_for_user(ctx, user["_id"], today)
    ns = result["nextStep"]
    return {
        "today": today,
        "hasRentals": result["hasRentals"],
        "score": result["score"],
        "tier": result["tier"],
        "monthsCounted": result["monthsCounted"],
        "onTimeMonths": result["onTimeMonths"],
        "streakMonths": result["streakMonths"],
        "totalDaysLate": result["totalDaysLate"],
        "components": result["components"],
        "months": [month_view(m) for m in result["months"]],
        "history": [
            {"period": h["period"], "periodLabel": period_label(h["period"]), "score": h["score"], "tier": h["tier"]}
            for h in result["history"]
        ],
        "nextStep": ns
        and {
            "period": ns["period"],
            "periodLabel": period_label(ns["period"]),
            "dueDate": ns["dueDate"],
            "graceEndDate": ns["graceEndDate"],
            "amountCentavos": ns["amountCentavos"],
            "scoreIfOnTime": ns["scoreIfOnTime"],
            "tierIfOnTime": ns["tierIfOnTime"],
            "scoreIfLate": ns["scoreIfLate"],
            "tierIfLate": ns["tierIfLate"],
        },
    }
