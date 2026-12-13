"""Port of convex/declared.test.ts."""

from helpers import sign_up
from pay_helpers import all_rows, make_backend, patch, row, utc_ms, with_tenant
from rc.testing import expect_app_error

NOW = utc_ms(2026, 11, 17, 18)


class TestDeclare:
    def test_marks_charge_paid_without_codi_everywhere(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        tok = {"sessionToken": a["landlord"]["token"]}
        res = t.mutation(
            "declared:declare",
            {**tok, "chargeId": a["charge"]["_id"], "paidDate": "2026-11-16", "method": "efectivo", "note": "  En mano "},
        )
        charge = row(t, a["charge"]["_id"])
        assert (charge["status"], charge["paidVia"], charge["paidDate"], charge["daysLate"]) == ("paid", "declared", "2026-11-16", 1)
        decl = row(t, res["declaredPaymentId"])
        assert decl["chargeId"] == a["charge"]["_id"] and decl["leaseId"] == a["leaseId"]
        assert decl["landlordId"] == a["landlord"]["userId"] and decl["amountCentavos"] == 1
        assert decl["method"] == "efectivo" and decl["note"] == "En mano"
        rows = t.query("charges:listForLandlord", tok)["rows"]
        assert rows[0]["badge"] == "Pagado · sin CoDi®" and rows[0]["paidVia"] == "declared"
        rentals = t.query("charges:listForTenant", {"sessionToken": a["tenant"]["token"]})
        assert rentals[0]["charges"][0]["badge"] == "Pagado · sin CoDi®" and rentals[0]["charges"][0]["paidVia"] == "declared"
        detail = t.query("charges:getForLandlord", {**tok, "chargeId": a["charge"]["_id"]})
        assert detail["declared"]["paidDate"] == "2026-11-16" and detail["declared"]["method"] == "efectivo" and detail["declared"]["note"] == "En mano"
        receipt = t.query("receipts:get", {"sessionToken": a["tenant"]["token"], "chargeId": a["charge"]["_id"]})
        assert receipt["paidVia"] == "declared" and receipt["paidDate"] == "2026-11-16"
        assert "paidAt" not in receipt

    def test_refusals(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        args = {"sessionToken": a["landlord"]["token"], "chargeId": a["charge"]["_id"], "paidDate": "2026-11-17", "method": "otro"}
        for paid_date in ("2026-11-18", "17/11/2026", "2026-02-30"):
            expect_app_error(lambda: t.mutation("declared:declare", {**args, "paidDate": paid_date}), "DATOS_INVALIDOS")
        expect_app_error(lambda: t.mutation("declared:declare", {**args, "note": "x" * 201}), "DATOS_INVALIDOS")
        other = sign_up(t)
        expect_app_error(lambda: t.mutation("declared:declare", {**args, "sessionToken": other["token"]}), "NO_ENCONTRADO")
        expect_app_error(lambda: t.mutation("declared:declare", {**args, "sessionToken": a["tenant"]["token"]}), "NO_ENCONTRADO")

        t.mutation("payments:cobrarAhora", {"sessionToken": a["landlord"]["token"], "chargeId": a["charge"]["_id"], "kind": "push"})
        expect_app_error(lambda: t.mutation("declared:declare", args), "SOLICITUD_PENDIENTE")

        patch(t, a["charge"]["_id"], {"status": "paid", "paidVia": "codi", "paidDate": "2026-11-15"})
        expect_app_error(lambda: t.mutation("declared:declare", args), "YA_PAGADO")
        assert all_rows(t, "declared_payments") == []

    def test_declared_charge_cannot_be_charged_through_codi(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        t.mutation(
            "declared:declare",
            {"sessionToken": a["landlord"]["token"], "chargeId": a["charge"]["_id"], "paidDate": "2026-11-17", "method": "transferencia"},
        )
        expect_app_error(lambda: t.mutation("payments:pagarPush", {"sessionToken": a["tenant"]["token"], "chargeId": a["charge"]["_id"]}), "YA_PAGADO")
        expect_app_error(
            lambda: t.mutation(
                "declared:declare",
                {"sessionToken": a["landlord"]["token"], "chargeId": a["charge"]["_id"], "paidDate": "2026-11-17", "method": "otro"},
            ),
            "YA_PAGADO",
        )


class TestUndo:
    def declared(self, t):
        a = with_tenant(t)
        t.mutation(
            "declared:declare",
            {"sessionToken": a["landlord"]["token"], "chargeId": a["charge"]["_id"], "paidDate": "2026-11-15", "method": "efectivo"},
        )
        return a

    def test_inside_grace_back_to_scheduled_and_can_declare_again(self):
        t = make_backend(NOW)
        a = self.declared(t)
        tok = {"sessionToken": a["landlord"]["token"], "chargeId": a["charge"]["_id"]}
        assert t.mutation("declared:undo", tok) == {"status": "scheduled"}
        charge = row(t, a["charge"]["_id"])
        assert charge["status"] == "scheduled"
        for k in ("paidVia", "paidDate", "daysLate"):
            assert k not in charge
        assert all_rows(t, "declared_payments")[0].get("undoneAt") is not None
        assert t.query("charges:getForLandlord", tok)["declared"] is None
        expect_app_error(lambda: t.mutation("declared:undo", tok), "NO_DECLARADO")
        t.mutation("declared:declare", {**tok, "paidDate": "2026-11-16", "method": "otro"})
        charge = row(t, a["charge"]["_id"])
        assert charge["status"] == "paid" and charge["paidDate"] == "2026-11-16"

    def test_after_grace_late_and_with_expired_request_expired(self):
        t = make_backend(NOW)
        a = self.declared(t)
        t.mutation("appState:setToday", {"date": "2026-11-19"})
        assert t.mutation("declared:undo", {"sessionToken": a["landlord"]["token"], "chargeId": a["charge"]["_id"]}) == {"status": "late"}

        b = with_tenant(t)
        t.mutation("appState:setToday", {"date": "2026-11-17"})
        attempt_id = t.mutation(
            "payments:cobrarAhora", {"sessionToken": b["landlord"]["token"], "chargeId": b["charge"]["_id"], "kind": "qr"}
        )["attemptId"]
        patch(t, attempt_id, {"status": "expired"})
        t.mutation(
            "declared:declare",
            {"sessionToken": b["landlord"]["token"], "chargeId": b["charge"]["_id"], "paidDate": "2026-11-17", "method": "efectivo"},
        )
        assert t.mutation("declared:undo", {"sessionToken": b["landlord"]["token"], "chargeId": b["charge"]["_id"]}) == {"status": "expired"}

    def test_only_the_landlord_and_only_a_declared_charge(self):
        t = make_backend(NOW)
        a = self.declared(t)
        expect_app_error(lambda: t.mutation("declared:undo", {"sessionToken": a["tenant"]["token"], "chargeId": a["charge"]["_id"]}), "NO_ENCONTRADO")
        patch(t, a["charge"]["_id"], {"paidVia": "codi"})
        expect_app_error(lambda: t.mutation("declared:undo", {"sessionToken": a["landlord"]["token"], "chargeId": a["charge"]["_id"]}), "NO_DECLARADO")
