"""Tenant-facing score extras: score history and next step. Pure, standard library only.

Port of reference/convex/lib/tenantScore.ts without the database layer: callers pass the data in.
`rentals` is a list of {"lease": {status, startDate, endDate?, dueDay, rentCentavos}, "charges": [...]};
all charges must be rent charges (extras never count). Dict keys stay camelCase, functions snake_case.
"""

from __future__ import annotations

import calendar

from .score import add_days, compute_score, score_history, score_outlook

GRACE_DAYS = 3


def period_of(d: str) -> str:
    return d[:7]


def add_months(period: str, months: int) -> str:
    index = int(period[:4]) * 12 + int(period[5:7]) - 1 + months
    return f"{index // 12:04d}-{index % 12 + 1:02d}"


def due_date_for(period: str, due_day: int) -> str:
    """The due date in `period`, clamped to the last day of a shorter month."""
    last = calendar.monthrange(int(period[:4]), int(period[5:7]))[1]
    return f"{period}-{min(due_day, last):02d}"


def due_date_in_lease(lease: dict, due_date: str) -> bool:
    end = lease.get("endDate")
    return due_date >= lease["startDate"] and (not end or due_date <= end)


def lease_allows_payment(lease: dict, charge: dict) -> bool:
    """An unpaid charge of an active lease, or of an ended lease when due on or before its end date."""
    if lease.get("status") == "active":
        return True
    end = lease.get("endDate")
    return bool(end) and charge["dueDate"] <= end


def next_charge_for(rentals: list[dict], today: str) -> dict | None:
    """The month the tenant should pay next across every rental: {"charge", "replaces"} or None.

    The soonest-due charge that does not count yet (unpaid, grace not over) and can still be paid;
    for an active lease with none, its next month (not created yet, replaces=None)."""
    candidates: list[dict] = []
    for rental in rentals:
        lease, charges = rental["lease"], rental["charges"]
        open_charges = sorted(
            (
                c
                for c in charges
                if c.get("status") != "paid" and today <= c["graceEndDate"] and lease_allows_payment(lease, c)
            ),
            key=lambda c: c["dueDate"],
        )
        if open_charges:
            candidates.append({"charge": open_charges[0], "replaces": open_charges[0]})
            continue
        if lease.get("status") != "active":
            continue
        newest = max((c["period"] for c in charges), default=None)
        if newest:
            period = add_months(newest, 1)
        else:
            period = period_of(lease["startDate"] if lease["startDate"] > today else today)
        if due_date_for(period, lease["dueDay"]) < lease["startDate"]:
            period = add_months(period, 1)
        due_date = due_date_for(period, lease["dueDay"])
        grace_end = add_days(due_date, GRACE_DAYS)
        if not due_date_in_lease(lease, due_date) or grace_end < today:
            continue
        candidates.append(
            {
                "charge": {
                    "period": period,
                    "dueDate": due_date,
                    "graceEndDate": grace_end,
                    "amountCentavos": lease["rentCentavos"],
                    "status": "scheduled",
                },
                "replaces": None,
            }
        )
    candidates.sort(key=lambda c: (c["charge"]["dueDate"], c["charge"]["period"]))
    return candidates[0] if candidates else None


def next_step(rentals: list[dict], today: str) -> dict | None:
    """The next month to pay and what paying it on time or late does to the score, or None.

    Returns {period, dueDate, graceEndDate, amountCentavos, scoreIfOnTime, tierIfOnTime,
    scoreIfLate, tierIfLate}."""
    nxt = next_charge_for(rentals, today)
    if nxt is None:
        return None
    all_charges = [c for r in rentals for c in r["charges"]]
    replaces = nxt["replaces"]
    others = [c for c in all_charges if c is not replaces]
    charge = nxt["charge"]
    return {
        "period": charge["period"],
        "dueDate": charge["dueDate"],
        "graceEndDate": charge["graceEndDate"],
        "amountCentavos": charge["amountCentavos"],
        **score_outlook(others, charge, today),
    }


def score_details(rentals: list[dict], today: str) -> dict:
    """compute_score plus `history` (score after each counted month) and `nextStep`."""
    charges = [c for r in rentals for c in r["charges"]]
    return {
        "hasRentals": len(rentals) > 0,
        **compute_score(charges, today),
        "history": score_history(charges, today),
        "nextStep": next_step(rentals, today),
    }
