"""convex/reports.ts: the lender report (`/r/[token]`)."""

from __future__ import annotations

from rc import v
from rc.functions.score import month_view, score_for_user
from rc.lib.app_state import stored_today
from rc.lib.links import share_link_status
from rc.lib.score import compute_score
from rc.lib.time import GRACE_DAYS, add_days, add_months, due_date_for, mexico_date, period_of
from rc.runtime import mutation, query

VERIFIED_NOTE = "Verificado con CoDi®"
SAMPLE_TENANT_NAME = "Ana López"

UNAVAILABLE = {"status": "unavailable"}


def report_view(tenant_name: str, result: dict, generated_at: float) -> dict:
    """The lender projection. Built field by field so nothing else can leak: no phones, landlord,
    CLABE or bank, address, declared months, seeded flags, ids or tracking keys."""
    return {
        "status": "ok",
        "tenantName": tenant_name,
        "score": result["score"],
        "tier": result["tier"],
        "monthsCounted": result["monthsCounted"],
        "onTimeMonths": result["onTimeMonths"],
        "streakMonths": result["streakMonths"],
        "totalDaysLate": result["totalDaysLate"],
        "components": [
            {
                "key": c["key"],
                "label": c["label"],
                "points": c["points"],
                "maxPoints": c["maxPoints"],
                "explanation": c["explanation"],
            }
            for c in result["components"]
        ],
        "months": [month_view(m) for m in result["months"]],
        "verifiedNote": VERIFIED_NOTE,
        "generatedAt": generated_at,
        "generatedDate": mexico_date(generated_at),
    }


def active_link(ctx, token: str) -> dict | None:
    """The link if it can be shown: known, not revoked, not expired. Callers never say which check failed."""
    if not token:
        return None
    link = ctx.db.query("share_links").with_index("by_token", token).unique()
    return link if link and share_link_status(link, ctx.now()) == "active" else None


@query("reports:byToken", args={"token": v.string()})
def by_token(ctx, args):
    link = active_link(ctx, args["token"])
    user = ctx.db.get(link["tenantUserId"]) if link else None
    if not link or not user:
        return dict(UNAVAILABLE)
    result = score_for_user(ctx, user["_id"], stored_today(ctx))
    return report_view(user["name"], result, ctx.now())


@mutation("reports:recordView", args={"token": v.string()})
def record_view(ctx, args):
    """Counts a view of a valid link. Always returns null, so it reveals nothing about the token."""
    link = active_link(ctx, args["token"])
    if link:
        ctx.db.patch(link["_id"], {"viewCount": link["viewCount"] + 1, "lastViewedAt": ctx.now()})
    return None


def sample_charges(today: str) -> list[dict]:
    """Ana's history after the demo payment, built in memory relative to today: thirteen months paid
    through CoDi®, the oldest 4 days late and the rest on the due date (the 1st). 83.0 Excelente."""
    current = period_of(today)
    out = []
    for i in range(13):
        period = add_months(current, i - 12)
        due_date = due_date_for(period, 1)
        out.append(
            {
                "period": period,
                "dueDate": due_date,
                "graceEndDate": add_days(due_date, GRACE_DAYS),
                "amountCentavos": 1_250_000,
                "status": "paid",
                "paidVia": "codi",
                "paidDate": add_days(due_date, 4 if i == 0 else 0),
            }
        )
    return out


@query("reports:sample", args={})
def sample(ctx, args):
    """`/r/ejemplo` and the landing card: a fixed sample report. Reads nothing from the database."""
    now = ctx.now()
    today = mexico_date(now)
    return report_view(SAMPLE_TENANT_NAME, compute_score(sample_charges(today), today), now)
