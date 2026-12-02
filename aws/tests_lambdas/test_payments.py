"""Port of convex/payments.test.ts."""

import json

import pytest

from helpers import sign_up
from pay_helpers import all_rows, make_backend, patch, row, run_now, utc_ms, with_tenant
from rc.lib import env as _lib_env  # noqa: F401  (keeps rc.lib.env importable for monkeypatching)
from rc.lib.payments import concept_for, period_label
from rc.lib.pey import client as pey_client_mod
from rc.lib.pey.live import LiveClient
from rc.testing import expect_app_error

NOW = utc_ms(2026, 11, 17, 18)


def attempt_count(t):
    return len(all_rows(t, "payment_attempts"))


def test_concept_and_labels():
    assert concept_for("2026-11", "Depto 3") == "Renta nov 2026 Depto 3"
    assert concept_for("2027-01", "  Casa   grande ") == "Renta ene 2027 Casa grande"
    long = concept_for("2026-12", "Departamento 302 de la torre norte con vista")
    assert len(long) <= 40
    assert long.startswith("Renta dic 2026 Departamento")
    assert period_label("2026-11") == "noviembre 2026"


class TestFakePeyEndToEnd:
    def test_cobrar_ahora_push_created_pending_paid(self):
        t = make_backend(NOW)
        a = with_tenant(t, rent_centavos=1_250_000)
        tok = {"sessionToken": a["landlord"]["token"]}
        attempt_id = t.mutation("payments:cobrarAhora", {**tok, "chargeId": a["charge"]["_id"], "kind": "push"})["attemptId"]
        view = t.query("attempts:get", {**tok, "attemptId": attempt_id})
        assert view["status"] == "created" and view["kind"] == "push"

        run_now(t)
        attempt = row(t, attempt_id)
        assert attempt["status"] == "pending"
        assert attempt["phone"] == a["tenantPhone"]
        assert attempt["initiatedBy"] == "landlord"
        assert attempt["amountCentavos"] == 1_250_000
        assert attempt["expirationSeconds"] == 600
        assert attempt["mode"] == "fake"
        assert attempt["expiresAt"] == attempt["sentAt"] + 600_000
        assert attempt["peyTransactionId"].startswith("fake_")
        assert len(attempt["peyCodiId"]) == 20 and attempt["peyCodiId"].isdigit()
        assert row(t, a["charge"]["_id"])["status"] == "sent"
        rows = t.query("charges:listForLandlord", tok)["rows"]
        assert rows[0]["latestAttempt"] == {"_id": attempt_id, "kind": "push", "status": "pending", "expiresAt": attempt["expiresAt"]}

        t.mutation("devtools:simulatePayment", {**tok, "attemptId": attempt_id})
        run_now(t)
        charge = row(t, a["charge"]["_id"])
        assert charge["status"] == "paid" and charge["paidVia"] == "codi"
        view = t.query("attempts:get", {**tok, "attemptId": attempt_id})
        assert view["status"] == "paid" and view["chargeStatus"] == "paid"
        assert view["tenantName"] == "Ana López" and view["unitLabel"] == "Depto 3"
        history = t.query("charges:listForLease", {**tok, "leaseId": a["leaseId"]})
        assert history[0]["latestAttempt"]["_id"] == attempt_id and history[0]["latestAttempt"]["status"] == "paid"

    def test_cobrar_ahora_qr_one_open_qr_per_charge(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        tok = {"sessionToken": a["landlord"]["token"]}
        args = {**tok, "chargeId": a["charge"]["_id"], "kind": "qr"}
        attempt_id = t.mutation("payments:cobrarAhora", args)["attemptId"]
        assert t.mutation("payments:cobrarAhora", args)["attemptId"] == attempt_id
        run_now(t)
        assert t.mutation("payments:cobrarAhora", args)["attemptId"] == attempt_id
        assert attempt_count(t) == 1
        view = t.query("attempts:get", {**tok, "attemptId": attempt_id})
        assert view["kind"] == "qr" and view["status"] == "pending"
        assert view["expiresAt"] - NOW >= 600_000
        assert json.loads(view["qrString"])["TYP"] == 1

        # A push can still go out while the QR is open; only a second push is refused.
        t.mutation("payments:cobrarAhora", {**args, "kind": "push"})

        t.mutation("devtools:simulatePayment", {**tok, "attemptId": attempt_id})
        run_now(t)
        assert row(t, a["charge"]["_id"])["status"] == "paid"
        assert row(t, attempt_id)["status"] == "paid"
        payments = all_rows(t, "payments")
        assert [[p["type"], p["matchedBy"]] for p in payments] == [["codi.qr.payment_received", "pey_id"]]

    def test_expired_qr_is_replaced(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        args = {"sessionToken": a["landlord"]["token"], "chargeId": a["charge"]["_id"], "kind": "qr"}
        first = t.mutation("payments:cobrarAhora", args)
        run_now(t)
        t.clock.advance(661_000)
        t.finish_in_progress_scheduled()
        assert row(t, first["attemptId"])["status"] == "expired"
        assert row(t, a["charge"]["_id"])["status"] == "expired"
        second = t.mutation("payments:cobrarAhora", args)
        assert second["attemptId"] != first["attemptId"]

    def test_pagar_push_and_receipt(self):
        t = make_backend(NOW)
        a = with_tenant(t, rent_centavos=1_250_000)
        tok = {"sessionToken": a["tenant"]["token"]}
        attempt_id = t.mutation("payments:pagarPush", {**tok, "chargeId": a["charge"]["_id"]})["attemptId"]
        run_now(t)
        attempt = row(t, attempt_id)
        assert attempt["status"] == "pending"
        assert attempt["phone"] == a["tenant"]["phone"]
        assert attempt["initiatedBy"] == "tenant_app"
        assert attempt["initiatedByUserId"] == a["tenant"]["userId"]
        expect_app_error(lambda: t.query("receipts:get", {**tok, "chargeId": a["charge"]["_id"]}), "NO_ENCONTRADO")

        t.mutation("devtools:simulatePayment", {**tok, "attemptId": attempt_id})
        run_now(t)
        rentals = t.query("charges:listForTenant", tok)
        c0 = rentals[0]["charges"][0]
        assert c0["status"] == "paid"
        assert c0["latestAttempt"]["_id"] == attempt_id and c0["latestAttempt"]["kind"] == "push" and c0["latestAttempt"]["status"] == "paid"

        receipt = t.query("receipts:get", {**tok, "chargeId": a["charge"]["_id"]})
        for k, val in {
            "folio": f"RC-{a['charge']['numRef']}",
            "landlordName": "Roberto",
            "tenantName": "Ana López",
            "unitLabel": "Depto 3",
            "period": "2026-11",
            "periodLabel": "noviembre 2026",
            "amountCentavos": 1_250_000,
            "paidDate": "2026-11-17",
            "paidVia": "codi",
            "dueDate": "2026-11-15",
            "daysLate": 2,
        }.items():
            assert receipt[k] == val, k
        assert receipt["paidAt"] - NOW < 60_000
        import re

        assert re.fullmatch(r"FAKE\d{8}", receipt["trackingKey"])
        assert re.fullmatch(r"\d{20}", receipt["codiFolio"])
        assert t.query("receipts:get", {"sessionToken": a["landlord"]["token"], "chargeId": a["charge"]["_id"]}) == receipt
        text = json.dumps(receipt)
        assert a["tenant"]["phone"] not in text and a["landlord"]["phone"] not in text
        assert not re.search(r"clabe|phone|celular", text, re.I)
        account = row(t, a["bankAccountId"])
        assert account["clabe"] not in text

    def test_fake_pey_autopay_seconds(self):
        t = make_backend(NOW)
        t.set_env({"FAKE_PEY_AUTOPAY_SECONDS": "5"})
        a = with_tenant(t)
        t.mutation("payments:cobrarAhora", {"sessionToken": a["landlord"]["token"], "chargeId": a["charge"]["_id"], "kind": "push"})
        run_now(t)
        assert row(t, a["charge"]["_id"])["status"] == "sent"
        t.clock.advance(5_000)
        t.finish_in_progress_scheduled()
        run_now(t)
        assert row(t, a["charge"]["_id"])["status"] == "paid"


class TestAuthorization:
    def test_others_get_no_encontrado(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        other = sign_up(t, name="Otro arrendador")
        cid = a["charge"]["_id"]
        expect_app_error(lambda: t.mutation("payments:cobrarAhora", {"sessionToken": other["token"], "chargeId": cid, "kind": "push"}), "NO_ENCONTRADO")
        expect_app_error(lambda: t.mutation("payments:cobrarAhora", {"sessionToken": a["tenant"]["token"], "chargeId": cid, "kind": "qr"}), "NO_ENCONTRADO")
        expect_app_error(lambda: t.mutation("payments:pagarPush", {"sessionToken": other["token"], "chargeId": cid}), "NO_ENCONTRADO")
        expect_app_error(lambda: t.mutation("payments:pagarPush", {"sessionToken": a["landlord"]["token"], "chargeId": cid}), "NO_ENCONTRADO")

        attempt_id = t.mutation("payments:pagarPush", {"sessionToken": a["tenant"]["token"], "chargeId": cid})["attemptId"]
        expect_app_error(lambda: t.query("attempts:get", {"sessionToken": other["token"], "attemptId": attempt_id}), "NO_ENCONTRADO")
        assert t.query("attempts:get", {"sessionToken": a["landlord"]["token"], "attemptId": attempt_id})["kind"] == "push"
        patch(t, cid, {"status": "paid", "paidVia": "codi", "paidDate": "2026-11-17"})
        expect_app_error(lambda: t.query("receipts:get", {"sessionToken": other["token"], "chargeId": cid}), "NO_ENCONTRADO")
        assert attempt_count(t) == 1

    def test_attempts_get_never_exposes_private_data(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        attempt_id = t.mutation(
            "payments:cobrarAhora", {"sessionToken": a["landlord"]["token"], "chargeId": a["charge"]["_id"], "kind": "push"}
        )["attemptId"]
        patch(t, attempt_id, {"status": "failed", "failureCode": "SERVICE_UNAVAILABLE", "failureMessage": "raw pey text"})
        view = t.query("attempts:get", {"sessionToken": a["tenant"]["token"], "attemptId": attempt_id})
        allowed = {
            "_id", "amountCentavos", "chargeId", "chargeKind", "chargeLabel", "chargePeriod", "chargeStatus",
            "expiresAt", "failureCode", "kind", "qrString", "status", "tenantName", "unitLabel", "paidAt",
        }
        assert [k for k in view if k not in allowed] == []
        assert view["failureCode"] == "SERVICE_UNAVAILABLE"
        assert a["tenantPhone"] not in json.dumps(view)
        assert "raw pey text" not in json.dumps(view)


class TestRefusals:
    def test_ya_pagado_cuenta_no_valida_solicitud_pendiente(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        push = {"sessionToken": a["landlord"]["token"], "chargeId": a["charge"]["_id"], "kind": "push"}
        t.mutation("payments:cobrarAhora", push)
        expect_app_error(lambda: t.mutation("payments:cobrarAhora", push), "SOLICITUD_PENDIENTE")
        expect_app_error(lambda: t.mutation("payments:pagarPush", {"sessionToken": a["tenant"]["token"], "chargeId": a["charge"]["_id"]}), "SOLICITUD_PENDIENTE")

        b = with_tenant(t)
        patch(t, b["bankAccountId"], {"status": "ERROR"})
        for kind in ("push", "qr"):
            expect_app_error(
                lambda: t.mutation("payments:cobrarAhora", {"sessionToken": b["landlord"]["token"], "chargeId": b["charge"]["_id"], "kind": kind}),
                "CUENTA_NO_VALIDA",
            )
        patch(t, b["charge"]["_id"], {"status": "paid", "paidVia": "declared"})
        expect_app_error(lambda: t.mutation("payments:cobrarAhora", {"sessionToken": b["landlord"]["token"], "chargeId": b["charge"]["_id"], "kind": "qr"}), "YA_PAGADO")
        expect_app_error(lambda: t.mutation("payments:pagarPush", {"sessionToken": b["tenant"]["token"], "chargeId": b["charge"]["_id"]}), "YA_PAGADO")
        assert attempt_count(t) == 1

    def test_renta_terminada(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        t.mutation("leases:end", {"sessionToken": a["landlord"]["token"], "leaseId": a["leaseId"]})
        expect_app_error(lambda: t.mutation("payments:cobrarAhora", {"sessionToken": a["landlord"]["token"], "chargeId": a["charge"]["_id"], "kind": "push"}), "RENTA_TERMINADA")
        assert "attemptId" in t.mutation("payments:pagarPush", {"sessionToken": a["tenant"]["token"], "chargeId": a["charge"]["_id"]})

        b = with_tenant(t)
        patch(t, b["leaseId"], {"status": "ended", "endDate": "2026-11-10"})
        expect_app_error(lambda: t.mutation("payments:pagarPush", {"sessionToken": b["tenant"]["token"], "chargeId": b["charge"]["_id"]}), "RENTA_TERMINADA")

    def test_live_accounts_phone_and_amount_guards(self):
        t = make_backend(NOW)
        a = with_tenant(t)
        patch(t, a["bankAccountId"], {"mode": "live"})
        push = {"sessionToken": a["landlord"]["token"], "chargeId": a["charge"]["_id"], "kind": "push"}
        expect_app_error(lambda: t.mutation("payments:cobrarAhora", push), "CELULAR_NO_PERMITIDO")
        expect_app_error(lambda: t.mutation("payments:pagarPush", {"sessionToken": a["tenant"]["token"], "chargeId": a["charge"]["_id"]}), "CELULAR_NO_PERMITIDO")

        for amount in (2, 20_000):
            patch(t, a["charge"]["_id"], {"amountCentavos": amount})
            expect_app_error(lambda: t.mutation("payments:cobrarAhora", {**push, "kind": "qr"}), "MONTO_NO_PERMITIDO")
        assert attempt_count(t) == 0

        patch(t, a["bankAccountId"], {"mode": "fake"})
        assert "attemptId" in t.mutation("payments:cobrarAhora", push)


class TestLivePeyStubbed:
    @pytest.fixture
    def stub(self, monkeypatch):
        """Replaces the live client's transport; returns the recorded calls."""
        state = {"responses": {}, "calls": []}

        def transport(method, url, headers, body):
            from urllib.parse import urlparse

            key = f"{method} {urlparse(url).path}"
            state["calls"].append({"key": key, "body": json.loads(body) if body else None})
            for prefix, fn in state["responses"].items():
                if key.startswith(prefix):
                    return fn()
            return 500, json.dumps({"error": {"type": "INTERNAL_SERVER_ERROR", "message": "x"}})

        monkeypatch.setattr(pey_client_mod, "make_live_client", lambda key: LiveClient(key, transport))
        return state

    def live_setup(self, t):
        a = with_tenant(t)
        patch(t, a["bankAccountId"], {"mode": "live"})
        run_now(t)
        t.set_env({"PEY_MODE": "live", "PEY_API_KEY": "test-key-not-real"})
        t.run(lambda ctx: ctx.db.insert("allowed_phones", {"phone": a["tenantPhone"], "label": "Ana", "addedAt": NOW}))
        return a

    def test_clabe_rechecked_before_the_request(self, stub):
        t = make_backend(NOW)
        a = self.live_setup(t)
        stub["responses"]["GET /bank-account/"] = lambda: (
            200, json.dumps({"id": a["peyBankAccountId"], "codiStatus": "ERROR", "errorMessage": "x"})
        )
        attempt_id = t.mutation("payments:cobrarAhora", {"sessionToken": a["landlord"]["token"], "chargeId": a["charge"]["_id"], "kind": "push"})["attemptId"]
        run_now(t)
        attempt = row(t, attempt_id)
        assert attempt["status"] == "failed" and attempt["failureCode"] == "GUARD_ACCOUNT_NOT_ACTIVE"
        assert row(t, a["bankAccountId"])["status"] == "ERROR"
        assert [c["key"] for c in stub["calls"]] == [f"GET /bank-account/{a['peyBankAccountId']}"]
        assert row(t, a["charge"]["_id"])["status"] == "scheduled"

    def test_active_clabe_gets_the_guarded_request(self, stub):
        t = make_backend(NOW)
        a = self.live_setup(t)
        stub["responses"]["GET /bank-account/"] = lambda: (200, json.dumps({"id": a["peyBankAccountId"], "codiStatus": "ACTIVE"}))
        stub["responses"]["POST /codi/pn"] = lambda: (200, json.dumps({"transactionId": "01LIVETX", "codiId": "12345678901234567890"}))
        attempt_id = t.mutation("payments:cobrarAhora", {"sessionToken": a["landlord"]["token"], "chargeId": a["charge"]["_id"], "kind": "push"})["attemptId"]
        run_now(t)
        attempt = row(t, attempt_id)
        assert attempt["status"] == "pending" and attempt["mode"] == "live"
        assert attempt["peyTransactionId"] == "01LIVETX" and attempt["peyCodiId"] == "12345678901234567890"
        assert stub["calls"][1] == {
            "key": "POST /codi/pn",
            "body": {
                "amount": 0.01,
                "phoneNumber": a["tenantPhone"],
                "concept": "Renta nov 2026 Depto 3",
                "expiration": 600,
                "numRef": a["charge"]["numRef"],
                "bankAccountId": a["peyBankAccountId"],
                "metadata": {"chargeId": a["charge"]["_id"], "attemptId": attempt_id, "env": "dev"},
            },
        }

    def test_pey_503_fails_with_service_unavailable_and_is_not_retried(self, stub):
        t = make_backend(NOW)
        a = self.live_setup(t)
        stub["responses"]["GET /bank-account/"] = lambda: (200, json.dumps({"id": a["peyBankAccountId"], "codiStatus": "ACTIVE"}))
        stub["responses"]["POST /codi/qr"] = lambda: (503, json.dumps({"error": {"type": "MAINTENANCE", "message": "down", "requestId": "req_1"}}))
        attempt_id = t.mutation("payments:cobrarAhora", {"sessionToken": a["landlord"]["token"], "chargeId": a["charge"]["_id"], "kind": "qr"})["attemptId"]
        run_now(t)
        run_now(t)
        attempt = row(t, attempt_id)
        assert attempt["status"] == "failed" and attempt["failureCode"] == "SERVICE_UNAVAILABLE" and attempt["peyRequestId"] == "req_1"
        assert len([c for c in stub["calls"] if c["key"] == "POST /codi/qr"]) == 1
        assert stub["calls"][1]["body"]["expiration"] == 600
        assert stub["calls"][1]["body"]["concept"] == "Renta nov 2026 Depto 3"


class TestAuthMe:
    def test_fake_pey_flag(self):
        t = make_backend(NOW)
        user = sign_up(t)
        assert t.query("auth:me", {"sessionToken": user["token"]})["fakePey"] is True
        t.set_env({"PEY_MODE": "live"})
        assert t.query("auth:me", {"sessionToken": user["token"]})["fakePey"] is False
