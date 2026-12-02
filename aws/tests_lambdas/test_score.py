import pytest

from rc.lib.score import compute_score, score_history, score_outlook, add_days, days_between
from rc.lib.tenant_score import (
    GRACE_DAYS,
    add_months,
    due_date_for,
    next_charge_for,
    next_step,
    score_details,
)

TODAY = "2026-11-15"


def shift(period, months):
    index = int(period[:4]) * 12 + int(period[5:7]) - 1 + months
    return f"{index // 12}-{index % 12 + 1:02d}"


def charge(period, due_day=15, paid_after=None, via="codi", amount=1_250_000):
    due = due_date_for(period, due_day)
    base = {"period": period, "dueDate": due, "graceEndDate": add_days(due, GRACE_DAYS), "amountCentavos": amount}
    if paid_after is None:
        return {**base, "status": "scheduled"}
    return {**base, "status": "paid", "paidVia": via, "paidDate": add_days(due, paid_after)}


def ana_history():
    return [charge(shift("2026-11", -12), paid_after=4)] + [
        charge(shift("2026-11", -11 + i), paid_after=0) for i in range(11)
    ]


def match(d, **expected):
    for k, v in expected.items():
        assert d[k] == v, (k, d[k], v)


# ---- demo numbers ----
def test_seeded_history_79_8_bueno():
    r = compute_score([*ana_history(), charge("2026-11")], TODAY)
    match(r, score=79.8, tier="Bueno", monthsCounted=12, onTimeMonths=11, streakMonths=11, totalDaysLate=4)
    assert [(c["key"], c["points"], c["maxPoints"]) for c in r["components"]] == [
        ("onTime", 36.7, 40), ("history", 15, 30), ("streak", 18.3, 20), ("avgLate", 9.8, 10),
    ]
    assert len(r["months"]) == 12
    match(r["months"][0], period="2026-10", onTime=True, daysLate=0, paid=True)
    match(r["months"][-1], period="2025-11", onTime=False, daysLate=4, paidDate="2025-11-19")


def test_paid_on_due_date_83_excelente():
    r = compute_score([*ana_history(), charge("2026-11", paid_after=0)], TODAY)
    match(r, score=83, tier="Excelente", monthsCounted=13, onTimeMonths=12, streakMonths=12, totalDaysLate=4)
    assert [c["points"] for c in r["components"]] == [36.9, 16.3, 20, 9.8]


def test_paid_one_day_late_82_9():
    r = compute_score([*ana_history(), charge("2026-11", paid_after=1)], "2026-11-16")
    match(r, score=82.9, tier="Excelente", onTimeMonths=12, totalDaysLate=5)


def test_exact_fractions():
    assert 344640 / 4320 == pytest.approx(79.7778, abs=1e-4)
    assert 388290 / 4680 == pytest.approx(82.9679, abs=1e-4)


# ---- definitions ----
def test_no_months():
    assert compute_score([], TODAY) == {
        "score": None, "tier": "En construcción", "monthsCounted": 0, "onTimeMonths": 0,
        "streakMonths": 0, "totalDaysLate": 0, "components": [], "months": [],
    }
    assert compute_score([charge("2026-11")], TODAY)["score"] is None


def test_grace_boundary():
    d3 = compute_score([charge("2026-10", paid_after=3)], TODAY)
    match(d3["months"][0], onTime=True, daysLate=3)
    d4 = compute_score([charge("2026-10", paid_after=4)], TODAY)
    match(d4["months"][0], onTime=False, daysLate=4)
    assert d4["streakMonths"] == 0


def test_early_payment_zero_days_late():
    m = compute_score([charge("2026-10", paid_after=-2)], TODAY)["months"][0]
    match(m, onTime=True, daysLate=0)


def test_days_late_capped_at_15():
    r = compute_score([charge("2026-09", paid_after=40)], TODAY)
    assert r["totalDaysLate"] == 15
    assert next(c for c in r["components"] if c["key"] == "avgLate")["points"] == 0


def test_unpaid_counts_only_after_grace():
    assert compute_score([charge("2026-11")], "2026-11-18")["monthsCounted"] == 0
    after = compute_score([charge("2026-11")], "2026-11-19")
    match(after["months"][0], paid=False, onTime=False, daysLate=15)
    assert "paidDate" not in after["months"][0]
    late = compute_score([{**charge("2026-11"), "status": "late"}], "2026-11-19")
    assert late["totalDaysLate"] == 15


def test_declared_excluded():
    declared = charge("2026-09", paid_after=20, via="declared")
    r = compute_score([*ana_history(), declared, charge("2026-11")], TODAY)
    assert r["score"] == 79.8
    assert not any(m["period"] == "2026-09" and m.get("paidDate") == declared["paidDate"] for m in r["months"])


def test_extras_excluded():
    extra = {**charge("2026-10", paid_after=0), "kind": "extra"}
    assert compute_score([extra], TODAY)["monthsCounted"] == 0
    r = compute_score([*ana_history(), {**charge("2026-10"), "kind": "extra"}], TODAY)
    assert r["monthsCounted"] == 12


def test_paid_without_codi_never_counts():
    odd = {**charge("2026-10", paid_after=0), "paidVia": None}
    assert compute_score([odd], TODAY)["monthsCounted"] == 0
    odd2 = {k: v for k, v in charge("2026-10", paid_after=0).items() if k != "paidVia"}
    assert compute_score([odd2], TODAY)["monthsCounted"] == 0


def test_duplicate_charge_rows_equal():
    paid = charge("2026-10", paid_after=0)
    assert compute_score([paid], TODAY) == compute_score([dict(paid)], TODAY)
    assert compute_score([paid], TODAY)["monthsCounted"] == 1


def test_streak_newest_first():
    cs = [
        charge("2026-06", paid_after=0), charge("2026-07", paid_after=9), charge("2026-08", paid_after=0),
        charge("2026-09", paid_after=1), charge("2026-10", paid_after=3),
    ]
    match(compute_score(cs, TODAY), monthsCounted=5, onTimeMonths=4, streakMonths=3)
    assert compute_score([*cs, charge("2026-11")], "2026-11-20")["streakMonths"] == 0


def test_history_cap_and_streak_cap():
    cs = [charge(shift("2026-10", -i), paid_after=0) for i in range(30)]
    r = compute_score(cs, TODAY)
    match(r, score=100, tier="Excelente", monthsCounted=30, streakMonths=30)
    assert [c["points"] for c in r["components"]] == [40, 30, 20, 10]


def test_tiers_min_three_months():
    two = [charge("2026-09", paid_after=0), charge("2026-10", paid_after=0)]
    r = compute_score(two, TODAY)
    assert r["score"] == 55.8 and r["tier"] == "En construcción"
    match(compute_score([charge("2026-08", paid_after=0), *two], TODAY), score=58.8, tier="En construcción")
    four = [charge("2026-07", paid_after=0), charge("2026-08", paid_after=0), *two]
    match(compute_score(four, TODAY), score=61.7, tier="Bueno")


def test_tier_low_score():
    low = compute_score([charge(p) for p in ["2026-07", "2026-08", "2026-09", "2026-10"]], TODAY)
    match(low, score=5, tier="En construcción", totalDaysLate=60)


def test_months_sorted_by_due_date():
    a = charge("2026-10", due_day=1, paid_after=0)
    b = charge("2026-10", due_day=20, paid_after=6)
    r = compute_score([a, b], TODAY)
    assert [m["dueDate"] for m in r["months"]] == ["2026-10-20", "2026-10-01"]
    assert r["streakMonths"] == 0


def test_spanish_explanations():
    r = compute_score([*ana_history(), charge("2026-11")], TODAY)
    assert [c["label"] for c in r["components"]] == ["Pagos a tiempo", "Historial", "Racha actual", "Días de atraso"]
    comps = r["components"]
    assert comps[0]["explanation"] == "11 de 12 meses pagados a tiempo, a más tardar 3 días después de la fecha de pago."
    assert comps[1]["explanation"] == "12 meses de historial; cuentan hasta 24."
    assert comps[2]["explanation"] == "11 meses seguidos a tiempo; cuentan hasta 12."
    assert "0.3 días de atraso por mes" in comps[3]["explanation"]


def test_singular_forms_and_whole_days():
    r = compute_score([charge("2026-10", paid_after=1)], TODAY)
    c = r["components"]
    assert c[0]["explanation"].startswith("1 de 1 mes pagado a tiempo")
    assert c[1]["explanation"] == "1 mes de historial; cuentan hasta 24."
    assert c[2]["explanation"] == "1 mes seguido a tiempo; cuentan hasta 12."
    assert c[3]["explanation"].startswith("En promedio, 1 día de atraso por mes.")
    zero = compute_score([charge("2026-10", paid_after=0)], TODAY)["components"][3]["explanation"]
    assert zero.startswith("En promedio, 0 días de atraso")


def test_date_helpers():
    assert days_between("2026-02-27", "2026-03-02") == 3
    assert add_days("2026-12-30", 3) == "2027-01-02"
    assert add_months("2026-11", 2) == "2027-01"
    assert due_date_for("2026-02", 31) == "2026-02-28"


# ---- history ----
def test_score_history_each_point():
    cs = [*ana_history(), charge("2026-11")]
    h = score_history(cs, TODAY)
    assert len(h) == 12
    assert [p["period"] for p in h] == [shift("2026-11", -12 + i) for i in range(12)]
    for i, p in enumerate(h):
        prefix = ana_history()[: i + 1]
        e = compute_score(prefix, TODAY)
        assert p == {"period": prefix[i]["period"], "score": e["score"], "tier": e["tier"]}
    assert h[-1] == {"period": "2026-10", "score": 79.8, "tier": "Bueno"}
    assert h[0]["tier"] == "En construcción"


def test_score_history_edge_cases():
    assert score_history([], TODAY) == []
    assert score_history([charge("2026-11"), charge("2026-10", paid_after=0, via="declared")], TODAY) == []
    cs = [charge("2026-09", paid_after=0), charge("2026-10")]
    h = score_history(cs, TODAY)
    assert [p["period"] for p in h] == ["2026-09", "2026-10"]
    assert h[1]["score"] == compute_score(cs, TODAY)["score"]


def test_history_two_rentals_one_month():
    cs = [charge("2026-09", paid_after=0), charge("2026-09", due_day=5, paid_after=0), charge("2026-10", paid_after=2)]
    h = score_history(cs, TODAY)
    assert [p["period"] for p in h] == ["2026-09", "2026-10"]
    assert h[0]["score"] == compute_score(cs[:2], TODAY)["score"]
    assert h[1]["score"] == compute_score(cs, TODAY)["score"]


# ---- outlook ----
def test_outlook_ana():
    o = score_outlook(ana_history(), charge("2026-11"), TODAY)
    assert o == {"scoreIfOnTime": 83, "tierIfOnTime": "Excelente", "scoreIfLate": 59.1, "tierIfLate": "En construcción"}
    assert o["scoreIfOnTime"] == compute_score([*ana_history(), charge("2026-11", paid_after=0)], TODAY)["score"]
    assert o["scoreIfLate"] == compute_score([*ana_history(), charge("2026-11", paid_after=15)], TODAY)["score"]


def test_outlook_in_grace():
    assert score_outlook(ana_history(), charge("2026-11"), "2026-11-16")["scoreIfOnTime"] == 82.9


def test_outlook_before_due_and_first_month():
    assert score_outlook(ana_history(), charge("2026-12"), TODAY)["scoreIfOnTime"] == compute_score(
        [*ana_history(), charge("2026-12", paid_after=0)], TODAY
    )["score"]
    o = score_outlook([], charge("2026-11"), TODAY)
    assert o["scoreIfOnTime"] == 52.9 and o["tierIfOnTime"] == "En construcción"


# ---- tenant_score ----
LEASE = {"status": "active", "startDate": "2025-11-15", "dueDay": 15, "rentCentavos": 1_250_000}


def test_next_step_open_charge():
    rentals = [{"lease": LEASE, "charges": [*ana_history(), charge("2026-11")]}]
    step = next_step(rentals, TODAY)
    assert step["period"] == "2026-11" and step["dueDate"] == "2026-11-15" and step["graceEndDate"] == "2026-11-18"
    assert step["scoreIfOnTime"] == 83 and step["scoreIfLate"] == 59.1
    # the open charge replaces itself: not counted twice
    assert next_charge_for(rentals, TODAY)["replaces"] is rentals[0]["charges"][-1]


def test_next_step_creates_next_month_when_none_open():
    rentals = [{"lease": LEASE, "charges": ana_history() + [charge("2026-11", paid_after=0)]}]
    nxt = next_charge_for(rentals, TODAY)
    assert nxt["replaces"] is None
    match(nxt["charge"], period="2026-12", dueDate="2026-12-15", graceEndDate="2026-12-18", amountCentavos=1_250_000)
    step = next_step(rentals, TODAY)
    assert step["period"] == "2026-12" and step["scoreIfOnTime"] > 0


def test_next_step_none_cases():
    ended = {**LEASE, "status": "ended", "endDate": "2026-10-15"}
    assert next_step([{"lease": ended, "charges": [charge("2026-10", paid_after=0)]}], TODAY) is None
    assert next_step([], TODAY) is None
    # Ended lease: an unpaid charge due on or before the end date is still payable
    ended_open = {**LEASE, "status": "ended", "endDate": "2026-11-20"}
    assert next_step([{"lease": ended_open, "charges": [charge("2026-11")]}], TODAY)["period"] == "2026-11"


def test_next_step_soonest_across_rentals():
    other = {**LEASE, "dueDay": 5}
    rentals = [
        {"lease": LEASE, "charges": [charge("2026-11")]},
        {"lease": other, "charges": [charge("2026-11", due_day=5, paid_after=0)]},
    ]
    assert next_charge_for(rentals, TODAY)["charge"]["period"] == "2026-11"
    assert next_charge_for(rentals, TODAY)["charge"]["dueDate"] == "2026-11-15"


def test_score_details():
    rentals = [{"lease": LEASE, "charges": [*ana_history(), charge("2026-11")]}]
    d = score_details(rentals, TODAY)
    assert d["hasRentals"] is True and d["score"] == 79.8
    assert d["history"][-1] == {"period": "2026-10", "score": 79.8, "tier": "Bueno"}
    assert d["nextStep"]["scoreIfOnTime"] == 83
    assert score_details([], TODAY)["hasRentals"] is False
