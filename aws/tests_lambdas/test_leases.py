"""Port of convex/leases.test.ts."""

import pytest

from b2_util import get, match, rejects
from helpers import landlord_with_lease, setup, sign_up
from rc.lib.app_state import set_state
from rc.lib.validation import PEY_TEST_CLABE


@pytest.fixture
def t():
    return setup(now_iso="2026-11-17T18:00:00Z")


def charges_for(t, lease_id):
    return t.run(lambda ctx: ctx.db.query("charges").with_index("by_lease_period", lease_id).collect())


def second_lease(t, a, due_day, start_date):
    """Another lease for the same landlord and tenant on a new unit."""
    unit_id = t.mutation("units:create", {"sessionToken": a["landlord"]["token"], "label": f"Casa {due_day}"})
    return t.mutation(
        "leases:create",
        {
            "sessionToken": a["landlord"]["token"],
            "unitId": unit_id,
            "tenantId": a["tenantId"],
            "bankAccountId": a["bankAccountId"],
            "rentCentavos": 100,
            "dueDay": due_day,
            "startDate": start_date,
        },
    )


def pending_attempt(t, charge_id):
    def run(ctx):
        ctx.db.patch(charge_id, {"status": "sent"})
        charge = ctx.db.get(charge_id)
        return ctx.db.insert(
            "payment_attempts",
            {
                "chargeId": charge_id,
                "kind": "qr",
                "initiatedBy": "landlord",
                "amountCentavos": charge["amountCentavos"],
                "numRef": charge["numRef"],
                "status": "pending",
                "expirationSeconds": 600,
                "expiresAt": ctx.now() + 30 * 86_400_000,
                "mode": "fake",
                "createdAt": ctx.now(),
            },
        )

    return t.run(run)


# ---------------------------------------------------------------- lease start date

def test_start_today_or_first_of_next_month(t):
    a = landlord_with_lease(t, due_day=20)
    for due_day, bad in [(20, "2026-12-01"), (20, "2026-11-01"), (5, "2026-11-17"), (5, "2026-12-05")]:
        rejects(lambda: second_lease(t, a, due_day, bad), "DATOS_INVALIDOS")

    today = second_lease(t, a, 17, "2026-11-17")
    assert [c["dueDate"] for c in charges_for(t, today)] == ["2026-11-17"]

    next_month = second_lease(t, a, 5, "2026-12-01")
    assert charges_for(t, next_month) == []
    t.clock.set_iso("2026-12-01T06:01:00Z")
    t.mutation("jobs:midnight", {})
    assert [c["dueDate"] for c in charges_for(t, next_month)] == ["2026-12-05"]


def test_uses_stored_date_not_clock(t):
    a = landlord_with_lease(t, due_day=20)
    t.run(lambda ctx: set_state(ctx, "today", "2026-10-31"))
    rejects(lambda: second_lease(t, a, 31, "2026-11-17"), "DATOS_INVALIDOS")
    lease_id = second_lease(t, a, 31, "2026-10-31")
    assert [[c["period"], c["dueDate"]] for c in charges_for(t, lease_id)] == [["2026-10", "2026-10-31"]]


def test_month_before_start_date_is_never_charged_or_late(t):
    a = landlord_with_lease(t, due_day=5, start_date="2026-11-10")
    assert charges_for(t, a["leaseId"]) == []
    t.clock.set_iso("2026-11-20T06:01:00Z")
    match(t.mutation("jobs:midnight", {}), {"chargesCreated": 0, "markedLate": 0})
    t.clock.set_iso("2026-12-01T06:01:00Z")
    t.mutation("jobs:midnight", {})
    assert [c["period"] for c in charges_for(t, a["leaseId"])] == ["2026-12"]


# ---------------------------------------------------------------- tenant links

def test_tenant_links_per_lease(t):
    a = landlord_with_lease(t, due_day=20)
    tok = {"sessionToken": a["landlord"]["token"]}
    first = t.query("tenantLinks:getForLease", {**tok, "leaseId": a["leaseId"]})
    other = second_lease(t, a, 20, "2026-11-17")
    assert t.query("tenantLinks:getForLease", {**tok, "leaseId": a["leaseId"]})["token"] == first["token"]

    regenerated = t.mutation("tenantLinks:regenerate", {**tok, "leaseId": other})
    assert t.query("tenantLinks:getForLease", {**tok, "leaseId": a["leaseId"]})["token"] == first["token"]

    t.mutation("leases:end", {**tok, "leaseId": a["leaseId"]})
    assert t.query("tenantLinks:getForLease", {**tok, "leaseId": a["leaseId"]}) is None
    assert t.query("tenantLinks:getForLease", {**tok, "leaseId": other})["token"] == regenerated["token"]


# ---------------------------------------------------------------- ending

def test_future_end_date_keeps_lease_active_until_midnight_passes_it(t):
    a = landlord_with_lease(t, due_day=20)
    tok = {"sessionToken": a["landlord"]["token"]}
    t.mutation("leases:end", {**tok, "leaseId": a["leaseId"], "endDate": "2026-12-25"})
    match(t.query("leases:getForLandlord", {**tok, "leaseId": a["leaseId"]}), {"status": "active", "endDate": "2026-12-25"})
    assert t.query("tenantLinks:getForLease", {**tok, "leaseId": a["leaseId"]}) is not None

    t.clock.set_iso("2026-12-01T06:01:00Z")
    match(t.mutation("jobs:midnight", {}), {"chargesCreated": 1, "leasesEnded": 0})
    t.clock.set_iso("2026-12-25T06:01:00Z")
    assert t.mutation("jobs:midnight", {})["leasesEnded"] == 0
    t.clock.set_iso("2026-12-26T06:01:00Z")
    assert t.mutation("jobs:midnight", {})["leasesEnded"] == 1
    assert t.query("leases:getForLandlord", {**tok, "leaseId": a["leaseId"]})["status"] == "ended"
    assert t.query("tenantLinks:getForLease", {**tok, "leaseId": a["leaseId"]}) is None
    t.clock.set_iso("2027-01-01T06:01:00Z")
    assert t.mutation("jobs:midnight", {})["chargesCreated"] == 0
    assert [c["period"] for c in charges_for(t, a["leaseId"])] == ["2026-11", "2026-12"]


def test_charges_due_after_end_date_dropped_unless_pending_request(t):
    a = landlord_with_lease(t, due_day=20)
    t.mutation("leases:end", {"sessionToken": a["landlord"]["token"], "leaseId": a["leaseId"], "endDate": "2026-11-18"})
    assert charges_for(t, a["leaseId"]) == []

    b = landlord_with_lease(t, due_day=20)
    charge = charges_for(t, b["leaseId"])[0]
    pending_attempt(t, charge["_id"])
    t.mutation("leases:end", {"sessionToken": b["landlord"]["token"], "leaseId": b["leaseId"], "endDate": "2026-11-18"})
    assert len(charges_for(t, b["leaseId"])) == 1

    t.clock.set_iso("2026-11-25T06:01:00Z")
    match(t.mutation("jobs:midnight", {}), {"leasesEnded": 2, "markedLate": 0})
    assert get(t, charge["_id"])["status"] == "sent"


# ---------------------------------------------------------------- updating

def test_rent_and_pay_day_changes_rederive_charge_not_with_pending_request(t):
    a = landlord_with_lease(t, due_day=20, rent_centavos=100)
    tok = {"sessionToken": a["landlord"]["token"], "leaseId": a["leaseId"]}
    before = charges_for(t, a["leaseId"])[0]
    t.mutation("leases:update", {**tok, "rentCentavos": 200, "dueDay": 25})
    after = charges_for(t, a["leaseId"])[0]
    match(
        after,
        {
            "_id": before["_id"],
            "numRef": before["numRef"],
            "amountCentavos": 200,
            "dueDate": "2026-11-25",
            "graceEndDate": "2026-11-28",
            "status": "scheduled",
        },
    )

    pending_attempt(t, after["_id"])
    t.mutation("leases:update", {**tok, "rentCentavos": 300})
    match(charges_for(t, a["leaseId"])[0], {"amountCentavos": 200, "dueDate": "2026-11-25"})


def test_pay_day_before_start_drops_charge_moved_back_returns(t):
    a = landlord_with_lease(t, due_day=20, start_date="server")
    tok = {"sessionToken": a["landlord"]["token"], "leaseId": a["leaseId"]}
    assert [c["dueDate"] for c in charges_for(t, a["leaseId"])] == ["2026-11-20"]
    t.mutation("leases:update", {**tok, "dueDay": 10})
    assert charges_for(t, a["leaseId"]) == []
    t.mutation("leases:update", {**tok, "dueDay": 28})
    assert [c["dueDate"] for c in charges_for(t, a["leaseId"])] == ["2026-11-28"]


# ---------------------------------------------------------------- Cobros

def test_earlier_unpaid_charges_listed_as_overdue(t):
    a = landlord_with_lease(t, due_day=5)
    tok = {"sessionToken": a["landlord"]["token"]}
    assert t.query("charges:listForLandlord", tok)["overdue"] == []
    nov = charges_for(t, a["leaseId"])[0]

    def seed(ctx):
        base = {"leaseId": nov["leaseId"], "landlordId": nov["landlordId"], "tenantId": nov["tenantId"], "amountCentavos": 1}
        for period, num_ref, status in [("2026-10", "90", "paid"), ("2026-09", "91", "late")]:
            due = f"{period}-05"
            ctx.db.insert("charges", {**base, "period": period, "dueDate": due, "graceEndDate": due, "numRef": num_ref, "status": status})

    t.run(seed)
    t.clock.set_iso("2026-12-01T06:01:00Z")
    t.mutation("jobs:midnight", {})

    cobros = t.query("charges:listForLandlord", tok)
    assert cobros["period"] == "2026-12"
    assert [r["period"] for r in cobros["rows"]] == ["2026-12"]
    assert [[r["period"], r["badge"], r["leaseEnded"]] for r in cobros["overdue"]] == [
        ["2026-09", "Atrasado", False],
        ["2026-11", "Atrasado", False],
    ]
    assert sorted(cobros["overdue"][1].keys()) == sorted(cobros["rows"][0].keys())

    # Both were due before the end date, so the tenant can still pay them; December's is dropped.
    t.mutation("leases:end", {**tok, "leaseId": a["leaseId"], "endDate": "2026-12-01"})
    ended = t.query("charges:listForLandlord", tok)
    assert ended["rows"] == []
    assert [[r["period"], r["leaseEnded"]] for r in ended["overdue"]] == [["2026-09", True], ["2026-11", True]]


def test_ended_lease_keeps_only_unpaid_months_due_by_end_date(t):
    a = landlord_with_lease(t, due_day=5)
    tok = {"sessionToken": a["landlord"]["token"]}
    nov = charges_for(t, a["leaseId"])[0]

    def seed(ctx):
        base = {"leaseId": nov["leaseId"], "landlordId": nov["landlordId"], "tenantId": nov["tenantId"], "amountCentavos": 1}
        ids = []
        for period, num_ref in [("2026-09", "91"), ("2026-10", "92")]:
            due = f"{period}-05"
            ids.append(
                ctx.db.insert(
                    "charges",
                    {**base, "period": period, "dueDate": due, "graceEndDate": due, "numRef": num_ref, "status": "scheduled"},
                )
            )
        return ids

    sep, oct_ = t.run(seed)
    # October's request keeps it from being dropped, but it falls due after the end date.
    pending_attempt(t, oct_)
    t.mutation("leases:end", {**tok, "leaseId": a["leaseId"], "endDate": "2026-10-01"})

    cobros = t.query("charges:listForLandlord", tok)
    assert cobros["rows"] == []
    assert [[r["_id"], r["leaseEnded"], r["badge"]] for r in cobros["overdue"]] == [[sep, True, "Pendiente"]]

    tenant = sign_up(t, phone=a["tenantPhone"])
    rental = t.query("charges:listForTenant", {"sessionToken": tenant["token"]})[0]
    assert [c["_id"] for c in rental["charges"] if c["payable"]] == [sep]


# ---------------------------------------------------------------- review fixes

def test_live_test_clabe_only_backs_one_centavo_rent(t):
    a = landlord_with_lease(t)
    tok = {"sessionToken": a["landlord"]["token"]}
    test_account = t.mutation(
        "bankAccounts:register",
        {**tok, "alias": "Prueba", "holderName": "Roberto", "clabe": PEY_TEST_CLABE, "entity": "PERSON"},
    )
    t.run(lambda ctx: ctx.db.patch(test_account, {"status": "ACTIVE"}))

    def new_lease(rent):
        unit_id = t.mutation("units:create", {**tok, "label": f"Casa {rent}"})
        return t.mutation(
            "leases:create",
            {
                **tok,
                "unitId": unit_id,
                "tenantId": a["tenantId"],
                "bankAccountId": test_account,
                "rentCentavos": rent,
                "dueDay": 20,
                "startDate": "2026-11-17",
            },
        )

    assert new_lease(1_250_000)

    t.run(lambda ctx: ctx.db.patch(test_account, {"mode": "live"}))
    rejects(lambda: new_lease(1_250_000), "CLABE_DE_PRUEBA")
    one_peso = new_lease(1)
    rejects(lambda: t.mutation("leases:update", {**tok, "leaseId": one_peso, "rentCentavos": 500}), "CLABE_DE_PRUEBA")
    t.run(lambda ctx: ctx.db.patch(a["bankAccountId"], {"mode": "live"}))
    t.mutation("leases:update", {**tok, "leaseId": a["leaseId"], "rentCentavos": 500})
    rejects(
        lambda: t.mutation("leases:update", {**tok, "leaseId": a["leaseId"], "bankAccountId": test_account}),
        "CLABE_DE_PRUEBA",
    )


def test_tenant_keeps_seeing_ended_lease_and_can_pay_what_was_due(t):
    a = landlord_with_lease(t, due_day=5)
    tenant = sign_up(t, phone=a["tenantPhone"])
    tok = {"sessionToken": tenant["token"]}
    second = t.mutation("units:create", {"sessionToken": a["landlord"]["token"], "label": "Casa Z"})
    t.mutation(
        "leases:create",
        {
            "sessionToken": a["landlord"]["token"],
            "unitId": second,
            "tenantId": a["tenantId"],
            "bankAccountId": a["bankAccountId"],
            "rentCentavos": 1,
            "dueDay": 20,
            "startDate": "2026-11-17",
        },
    )
    t.mutation("leases:end", {"sessionToken": a["landlord"]["token"], "leaseId": a["leaseId"], "endDate": "2026-11-10"})

    rentals = t.query("charges:listForTenant", tok)
    assert [[r["unitLabel"], r["status"]] for r in rentals] == [["Casa Z", "active"], ["Depto 3", "ended"]]
    ended = rentals[1]
    match(ended, {"leaseId": a["leaseId"], "endDate": "2026-11-10"})
    november = next(c for c in ended["charges"] if c["period"] == "2026-11")
    match(november, {"dueDate": "2026-11-05", "payable": True})
    assert t.mutation("payments:pagarPush", {**tok, "chargeId": november["_id"]})
    assert all(c["payable"] == (c["status"] != "paid") for c in rentals[0]["charges"])
