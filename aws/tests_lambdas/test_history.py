"""Port of convex/history.test.ts."""

from helpers import landlord_with_lease, sign_up
from pay_helpers import make_backend, patch, utc_ms
from rc.lib.charges import ensure_charge
from rc.testing import expect_app_error

# 2026-11-17, noon in Mexico City.
NOW = utc_ms(2026, 11, 17, 18)

PAID_CODI = {"status": "paid", "paidVia": "codi", "paidDate": "2026-01-15"}
PAID_DECLARED = {"status": "paid", "paidVia": "declared", "paidDate": "2026-01-15"}


def backfill(t, lease_id, start_date, periods):
    """Backdates the lease to `start_date` and adds its rent charge for each period; returns them by period."""

    def go(ctx):
        ctx.db.patch(lease_id, {"startDate": start_date})
        lease = ctx.db.get(lease_id)
        for period in periods:
            ensure_charge(ctx, lease, period)
        charges = ctx.db.query("charges").with_index("by_lease_period", lease_id).collect()
        return {c["period"]: c["_id"] for c in charges}

    return t.run(go)


def test_adds_up_rent_and_extras_per_month_by_due_month():
    t = make_backend(NOW)
    a = landlord_with_lease(t, rent_centavos=1_000_000)
    tok = {"sessionToken": a["landlord"]["token"]}
    ids = backfill(t, a["leaseId"], "2026-08-01", ["2026-08", "2026-09", "2026-10"])
    patch(t, ids["2026-08"], PAID_CODI)
    patch(t, ids["2026-09"], PAID_DECLARED)
    patch(t, ids["2026-10"], {"status": "late"})
    # Due in October, paid in November: it still belongs to October.
    water = t.mutation(
        "charges:createExtra",
        {**tok, "leaseId": a["leaseId"], "category": "water", "amountCentavos": 35_000, "dueDate": "2026-10-20"},
    )
    patch(t, water, {**PAID_CODI, "paidDate": "2026-11-02"})
    # An extra dated next month is not history yet.
    t.mutation(
        "charges:createExtra",
        {**tok, "leaseId": a["leaseId"], "category": "gas", "amountCentavos": 20_000, "dueDate": "2026-12-05"},
    )

    history = t.query("charges:historyForLandlord", tok)
    assert history["period"] == "2026-11"
    assert history["months"] == [
        {"period": "2026-11", "collectedCentavos": 0, "dueCentavos": 1_000_000, "chargeCount": 1, "paidCount": 0, "lateCount": 0},
        {"period": "2026-10", "collectedCentavos": 35_000, "dueCentavos": 1_035_000, "chargeCount": 2, "paidCount": 1, "lateCount": 1},
        {"period": "2026-09", "collectedCentavos": 1_000_000, "dueCentavos": 1_000_000, "chargeCount": 1, "paidCount": 1, "lateCount": 0},
        {"period": "2026-08", "collectedCentavos": 1_000_000, "dueCentavos": 1_000_000, "chargeCount": 1, "paidCount": 1, "lateCount": 0},
    ]
    assert history["years"] == [{"year": "2026", "collectedCentavos": 2_035_000, "dueCentavos": 4_035_000}]

    # The month's rows add up to its line, rent and extra alike, without Cobros' earlier unpaid months.
    october = t.query("charges:listForLandlordMonth", {**tok, "period": "2026-10"})
    assert [[r["kind"], r["status"], r["amountCentavos"]] for r in october["rows"]] == [["rent", "late", 1_000_000], ["extra", "paid", 35_000]]
    november = t.query("charges:listForLandlordMonth", {**tok, "period": "2026-11"})
    assert len(november["rows"]) == 1
    assert "overdue" not in november


def test_months_across_a_year_boundary_get_one_total_per_year():
    t = make_backend(NOW)
    a = landlord_with_lease(t, rent_centavos=500_000)
    ids = backfill(t, a["leaseId"], "2025-11-01", ["2025-11", "2025-12", "2026-01"])
    for period in ("2025-11", "2025-12", "2026-01"):
        patch(t, ids[period], PAID_CODI)
    patch(t, ids["2025-12"], {"status": "late", "paidVia": None, "paidDate": None})

    history = t.query("charges:historyForLandlord", {"sessionToken": a["landlord"]["token"]})
    assert [m["period"] for m in history["months"]] == ["2026-11", "2026-01", "2025-12", "2025-11"]
    assert history["years"] == [
        {"year": "2026", "collectedCentavos": 500_000, "dueCentavos": 1_000_000},
        {"year": "2025", "collectedCentavos": 500_000, "dueCentavos": 1_000_000},
    ]


def test_ended_rentals_and_gone_tenants_stay_in_history():
    t = make_backend(NOW)
    a = landlord_with_lease(t, rent_centavos=800_000)
    ids = backfill(t, a["leaseId"], "2026-09-01", ["2026-09", "2026-10"])
    patch(t, ids["2026-09"], PAID_CODI)

    def go(ctx):
        ctx.db.delete(ids["2026-11"])
        ctx.db.patch(a["leaseId"], {"status": "ended", "endDate": "2026-10-31"})
        ctx.db.delete(a["tenantId"])

    t.run(go)
    tok = {"sessionToken": a["landlord"]["token"]}
    history = t.query("charges:historyForLandlord", tok)
    assert [[m["period"], m["collectedCentavos"], m["dueCentavos"]] for m in history["months"]] == [
        ["2026-10", 0, 800_000],
        ["2026-09", 800_000, 800_000],
    ]
    october = t.query("charges:listForLandlordMonth", {**tok, "period": "2026-10"})
    assert [[r["tenantName"], r["leaseEnded"]] for r in october["rows"]] == [["", True]]
    assert t.query("charges:listForLandlord", tok)["hasHistory"] is True


def test_only_what_the_landlord_collects():
    t = make_backend(NOW)
    roberto = landlord_with_lease(t, rent_centavos=1_000_000)
    # María collects a rent from Roberto.
    maria = landlord_with_lease(t, rent_centavos=700_000, tenant_phone=roberto["landlord"]["phone"])
    backfill(t, maria["leaseId"], "2026-09-01", ["2026-09", "2026-10"])

    history = t.query("charges:historyForLandlord", {"sessionToken": roberto["landlord"]["token"]})
    assert [[m["period"], m["dueCentavos"]] for m in history["months"]] == [["2026-11", 1_000_000]]
    october = t.query("charges:listForLandlordMonth", {"sessionToken": roberto["landlord"]["token"], "period": "2026-10"})
    assert october["rows"] == []
    mine = t.query("charges:historyForLandlord", {"sessionToken": maria["landlord"]["token"]})
    assert [m["period"] for m in mine["months"]] == ["2026-11", "2026-10", "2026-09"]


def test_cobros_says_whether_there_is_a_month_to_look_back_on():
    t = make_backend(NOW)
    a = landlord_with_lease(t)
    tok = {"sessionToken": a["landlord"]["token"]}
    assert t.query("charges:listForLandlord", tok)["hasHistory"] is False
    backfill(t, a["leaseId"], "2026-10-01", ["2026-10"])
    assert t.query("charges:listForLandlord", tok)["hasHistory"] is True


def test_needs_a_session_and_each_landlord_sees_only_their_own():
    t = make_backend(NOW)
    a = landlord_with_lease(t)
    backfill(t, a["leaseId"], "2026-10-01", ["2026-10"])
    expect_app_error(lambda: t.query("charges:historyForLandlord", {"sessionToken": "nope"}), "NO_AUTORIZADO")
    expect_app_error(lambda: t.query("charges:listForLandlordMonth", {"sessionToken": "nope", "period": "2026-10"}), "NO_AUTORIZADO")
    expect_app_error(
        lambda: t.query("charges:listForLandlordMonth", {"sessionToken": a["landlord"]["token"], "period": "octubre"}),
        "DATOS_INVALIDOS",
    )
    stranger = sign_up(t, name="Otra")
    history = t.query("charges:historyForLandlord", {"sessionToken": stranger["token"]})
    assert history["months"] == [] and history["years"] == []
    month = t.query("charges:listForLandlordMonth", {"sessionToken": stranger["token"], "period": "2026-10"})
    assert month["rows"] == []
