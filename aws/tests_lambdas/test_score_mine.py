"""Port of convex/scoreMine.test.ts."""

import json

from helpers import setup, sign_in
from rc.lib.demo_cast import DEMO_LANDLORD, DEMO_TENANTS
from rc.lib.score import compute_score

D = "2026-11-21"
NOW = "2026-11-21T18:00:00Z"


def run_now(t):
    t.clock.advance(2_000)
    t.finish_in_progress_scheduled()


def ana_charges(t):
    def read(ctx):
        tenant = ctx.db.query("tenants").with_index("by_phone", DEMO_TENANTS["ana"]["phone"]).unique()
        return ctx.db.query("charges").with_index("by_tenant", tenant["_id"]).collect()

    return t.run(read)


def test_ana_on_the_demo_day_history_ends_at_79_8_and_paying_today_makes_it_83():
    t = setup(now_iso=NOW)
    t.mutation("demo:seed", {"demoDate": D})
    ana = sign_in(t, DEMO_TENANTS["ana"]["phone"])
    mine = t.query("score:mine", {"sessionToken": ana})
    assert mine["score"] == 79.8
    assert len(mine["history"]) == 12
    assert mine["history"][0]["period"] == "2025-11" and mine["history"][0]["periodLabel"] == "noviembre 2025"
    assert mine["history"][-1] == {"period": "2026-10", "periodLabel": "octubre 2026", "score": 79.8, "tier": "Bueno"}
    assert mine["nextStep"] == {
        "period": "2026-11",
        "periodLabel": "noviembre 2026",
        "dueDate": D,
        "graceEndDate": "2026-11-24",
        "amountCentavos": 1_250_000,
        "scoreIfOnTime": 83,
        "tierIfOnTime": "Excelente",
        "scoreIfLate": 59.1,
        "tierIfLate": "En construcción",
    }
    # The same numbers as running the score function with the month paid today.
    paid_today = [
        {**c, "status": "paid", "paidVia": "codi", "paidDate": D} if c["period"] == "2026-11" else c
        for c in ana_charges(t)
    ]
    assert compute_score(paid_today, D)["score"] == mine["nextStep"]["scoreIfOnTime"]


def test_after_the_payment_history_gains_november_and_next_step_is_december():
    t = setup(now_iso=NOW)
    t.mutation("demo:seed", {"demoDate": D})
    ana = sign_in(t, DEMO_TENANTS["ana"]["phone"])
    carlos = sign_in(t, DEMO_LANDLORD["phone"])
    live = next(c for c in ana_charges(t) if c.get("demoLive"))
    res = t.mutation("payments:cobrarAhora", {"sessionToken": carlos, "chargeId": live["_id"], "kind": "push"})
    attempt_id = res["attemptId"]
    run_now(t)
    t.mutation("devtools:simulatePayment", {"sessionToken": carlos, "attemptId": attempt_id})
    run_now(t)
    mine = t.query("score:mine", {"sessionToken": ana})
    assert mine["score"] == 83
    assert len(mine["history"]) == 13
    assert mine["history"][-1]["period"] == "2026-11" and mine["history"][-1]["score"] == 83
    assert mine["history"][-1]["tier"] == "Excelente"
    assert mine["history"][-2]["period"] == "2026-10" and mine["history"][-2]["score"] == 79.8
    assert mine["nextStep"]["period"] == "2026-12"
    assert mine["nextStep"]["dueDate"] == "2026-12-21"
    assert mine["nextStep"]["graceEndDate"] == "2026-12-24"
    december = {
        "period": "2026-12",
        "dueDate": "2026-12-21",
        "graceEndDate": "2026-12-24",
        "amountCentavos": 1_250_000,
        "status": "paid",
        "paidVia": "codi",
        "paidDate": "2026-12-21",
    }
    assert mine["nextStep"]["scoreIfOnTime"] == compute_score([*ana_charges(t), december], D)["score"]


def test_nobodys_tenant_no_history_no_next_step():
    t = setup(now_iso=NOW)
    t.mutation("demo:seed", {"demoDate": D})
    carlos = sign_in(t, DEMO_LANDLORD["phone"])
    mine = t.query("score:mine", {"sessionToken": carlos})
    assert mine["hasRentals"] is False
    assert mine["score"] is None
    assert mine["history"] == []
    assert mine["nextStep"] is None


def test_the_shape_no_landlord_unit_phone_or_ids_in_score_mine():
    t = setup(now_iso=NOW)
    t.mutation("demo:seed", {"demoDate": D})
    ana = sign_in(t, DEMO_TENANTS["ana"]["phone"])
    mine = t.query("score:mine", {"sessionToken": ana})
    assert sorted(mine) == sorted(
        ["today", "hasRentals", "score", "tier", "monthsCounted", "onTimeMonths", "streakMonths", "totalDaysLate",
         "components", "months", "history", "nextStep"]
    )
    assert sorted(mine["nextStep"]) == sorted(
        ["period", "periodLabel", "dueDate", "graceEndDate", "amountCentavos", "scoreIfOnTime", "tierIfOnTime",
         "scoreIfLate", "tierIfLate"]
    )
    for point in mine["history"]:
        assert sorted(point) == ["period", "periodLabel", "score", "tier"]
    text = json.dumps(mine)
    for leak in ["Carlos", DEMO_LANDLORD["phone"], DEMO_TENANTS["ana"]["phone"], "Depto", "clabe", "_id"]:
        assert leak not in text
    links = t.query("demo:links", {})
    report = t.query("reports:byToken", {"token": links["shareToken"]})
    assert "history" not in report
    assert "nextStep" not in report
