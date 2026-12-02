"""Port of convex/extras.test.ts."""

import re

from helpers import charge_for_lease, landlord_with_lease, post_webhook, sign_in
from pay_helpers import attempts_of, make_backend, patch, row, run_now, utc_ms, with_tenant
from rc.lib.charges import ensure_charge, sync_current_charge
from rc.lib.demo_cast import DEMO_LANDLORD, DEMO_TENANTS
from rc.lib.payments import concept_for, concept_for_charge
from rc.lib.pey.fake import payment_payload
from rc.testing import expect_app_error

NOW = utc_ms(2026, 11, 17, 18)


def create_water(t, a, due_date="2026-11-20"):
    return t.mutation(
        "charges:createExtra",
        {"sessionToken": a["landlord"]["token"], "leaseId": a["leaseId"], "category": "water", "amountCentavos": 35_000, "dueDate": due_date},
    )


class TestCreateExtra:
    def test_stores_extra_with_own_numref_label_and_period(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        extra = row(t, create_water(t, a))
        for k, val in {
            "kind": "extra", "category": "water", "label": "Agua", "period": "2026-11", "dueDate": "2026-11-20",
            "graceEndDate": "2026-11-23", "amountCentavos": 35_000, "status": "scheduled",
            "leaseId": a["leaseId"], "tenantId": a["tenantId"],
        }.items():
            assert extra[k] == val, k
        assert extra["numRef"] != a["rent"]["numRef"]
        other = t.mutation(
            "charges:createExtra",
            {
                "sessionToken": a["landlord"]["token"], "leaseId": a["leaseId"], "category": "other",
                "label": "  Reparación   de  boiler ", "amountCentavos": 120_000, "dueDate": "2026-11-17",
            },
        )
        o = row(t, other)
        assert o["category"] == "other" and o["label"] == "Reparación de boiler"

    def test_back_dated_extra_past_grace_reads_atrasado(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        extra = row(t, create_water(t, a, "2026-11-01"))
        assert extra["status"] == "late" and extra["period"] == "2026-11"

    def test_only_the_leases_landlord_may_create_one(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        stranger = landlord_with_lease(t)
        args = {"leaseId": a["leaseId"], "category": "gas", "amountCentavos": 10_000, "dueDate": "2026-11-20"}
        expect_app_error(lambda: t.mutation("charges:createExtra", {**args, "sessionToken": stranger["landlord"]["token"]}), "NO_ENCONTRADO")
        expect_app_error(lambda: t.mutation("charges:createExtra", {**args, "sessionToken": a["tenant"]["token"]}), "NO_ENCONTRADO")
        expect_app_error(lambda: t.mutation("charges:createExtra", {**args, "sessionToken": "nope"}), "NO_AUTORIZADO")

    def test_validates_amount_label_and_date(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        base = {
            "sessionToken": a["landlord"]["token"], "leaseId": a["leaseId"], "category": "maintenance",
            "amountCentavos": 50_000, "dueDate": "2026-11-20",
        }
        bad = [
            {"amountCentavos": 0}, {"amountCentavos": 12.5}, {"amountCentavos": 100_000_001},
            {"dueDate": "2026-02-30"}, {"dueDate": "mañana"}, {"dueDate": "2028-01-01"},
            {"category": "other"}, {"category": "other", "label": "   "}, {"category": "other", "label": "x" * 25},
        ]
        for change in bad:
            expect_app_error(lambda: t.mutation("charges:createExtra", {**base, **change}), "DATOS_INVALIDOS")
        patch(t, a["leaseId"], {"endDate": "2026-11-30"})
        expect_app_error(lambda: t.mutation("charges:createExtra", {**base, "dueDate": "2026-12-01"}), "DATOS_INVALIDOS")
        patch(t, a["leaseId"], {"status": "ended"})
        expect_app_error(lambda: t.mutation("charges:createExtra", base), "RENTA_TERMINADA")


class TestDeleteExtra:
    def test_deletes_unpaid_extra_with_closed_requests(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        cid = create_water(t, a)
        t.mutation("payments:cobrarAhora", {"sessionToken": a["landlord"]["token"], "chargeId": cid, "kind": "push"})
        run_now(t)
        patch(t, attempts_of(t, cid)[0]["_id"], {"status": "expired"})
        t.mutation("charges:deleteExtra", {"sessionToken": a["landlord"]["token"], "chargeId": cid})
        assert row(t, cid) is None
        assert attempts_of(t, cid) == []

    def test_refusals(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        cid = create_water(t, a)
        stranger = landlord_with_lease(t)

        def delete(token, charge_id=cid):
            return lambda: t.mutation("charges:deleteExtra", {"sessionToken": token, "chargeId": charge_id})

        expect_app_error(delete(stranger["landlord"]["token"]), "NO_ENCONTRADO")
        expect_app_error(delete(a["tenant"]["token"]), "NO_ENCONTRADO")
        expect_app_error(delete(a["landlord"]["token"], a["rent"]["_id"]), "DATOS_INVALIDOS")

        attempt_id = t.mutation("payments:cobrarAhora", {"sessionToken": a["landlord"]["token"], "chargeId": cid, "kind": "push"})["attemptId"]
        expect_app_error(delete(a["landlord"]["token"]), "SOLICITUD_PENDIENTE")
        run_now(t)
        expect_app_error(delete(a["landlord"]["token"]), "SOLICITUD_PENDIENTE")
        t.mutation("devtools:simulatePayment", {"sessionToken": a["landlord"]["token"], "attemptId": attempt_id})
        run_now(t)
        expect_app_error(delete(a["landlord"]["token"]), "YA_PAGADO")

        declared_id = create_water(t, a, "2026-11-25")
        t.mutation(
            "declared:declare",
            {"sessionToken": a["landlord"]["token"], "chargeId": declared_id, "paidDate": "2026-11-17", "method": "efectivo"},
        )
        expect_app_error(delete(a["landlord"]["token"], declared_id), "YA_PAGADO")
        assert row(t, cid)["status"] == "paid"


class TestExtrasNeverTouchRent:
    def test_ensure_charge_still_creates_rent_when_extra_due_that_month(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        create_water(t, a, "2026-12-05")

        def go(ctx):
            lease = ctx.db.get(a["leaseId"])
            return ensure_charge(ctx, lease, "2026-12"), ensure_charge(ctx, lease, "2026-12")

        first, second = t.run(go)
        assert first is not None and second is None
        december = t.run(lambda ctx: ctx.db.query("charges").with_index("by_lease_period", a["leaseId"], "2026-12").collect())
        assert sorted(c.get("kind") or "rent" for c in december) == ["extra", "rent"]

    def test_sync_current_charge_rederives_rent_not_extra(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        extra_id = create_water(t, a)

        def go(ctx):
            ctx.db.patch(a["leaseId"], {"rentCentavos": 900_000})
            sync_current_charge(ctx, ctx.db.get(a["leaseId"]), "2026-11-17")

        t.run(go)
        assert row(t, a["rent"]["_id"])["amountCentavos"] == 900_000
        assert row(t, extra_id)["amountCentavos"] == 35_000


class TestJobs:
    def test_morning_never_pushes_an_extra(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        today = create_water(t, a, "2026-11-17")
        reminder = create_water(t, a, "2026-11-14")
        result = t.mutation("jobs:morningPushes", {})
        assert result["dueCandidates"] == 0 and result["reminderCandidates"] == 0 and result["sent"] == 0
        assert attempts_of(t, today) == [] and attempts_of(t, reminder) == []
        assert row(t, today).get("autoDuePushAt") is None
        assert row(t, reminder).get("autoReminderPushAt") is None

    def test_midnight_marks_overdue_extra_late_and_requests_nothing(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        cid = t.run(
            lambda ctx: ctx.db.insert(
                "charges",
                {
                    "leaseId": a["leaseId"], "landlordId": a["landlord"]["userId"], "tenantId": a["tenantId"],
                    "kind": "extra", "category": "electricity", "label": "Luz", "period": "2026-11",
                    "dueDate": "2026-11-02", "graceEndDate": "2026-11-05", "amountCentavos": 40_000,
                    "numRef": "88888", "status": "scheduled",
                },
            )
        )
        t.mutation("jobs:midnight", {})
        assert row(t, cid)["status"] == "late"
        assert attempts_of(t, cid) == []


class TestPayingAnExtra:
    def test_own_concept(self):
        assert concept_for_charge({"period": "2026-11", "kind": "extra", "label": "Agua"}, "Depto 3") == "Agua nov 2026 Depto 3"
        assert concept_for_charge({"period": "2026-11"}, "Depto 3") == "Renta nov 2026 Depto 3"
        assert len(concept_for("2026-11", "Departamento 302 torre norte", "Mantenimiento")) <= 40

    def test_cobrar_ahora_on_an_extra_only_the_extra_turns_paid(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        cid = create_water(t, a)
        tok = {"sessionToken": a["landlord"]["token"]}
        attempt_id = t.mutation("payments:cobrarAhora", {**tok, "chargeId": cid, "kind": "push"})["attemptId"]
        run_now(t)
        view = t.query("attempts:get", {**tok, "attemptId": attempt_id})
        assert (view["status"], view["amountCentavos"], view["chargeKind"], view["chargeLabel"]) == ("pending", 35_000, "extra", "Agua")
        t.mutation("devtools:simulatePayment", {**tok, "attemptId": attempt_id})
        run_now(t)
        c = row(t, cid)
        assert (c["status"], c["paidVia"], c["paidDate"]) == ("paid", "codi", "2026-11-17")
        assert row(t, a["rent"]["_id"])["status"] != "paid"
        receipt = t.query("receipts:get", {"sessionToken": a["tenant"]["token"], "chargeId": cid})
        assert receipt["kind"] == "extra" and receipt["concept"] == "Agua" and receipt["amountCentavos"] == 35_000
        assert re.match(r"^RC-", receipt["folio"])

    def test_webhook_matched_by_extras_num_ref_pays_the_extra(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        cid = create_water(t, a)
        extra = row(t, cid)
        status, _ = post_webhook(
            t,
            payment_payload(
                {
                    "kind": "push", "amountCentavos": 35_000, "numRef": extra["numRef"], "concept": "Agua nov 2026 Depto 3",
                    "peyTransactionId": "tx_extra_1", "bankAccountId": a["peyBankAccountId"], "datePaidMs": NOW,
                    "externalMetadata": {},
                }
            ),
        )
        assert status == 200
        c = row(t, cid)
        assert c["status"] == "paid" and c["paidVia"] == "codi"
        assert row(t, a["rent"]["_id"])["status"] != "paid"


class TestLists:
    def test_lists_carry_kind_and_label(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        cid = create_water(t, a)
        tok = {"sessionToken": a["landlord"]["token"]}
        lease = t.query("charges:listForLease", {**tok, "leaseId": a["leaseId"]})
        assert [[c["kind"], c.get("label")] for c in lease] == [["rent", None], ["extra", "Agua"]]
        cobros = t.query("charges:listForLandlord", tok)
        assert [[r["kind"], r.get("label"), r["badge"]] for r in cobros["rows"]] == [["rent", None, "Pendiente"], ["extra", "Agua", "Pendiente"]]
        detail = t.query("charges:getForLandlord", {**tok, "chargeId": cid})
        assert (detail["kind"], detail["category"], detail["label"]) == ("extra", "water", "Agua")
        rental = t.query("charges:listForTenant", {"sessionToken": a["tenant"]["token"]})[0]
        extra = next(c for c in rental["charges"] if c["_id"] == cid)
        assert extra["kind"] == "extra" and extra["label"] == "Agua" and extra["payable"] is True

    def test_twelve_rent_months_are_not_crowded_out_by_extras(self):
        t = make_backend(NOW)
        a = with_tenant(t)

        def go(ctx):
            ctx.db.patch(a["leaseId"], {"startDate": "2025-01-01"})
            lease = ctx.db.get(a["leaseId"])
            for period in ["2025-11", "2025-12", *[f"2026-{i + 1:02d}" for i in range(10)]]:
                ensure_charge(ctx, lease, period)

        t.run(go)
        for day in ("2026-11-18", "2026-11-19", "2026-11-20"):
            create_water(t, a, day)
        lst = t.query("charges:listForLease", {"sessionToken": a["landlord"]["token"], "leaseId": a["leaseId"]})
        assert len([c for c in lst if c["kind"] == "rent"]) == 12
        assert [c["dueDate"] for c in lst if c["kind"] == "extra"] == ["2026-11-20", "2026-11-19", "2026-11-18"]


class TestScoreNeverCountsExtras:
    def test_anas_score_stays_the_same(self):
        t = make_backend(utc_ms(2026, 11, 21, 18))
        t.mutation("demo:seed", {"demoDate": "2026-11-21"})
        ana = sign_in(t, DEMO_TENANTS["ana"]["phone"])
        carlos = sign_in(t, DEMO_LANDLORD["phone"])
        before = t.query("score:mine", {"sessionToken": ana})
        assert before["score"] == 79.8

        def find(ctx):
            tenant = ctx.db.query("tenants").with_index("by_phone", DEMO_TENANTS["ana"]["phone"]).unique()
            return ctx.db.query("leases").with_index("by_tenant", tenant["_id"]).unique()["_id"]

        ana_lease = t.run(find)

        def create(due_date):
            return t.mutation(
                "charges:createExtra",
                {"sessionToken": carlos, "leaseId": ana_lease, "category": "maintenance", "amountCentavos": 80_000, "dueDate": due_date},
            )

        create("2026-10-01")
        paid_late = create("2026-11-01")
        attempt_id = t.mutation("payments:cobrarAhora", {"sessionToken": carlos, "chargeId": paid_late, "kind": "push"})["attemptId"]
        run_now(t)
        t.mutation("devtools:simulatePayment", {"sessionToken": carlos, "attemptId": attempt_id})
        run_now(t)
        c = row(t, paid_late)
        assert (c["status"], c["paidVia"], c["daysLate"]) == ("paid", "codi", 20)
        assert t.query("score:mine", {"sessionToken": ana}) == before


class TestTenantWebPage:
    def test_unpaid_extras_listed_paid_then_in_history(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        cid = create_water(t, a)
        token = t.run(lambda ctx: next(l for l in ctx.db.query("tenant_links").collect() if l["leaseId"] == a["leaseId"])["token"])
        page = t.query("tenantPage:get", {"token": token})
        assert page["status"] == "ok"
        assert page["currentCharge"]["_id"] == a["rent"]["_id"]
        assert page["unpaidCount"] == 1
        assert page["extras"] == [
            {
                "_id": cid, "label": "Agua", "period": "2026-11", "amountCentavos": 35_000, "dueDate": "2026-11-20",
                "status": "scheduled", "badge": "Pendiente", "latestAttempt": None,
            }
        ]
        assert [h["kind"] for h in page["history"]] == ["rent"]

        attempt_id = t.mutation("tenantPage:pagarQr", {"token": token, "chargeId": cid})["attemptId"]
        run_now(t)
        t.mutation("devtools:simulatePayment", {"sessionToken": a["landlord"]["token"], "attemptId": attempt_id})
        run_now(t)
        paid = t.query("tenantPage:get", {"token": token})
        assert paid["status"] == "ok"
        assert paid["extras"] == []
        assert [[h["kind"], h.get("label"), h["badge"]] for h in paid["history"]] == [["extra", "Agua", "Pagado"], ["rent", None, "Pendiente"]]
