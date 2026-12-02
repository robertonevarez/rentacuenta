"""Port of convex/demo.test.ts."""

import datetime as dt
import re

import pytest

from helpers import landlord_with_lease, setup, sign_in
from rc.functions.demo import DEMO_BANK_ACCOUNT  # noqa: F401
from rc.lib.demo_cast import DEMO_LANDLORD, DEMO_TENANTS
from rc.runtime import REGISTRY, load_functions
from rc.testing import expect_app_error

D = "2026-11-15"
NOW_ISO = "2026-11-15T18:00:00Z"


def make(env=None):
    return setup(env=env, now_iso=NOW_ISO)


def match(actual, expected):
    """toMatchObject: every expected key is equal in actual."""
    for k, v in expected.items():
        assert k in actual or v is None, f"missing key {k} in {actual}"
        assert actual.get(k) == v, f"{k}: {actual.get(k)!r} != {v!r}"


def run_now(t):
    """Runs what is scheduled for now (the Pey action, a simulated webhook) but not later expiries."""
    t.clock.advance(2_000)
    t.finish_in_progress_scheduled()


def lease_of(t, key):
    def go(ctx):
        tenant = ctx.db.query("tenants").with_index("by_phone", DEMO_TENANTS[key]["phone"]).unique()
        lease = ctx.db.query("leases").with_index("by_tenant", tenant["_id"]).unique()
        all_ = ctx.db.query("charges").with_index("by_lease_period", lease["_id"]).collect()
        return {
            "tenant": tenant,
            "lease": lease,
            "charges": [c for c in all_ if c.get("kind") != "extra"],
            "extras": [c for c in all_ if c.get("kind") == "extra"],
        }

    return t.run(go)


def seeded_counts(t):
    def go(ctx):
        out = {}
        for table in ["users", "bank_accounts", "units", "tenants", "leases", "charges", "payments", "tenant_links"]:
            out[table] = len([r for r in ctx.db.query(table).collect() if r.get("seeded")])
        return out

    return t.run(go)


class TestDemoSeed:
    def test_is_internal_only(self):
        load_functions()
        for name in ("demo:seed", "demo:reset"):
            assert not REGISTRY[name].public

    def test_creates_the_landlord_five_linked_tenants_an_active_fake_account_and_five_leases(self):
        t = make()
        t.mutation("demo:seed", {"demoDate": D})

        def go(ctx):
            return {
                "users": ctx.db.query("users").collect(),
                "tenants": ctx.db.query("tenants").collect(),
                "leases": ctx.db.query("leases").collect(),
                "accounts": ctx.db.query("bank_accounts").collect(),
                "links": ctx.db.query("tenant_links").collect(),
                "today": ctx.db.query("app_state").with_index("by_key", "today").unique(),
            }

        data = t.run(go)
        assert len(data["users"]) == 6
        assert all(u.get("seeded") for u in data["users"])
        landlord = next(u for u in data["users"] if u["phone"] == DEMO_LANDLORD["phone"])
        assert landlord["name"] == "Carlos Ramírez"
        assert len(data["accounts"]) == 1
        match(
            data["accounts"][0],
            {
                "landlordId": landlord["_id"],
                "alias": "Cuenta de rentas",
                "holderName": "Carlos Ramírez",
                "clabe": "012180001234567899",
                "status": "ACTIVE",
                "mode": "fake",
                "seeded": True,
            },
        )
        assert re.fullmatch(r"fake_[0-9A-Z]{26}", data["accounts"][0]["peyBankAccountId"])
        assert len(data["tenants"]) == 5
        for tenant in data["tenants"]:
            user = next(u for u in data["users"] if u["phone"] == tenant["phone"])
            assert tenant["userId"] == user["_id"]
            assert tenant["name"] == user["name"]
        assert len(data["leases"]) == 5
        for lease in data["leases"]:
            match(lease, {"landlordId": landlord["_id"], "status": "active", "startDate": "2025-10-01", "seeded": True})
        assert len(data["links"]) == 5
        assert data["today"]["value"] == D

    def test_anas_charges_follow_the_spec(self):
        t = make()
        t.mutation("demo:seed", {"demoDate": D})
        a = lease_of(t, "ana")
        lease, charges = a["lease"], a["charges"]
        match(lease, {"rentCentavos": 1_250_000, "dueDay": 15})
        assert len(charges) == 13
        paid = [c for c in charges if c["status"] == "paid"]
        assert len(paid) == 12
        assert len([c for c in paid if c["daysLate"] == 0]) == 11
        match(
            charges[0],
            {"period": "2025-11", "dueDate": "2025-11-15", "paidDate": "2025-11-19", "daysLate": 4, "paidVia": "codi"},
        )
        for c in paid[1:]:
            assert c["paidDate"] == c["dueDate"]
        match(
            charges[12],
            {"period": "2026-11", "dueDate": D, "status": "scheduled", "demoLive": True, "amountCentavos": 1_250_000, "seeded": True},
        )
        assert all(not c.get("demoLive") for c in charges[:12])

    def test_anas_deposit(self):
        t = make()
        t.mutation("demo:seed", {"demoDate": D})
        a = lease_of(t, "ana")
        assert a["lease"]["startDate"] == "2025-10-01"
        extras = a["extras"]
        assert len(extras) == 1
        match(
            extras[0],
            {
                "kind": "extra",
                "category": "deposit",
                "label": "Depósito",
                "period": "2025-10",
                "dueDate": "2025-10-01",
                "paidDate": "2025-10-01",
                "status": "paid",
                "paidVia": "codi",
                "daysLate": 0,
                "amountCentavos": 1_250_000,
                "seeded": True,
            },
        )
        for key in ("luis", "maria", "jorge", "sofia"):
            assert len(lease_of(t, key)["extras"]) == 0
        carlos = sign_in(t, DEMO_LANDLORD["phone"])
        cobros = t.query("charges:listForLandlord", {"sessionToken": carlos})
        assert all(r["kind"] == "rent" for r in cobros["rows"])
        receipt = t.query("receipts:get", {"sessionToken": carlos, "chargeId": extras[0]["_id"]})
        match(receipt, {"kind": "extra", "concept": "Depósito en garantía", "paidVia": "codi"})

    def test_in_live_mode_the_demo_charge_is_one_centavo_and_the_history_keeps_the_full_rent(self):
        t = make({"PEY_MODE": "live"})
        t.mutation("demo:seed", {"demoDate": D})
        charges = lease_of(t, "ana")["charges"]
        match(charges[12], {"demoLive": True, "amountCentavos": 1})
        assert charges[11]["amountCentavos"] == 1_250_000

    def test_every_paid_charge_has_a_matching_seeded_payment(self):
        t = make()
        t.mutation("demo:seed", {"demoDate": D})
        charges, payments = t.run(lambda ctx: (ctx.db.query("charges").collect(), ctx.db.query("payments").collect()))
        paid = [c for c in charges if c["status"] == "paid"]
        assert len(payments) == len(paid)
        for charge in paid:
            payment = next(p for p in payments if p["_id"] == charge["paidPaymentId"])
            match(
                payment,
                {
                    "chargeId": charge["_id"],
                    "type": "seed",
                    "seeded": True,
                    "matchedBy": "none",
                    "isDuplicate": False,
                    "amountMismatch": False,
                    "amountCentavos": charge["amountCentavos"],
                    "datePaid": charge["paidAt"],
                },
            )
            assert re.fullmatch(r"MBAN0100\d{14}", payment["trackingKey"])
            assert charge["paidDate"] <= D
            local = dt.datetime.fromtimestamp((charge["paidAt"] - 6 * 3_600_000) / 1000, dt.timezone.utc)
            assert local.strftime("%Y-%m-%d") == charge["paidDate"]
        assert len({c["numRef"] for c in charges}) == len(charges)

    def test_historial_gives_carlos_every_month_from_the_deposit_through_this_one_in_two_years(self):
        t = make()
        t.mutation("demo:seed", {"demoDate": D})
        token = sign_in(t, DEMO_LANDLORD["phone"])
        history = t.query("charges:historyForLandlord", {"sessionToken": token})
        periods = [m["period"] for m in history["months"]]
        assert periods[0] == "2026-11"
        assert periods[-1] == "2025-10"
        assert periods == sorted(periods, reverse=True)
        assert [y["year"] for y in history["years"]] == ["2026", "2025"]
        charges = t.run(lambda ctx: ctx.db.query("charges").collect())

        def of_year(year):
            return [c for c in charges if c["period"].startswith(year) and c["period"] <= "2026-11"]

        for total in history["years"]:
            year = of_year(total["year"])
            assert total["dueCentavos"] == sum(c["amountCentavos"] for c in year)
            assert total["collectedCentavos"] == sum(c["amountCentavos"] for c in year if c["status"] == "paid")
        assert t.query("charges:listForLandlord", {"sessionToken": token})["hasHistory"] is True
        october = t.query("charges:listForLandlordMonth", {"sessionToken": token, "period": "2026-10"})
        assert len(october["rows"]) == history["months"][1]["chargeCount"]

    def test_cobros_shows_this_months_five_rentals_and_sofias_last_month_as_overdue(self):
        t = make()
        t.mutation("demo:seed", {"demoDate": D})
        token = sign_in(t, DEMO_LANDLORD["phone"])
        cobros = t.query("charges:listForLandlord", {"sessionToken": token})
        assert cobros["today"] == D
        assert [[r["tenantName"], r["unitLabel"], r["dueDate"], r["badge"]] for r in cobros["rows"]] == [
            ["Jorge Ruiz", "Casa Coyoacán", "2026-11-09", "Atrasado"],
            ["Luis Hernández", "Depto 1", "2026-11-10", "Pagado"],
            ["Ana López", "Depto 3", "2026-11-15", "Pendiente"],
            ["Sofía Torres", "Local 2", "2026-11-17", "Pendiente"],
            ["María Fernández", "Depto 2", "2026-11-20", "Pendiente"],
        ]
        assert [[r["tenantName"], r["period"], r["status"]] for r in cobros["overdue"]] == [["Sofía Torres", "2026-10", "late"]]
        me = t.query("auth:me", {"sessionToken": token})
        match(me, {"isLandlord": True, "isTenant": False})

    def test_each_tenant_sees_their_rental_in_tu_renta(self):
        t = make()
        t.mutation("demo:seed", {"demoDate": D})
        for spec in DEMO_TENANTS.values():
            token = sign_in(t, spec["phone"])
            rentals = t.query("charges:listForTenant", {"sessionToken": token})
            assert len(rentals) == 1
            match(
                rentals[0],
                {"unitLabel": spec["unitLabel"], "landlordName": "Carlos Ramírez", "rentCentavos": spec["rentCentavos"]},
            )
            assert rentals[0]["charges"][0]["period"] == "2026-11"

    def test_the_other_scenarios_have_the_intended_current_state_and_history(self):
        t = make()
        t.mutation("demo:seed", {"demoDate": D})
        luis = lease_of(t, "luis")
        assert len(luis["charges"]) == 9
        assert all(c["status"] == "paid" and c["daysLate"] == 0 for c in luis["charges"])
        match(luis["charges"][-1], {"period": "2026-11", "paidDate": "2026-11-10"})

        maria = lease_of(t, "maria")
        assert len(maria["charges"]) == 7
        assert len([c for c in maria["charges"] if (c.get("daysLate") or 0) > 3]) == 1
        match(maria["charges"][-1], {"status": "scheduled", "dueDate": "2026-11-20"})

        jorge = lease_of(t, "jorge")
        assert len(jorge["charges"]) == 11
        assert len([c for c in jorge["charges"] if (c.get("daysLate") or 0) > 3]) >= 3
        match(jorge["charges"][-1], {"status": "late", "period": "2026-11"})

        sofia = lease_of(t, "sofia")
        assert [c["status"] for c in sofia["charges"]][-2:] == ["late", "scheduled"]
        assert all(c["status"] == "paid" for c in sofia["charges"][:-2])

    def test_receipts_work_for_a_seeded_paid_charge(self):
        t = make()
        t.mutation("demo:seed", {"demoDate": D})
        charge = lease_of(t, "luis")["charges"][-1]
        token = sign_in(t, DEMO_TENANTS["luis"]["phone"])
        receipt = t.query("receipts:get", {"sessionToken": token, "chargeId": charge["_id"]})
        match(
            receipt,
            {
                "folio": f"RC-{charge['numRef']}",
                "landlordName": "Carlos Ramírez",
                "tenantName": "Luis Hernández",
                "unitLabel": "Depto 1",
                "amountCentavos": 980_000,
                "paidVia": "codi",
                "paidDate": "2026-11-10",
                "dueDate": "2026-11-10",
                "daysLate": 0,
            },
        )
        assert receipt["trackingKey"].startswith("MBAN0100")
        landlord_token = sign_in(t, DEMO_LANDLORD["phone"])
        match(
            t.query("receipts:get", {"sessionToken": landlord_token, "chargeId": charge["_id"]}),
            {"folio": receipt["folio"]},
        )

    def test_reset_can_give_ana_a_real_celular_linked_to_her_account(self):
        t = make()
        t.mutation("demo:seed", {"demoDate": D})
        t.mutation("demo:reset", {"demoDate": D, "anaPhone": "+52 1 656 123 4567"})
        ana = t.run(lambda ctx: ctx.db.query("tenants").with_index("by_phone", "6561234567").unique())
        user = t.run(lambda ctx: ctx.db.query("users").with_index("by_phone", "6561234567").unique())
        assert ana["name"] == DEMO_TENANTS["ana"]["name"]
        assert ana["userId"] == user["_id"]
        expect_app_error(lambda: t.mutation("demo:reset", {"demoDate": D, "anaPhone": "123"}), "TELEFONO_INVALIDO")

    def test_the_0807_job_never_pushes_the_demo_charge(self):
        t = make()
        t.mutation("demo:seed", {"demoDate": D})
        t.mutation("jobs:morningPushes", {})

        def go(ctx):
            live = next(c for c in ctx.db.query("charges").collect() if c.get("demoLive"))
            return ctx.db.query("payment_attempts").with_index("by_charge", live["_id"]).collect()

        assert len(t.run(go)) == 0

    def test_seeding_twice_does_not_duplicate(self):
        t = make()
        t.mutation("demo:seed", {"demoDate": D})
        before = seeded_counts(t)
        again = t.mutation("demo:seed", {"demoDate": "2026-12-01"})
        assert again["alreadySeeded"] is True
        assert seeded_counts(t) == before

    def test_refuses_to_seed_over_a_non_demo_account_holding_a_demo_phone(self):
        t = make()
        t.run(lambda ctx: ctx.db.insert("users", {"phone": DEMO_LANDLORD["phone"], "name": "Otro", "createdAt": 0}))
        with pytest.raises(Exception, match="demo phone"):
            t.mutation("demo:seed", {"demoDate": D})

    def test_reset_is_idempotent_removes_what_the_demo_created_and_leaves_other_data_alone(self):
        t = make()
        other = landlord_with_lease(t)
        t.mutation("demo:seed", {"demoDate": D})
        before = seeded_counts(t)
        carlos = sign_in(t, DEMO_LANDLORD["phone"])
        ana = lease_of(t, "ana")
        live = ana["charges"][-1]
        t.mutation("payments:cobrarAhora", {"sessionToken": carlos, "chargeId": live["_id"], "kind": "qr"})
        extra_unit = t.mutation("units:create", {"sessionToken": carlos, "label": "Bodega"})

        first = t.mutation("demo:reset", {"demoDate": D})
        assert first["deleted"]["payment_attempts"] == 1
        assert first["deleted"]["sessions"] == 1
        second = t.mutation("demo:reset", {"demoDate": D})
        assert "payment_attempts" not in second["deleted"]
        assert seeded_counts(t) == before

        def go(ctx):
            return {
                "users": ctx.db.query("users").collect(),
                "leases": ctx.db.query("leases").collect(),
                "liveCharges": [c for c in ctx.db.query("charges").collect() if c.get("demoLive")],
                "attempts": ctx.db.query("payment_attempts").collect(),
                "extraUnit": ctx.db.get(extra_unit),
                "otherLease": ctx.db.get(other["leaseId"]),
            }

        state = t.run(go)
        assert [u["_id"] for u in state["users"] if not u.get("seeded")] == [other["landlord"]["userId"]]
        assert state["otherLease"] is not None
        assert len(state["leases"]) == 6
        assert len(state["liveCharges"]) == 1
        match(state["liveCharges"][0], {"status": "scheduled", "dueDate": D})
        assert len(state["attempts"]) == 0
        assert state["extraUnit"] is None
        expect_app_error(lambda: t.query("auth:me", {"sessionToken": carlos}), "NO_AUTORIZADO")
        other_cobros = t.query("charges:listForLandlord", {"sessionToken": other["landlord"]["token"]})
        assert len(other_cobros["rows"]) == 1

    def test_every_demo_date_gives_a_consistent_set_of_scenarios(self):
        dates = ["2026-11-01", "2026-11-03", "2026-11-05", "2026-11-28", "2026-11-30", "2027-01-31", "2027-02-28", "2028-02-29"]
        for date in dates:
            t = make()
            t.mutation("demo:seed", {"demoDate": date})
            leases, charges = t.run(lambda ctx: (ctx.db.query("leases").collect(), ctx.db.query("charges").collect()))
            for charge in charges:
                lease = next(l for l in leases if l["_id"] == charge["leaseId"])
                assert charge["dueDate"] >= lease["startDate"], f"{date} {charge['period']}"
                if charge.get("paidDate"):
                    assert charge["paidDate"] <= date, f"{date} paid {charge['paidDate']}"
            period = date[:7]

            def current(key):
                return next(c for c in lease_of(t, key)["charges"] if c["period"] == period)

            match(current("ana"), {"dueDate": date, "status": "scheduled", "demoLive": True})
            assert current("luis")["status"] == "paid", date
            maria = current("maria")
            assert maria["status"] == "scheduled", date
            assert maria["dueDate"] >= date, date
            sofia = current("sofia")
            assert sofia["status"] == "scheduled", date
            assert sofia["dueDate"] >= date, date
            jorge = lease_of(t, "jorge")
            assert any(c["status"] == "late" for c in jorge["charges"]), date
            assert lease_of(t, "sofia")["charges"][-2]["status"] == "late", date


class TestDemoScoreEndToEnd:
    def live_charge_id(self, t):
        return next(c for c in lease_of(t, "ana")["charges"] if c.get("demoLive"))["_id"]

    def test_798_bueno_after_the_seed_a_codi_payment_on_the_due_date_gives_830_excelente(self):
        t = make()
        t.mutation("demo:seed", {"demoDate": D})
        ana = sign_in(t, DEMO_TENANTS["ana"]["phone"])
        carlos = sign_in(t, DEMO_LANDLORD["phone"])
        before = t.query("score:mine", {"sessionToken": ana})
        match(
            before,
            {
                "today": D,
                "hasRentals": True,
                "score": 79.8,
                "tier": "Bueno",
                "monthsCounted": 12,
                "onTimeMonths": 11,
                "streakMonths": 11,
                "totalDaysLate": 4,
            },
        )
        match(before["months"][0], {"period": "2026-10", "periodLabel": "octubre 2026", "onTime": True, "daysLate": 0})
        links = t.query("demo:links", {})
        assert links["reportUrl"] == f"https://rentacuenta.com/r/{links['shareToken']}"
        assert links["tenantUrl"] == f"https://rentacuenta.com/t/{links['tenantToken']}"
        match(t.query("reports:byToken", {"token": links["shareToken"]}), {"score": 79.8, "tier": "Bueno"})

        attempt_id = t.mutation(
            "payments:cobrarAhora", {"sessionToken": carlos, "chargeId": self.live_charge_id(t), "kind": "push"}
        )["attemptId"]
        run_now(t)
        t.mutation("devtools:simulatePayment", {"sessionToken": carlos, "attemptId": attempt_id})
        run_now(t)
        after = t.query("score:mine", {"sessionToken": ana})
        match(after, {"score": 83, "tier": "Excelente", "monthsCounted": 13, "onTimeMonths": 12, "streakMonths": 12})
        match(after["months"][0], {"period": "2026-11", "paidDate": D, "onTime": True, "daysLate": 0})
        match(
            t.query("reports:byToken", {"token": links["shareToken"]}),
            {"score": 83, "tier": "Excelente", "monthsCounted": 13},
        )

    def test_paid_through_the_tenants_own_push_one_day_late_829(self):
        t = make()
        t.mutation("demo:seed", {"demoDate": D})
        ana = sign_in(t, DEMO_TENANTS["ana"]["phone"])
        t.clock.set_iso("2026-11-16T18:00:00Z")
        attempt_id = t.mutation("payments:pagarPush", {"sessionToken": ana, "chargeId": self.live_charge_id(t)})["attemptId"]
        run_now(t)
        t.mutation("devtools:simulatePayment", {"sessionToken": ana, "attemptId": attempt_id})
        run_now(t)
        match(t.query("score:mine", {"sessionToken": ana}), {"score": 82.9, "totalDaysLate": 5})

    def test_a_landlord_without_rentals_of_their_own_has_no_score(self):
        t = make()
        t.mutation("demo:seed", {"demoDate": D})
        carlos = sign_in(t, DEMO_LANDLORD["phone"])
        match(
            t.query("score:mine", {"sessionToken": carlos}),
            {"hasRentals": False, "score": None, "tier": "En construcción", "components": [], "months": []},
        )

    def test_reset_replaces_the_seeded_share_link(self):
        t = make()
        t.mutation("demo:seed", {"demoDate": D})
        first = t.query("demo:links", {})
        t.mutation("demo:reset", {"demoDate": D})
        second = t.query("demo:links", {})
        assert second["shareToken"] != first["shareToken"]
        assert t.query("reports:byToken", {"token": first["shareToken"]}) == {"status": "unavailable"}
        assert t.run(lambda ctx: len(ctx.db.query("share_links").collect())) == 1
