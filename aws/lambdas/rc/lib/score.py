"""The rent score (reference/architecture.md section 7). Pure: no I/O, standard library only.

Port of reference/convex/lib/score.ts. Charges are dicts with the Charge keys (period, dueDate,
graceEndDate, amountCentavos, status, paidVia, paidDate, kind); results use camelCase keys.
"""

from __future__ import annotations

from datetime import date, timedelta

MAX_DAYS_LATE = 15
HISTORY_CAP = 24
STREAK_CAP = 12


def _parse(d: str) -> date:
    return date(int(d[0:4]), int(d[5:7]), int(d[8:10]))


def days_between(start: str, end: str) -> int:
    """Whole days from `start` to `end` (both YYYY-MM-DD); negative when `end` is earlier."""
    return (_parse(end) - _parse(start)).days


def add_days(d: str, days: int) -> str:
    return (_parse(d) + timedelta(days=days)).isoformat()


def _counted_month(charge: dict, today: str) -> dict | None:
    """The month as the score sees it, or None when it does not count: extras, declared payments,
    months still inside grace and anything not paid through CoDi® are left out."""
    if charge.get("kind") == "extra":
        return None
    base = {
        "period": charge["period"],
        "dueDate": charge["dueDate"],
        "amountCentavos": charge["amountCentavos"],
    }
    if charge.get("status") == "paid":
        paid_date = charge.get("paidDate")
        if charge.get("paidVia") != "codi" or not paid_date:
            return None
        days_late = min(MAX_DAYS_LATE, max(0, days_between(charge["dueDate"], paid_date)))
        return {
            **base,
            "paidDate": paid_date,
            "paid": True,
            "onTime": paid_date <= charge["graceEndDate"],
            "daysLate": days_late,
        }
    if today > charge["graceEndDate"]:
        return {**base, "paid": False, "onTime": False, "daysLate": MAX_DAYS_LATE}
    return None


def _round_half_up1(num: int, den: int) -> float:
    """Round half up to one decimal of the exact fraction num/den (non-negative integers)."""
    return ((20 * num + den) // (2 * den)) / 10


def _tier_for(score: float | None, months_counted: int) -> str:
    if score is None or months_counted < 3 or score < 60:
        return "En construcción"
    return "Excelente" if score >= 80 else "Bueno"


def _plural(n: int, one: str, many: str) -> str:
    return f"{n} {one if n == 1 else many}"


def _format_days(value: float) -> str:
    """One decimal at most, with a period ("0.3"); whole numbers without decimals ("1")."""
    import math

    rounded = math.floor(value * 10 + 0.5) / 10
    return str(int(rounded)) if rounded == int(rounded) else str(rounded)


def compute_score(charges: list[dict], today: str) -> dict:
    """Score, tier, components and the counted months (newest first).

    The total is computed from exact fractions and rounded half up once, so it can differ by 0.1
    from the sum of the rounded components."""
    months = [m for m in (_counted_month(c, today) for c in charges) if m is not None]
    months.sort(key=lambda m: (m["dueDate"], m["period"]), reverse=True)
    n = len(months)
    o = sum(1 for m in months if m["onTime"])
    first_not_on_time = next((i for i, m in enumerate(months) if not m["onTime"]), -1)
    s = n if first_not_on_time == -1 else first_not_on_time
    l = sum(m["daysLate"] for m in months)
    counts = {"monthsCounted": n, "onTimeMonths": o, "streakMonths": s, "totalDaysLate": l}
    if n == 0:
        return {"score": None, "tier": "En construcción", **counts, "components": [], "months": months}

    h = min(n, HISTORY_CAP)
    st = min(s, STREAK_CAP)
    # Every component over the common denominator 360*N.
    den = 360 * n
    parts = {
        "onTime": 40 * o * 360,
        "history": 30 * h * 15 * n,
        "streak": 20 * st * 30 * n,
        "avgLate": 10 * (MAX_DAYS_LATE * n - l) * 24,
    }
    score = _round_half_up1(sum(parts.values()), den)

    def points(key: str) -> float:
        return _round_half_up1(parts[key], den)

    avg_days_late = l / n
    components = [
        {
            "key": "onTime",
            "label": "Pagos a tiempo",
            "points": points("onTime"),
            "maxPoints": 40,
            "explanation": f"{o} de {_plural(n, 'mes pagado', 'meses pagados')} a tiempo, a más tardar 3 días después de la fecha de pago.",
        },
        {
            "key": "history",
            "label": "Historial",
            "points": points("history"),
            "maxPoints": 30,
            "explanation": f"{_plural(n, 'mes', 'meses')} de historial; cuentan hasta 24.",
        },
        {
            "key": "streak",
            "label": "Racha actual",
            "points": points("streak"),
            "maxPoints": 20,
            "explanation": f"{_plural(s, 'mes seguido', 'meses seguidos')} a tiempo; cuentan hasta 12.",
        },
        {
            "key": "avgLate",
            "label": "Días de atraso",
            "points": points("avgLate"),
            "maxPoints": 10,
            "explanation": f"En promedio, {_format_days(avg_days_late)} {'día' if avg_days_late == 1 else 'días'} de atraso por mes. Con 0 días son 10 puntos; con 15 o más, 0.",
        },
    ]
    return {"score": score, "tier": _tier_for(score, n), **counts, "components": components, "months": months}


def score_history(charges: list[dict], today: str) -> list[dict]:
    """The score after each counted month, oldest first: [{period, score, tier}]."""
    counted = [c for c in charges if _counted_month(c, today) is not None]
    periods = sorted({c["period"] for c in counted})
    out = []
    for period in periods:
        result = compute_score([c for c in counted if c["period"] <= period], today)
        out.append({"period": period, "score": result["score"] if result["score"] is not None else 0, "tier": result["tier"]})
    return out


def score_outlook(others: list[dict], next_charge: dict, today: str) -> dict:
    """What one more month would do: `next_charge` paid via CoDi® today (or on its due date when later),
    and paid 15 days late (counts the same as never paying it)."""

    def paid_on(paid_date: str) -> dict:
        return compute_score(
            [*others, {**next_charge, "status": "paid", "paidVia": "codi", "paidDate": paid_date}], today
        )

    on_time = paid_on(today if today > next_charge["dueDate"] else next_charge["dueDate"])
    late = paid_on(add_days(next_charge["dueDate"], MAX_DAYS_LATE))
    return {
        "scoreIfOnTime": on_time["score"] if on_time["score"] is not None else 0,
        "tierIfOnTime": on_time["tier"],
        "scoreIfLate": late["score"] if late["score"] is not None else 0,
        "tierIfLate": late["tier"],
    }
