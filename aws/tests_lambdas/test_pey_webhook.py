"""Port of convex/pey/webhook.test.ts, plus idempotency tests for duplicate and concurrent delivery
(DynamoDB has no transactions; see rc/functions/pey/webhook.py)."""

import base64
import json
import threading

from helpers import charge_for_lease, landlord_with_lease, post_webhook
from pay_helpers import all_rows, make_backend, patch, row, utc_ms
from rc.lib.pey.fake import payment_payload
from rc.lib.pey.signature import sign_webhook, signed_webhook_headers
from rc.testing import DEFAULT_ENV

NOW = utc_ms(2026, 11, 15, 18)
SECRET = DEFAULT_ENV["PEY_WEBHOOK_SECRET"]


def pending_attempt(t, charge_id, kind, **ids):
    def go(ctx):
        charge = ctx.db.get(charge_id)
        ctx.db.patch(charge_id, {"status": "sent"})
        return ctx.db.insert(
            "payment_attempts",
            {
                "chargeId": charge_id,
                "kind": kind,
                "initiatedBy": "landlord",
                "amountCentavos": charge["amountCentavos"],
                "numRef": charge["numRef"],
                "status": "pending",
                "expirationSeconds": 600,
                "expiresAt": ctx.now() + 600_000,
                "mode": "fake",
                "createdAt": ctx.now(),
                "sentAt": ctx.now(),
                **ids,
            },
        )

    return t.run(go)


def payment(t, num_ref, **overrides):
    base = {
        "kind": "push",
        "amountCentavos": 1,
        "concept": "Renta",
        "datePaidMs": t.clock.ms,
        "externalMetadata": {},
        "numRef": num_ref,
    }
    return payment_payload({**base, **overrides})


def counts(t):
    return {"events": len(all_rows(t, "webhook_events")), "payments": len(all_rows(t, "payments"))}


class TestSignatureVerification:
    def test_known_answer_signature(self):
        # Standard Webhooks reference algorithm: v1,base64(HMAC-SHA256(key, "id.ts.body")).
        import hashlib
        import hmac

        body = json.dumps({"type": "x", "n": 1})
        ts = NOW // 1000
        key = base64.b64decode(SECRET[len("whsec_"):])
        expected = "v1," + base64.b64encode(hmac.new(key, f"msg_1.{ts}.{body}".encode(), hashlib.sha256).digest()).decode()
        assert sign_webhook(SECRET, "msg_1", ts, body) == expected

    def test_rejects_unsigned_tampered_wrong_key_and_stale_without_storing(self):
        t = make_backend(NOW)
        body = json.dumps({"type": "bank.account.updated"})
        status, _ = t.fetch_webhook({}, body)
        assert status == 400

        other = "whsec_" + base64.b64encode(b"another-secret-another-secret-12").decode()
        assert post_webhook(t, {"type": "x"}, secret=other)[0] == 401
        assert post_webhook(t, {"type": "x"}, now_ms=NOW - 301_000)[0] == 401
        assert post_webhook(t, {"type": "x"}, now_ms=NOW + 301_000)[0] == 401

        ts = NOW // 1000
        sig = sign_webhook(SECRET, "msg_t", ts, body)
        status, _ = t.fetch_webhook(
            {"webhook-id": "msg_t", "webhook-timestamp": str(ts), "webhook-signature": sig}, body.replace("bank", "bonk")
        )
        assert status == 401
        assert counts(t) == {"events": 0, "payments": 0}

    def test_accepts_valid_event_and_unknown_types(self):
        t = make_backend(NOW)
        status, body = post_webhook(t, {"type": "something.new"}, webhook_id="msg_ok")
        assert status == 200 and body == {"outcome": "ignored"}
        assert counts(t)["events"] == 1

    def test_handler_edges(self):
        from rc.handlers import webhook

        t = make_backend(NOW)
        body = json.dumps({"type": "something.new"})
        headers = signed_webhook_headers(SECRET, "msg_h", body, NOW)
        # headers are case-insensitive, and the body may arrive base64 encoded
        upper = {k.upper(): v for k, v in headers.items()}
        resp = webhook.handler(
            {"headers": upper, "body": base64.b64encode(body.encode()).decode(), "isBase64Encoded": True}, None
        )
        assert resp["statusCode"] == 200 and json.loads(resp["body"]) == {"outcome": "ignored"}
        # invalid JSON with a valid signature
        bad = "{nope"
        h2 = signed_webhook_headers(SECRET, "msg_j", bad, NOW)
        assert webhook.handle(bad, h2) == (400, {"error": "invalid_json"})
        # no secret configured
        t.set_env({"PEY_WEBHOOK_SECRET": None})
        assert webhook.handle(body, headers) == (500, {"error": "not_configured"})
        t.set_env({"PEY_WEBHOOK_SECRET": SECRET})

    def test_simulated_flag_follows_the_fake_prefix(self):
        t = make_backend(NOW)
        post_webhook(t, {"type": "x"}, webhook_id="msg_fake_ABC")
        post_webhook(t, {"type": "x"}, webhook_id="msg_real_ABC")
        sims = {e["webhookId"]: e["simulated"] for e in all_rows(t, "webhook_events")}
        assert sims == {"msg_fake_ABC": True, "msg_real_ABC": False}


class TestBankAccountWebhook:
    def test_activates_a_pending_account(self):
        t = make_backend(NOW)
        a = landlord_with_lease(t)
        patch(t, a["bankAccountId"], {"status": "PENDING"})
        status, body = post_webhook(
            t, {"type": "bank.account.updated", "bankAccountId": a["peyBankAccountId"], "codiStatus": "ACTIVE"}
        )
        assert body == {"outcome": "bank_account_updated"}
        account = row(t, a["bankAccountId"])
        assert account["status"] == "ACTIVE" and account.get("activatedAt") is not None

    def test_error_is_terminal(self):
        t = make_backend(NOW)
        a = landlord_with_lease(t)

        def update(status):
            return post_webhook(t, {"type": "bank.account.updated", "bankAccountId": a["peyBankAccountId"], "codiStatus": status})

        update("ERROR")
        assert row(t, a["bankAccountId"])["status"] == "ERROR"
        update("ACTIVE")
        assert row(t, a["bankAccountId"])["status"] == "ERROR"


class TestPaymentWebhooks:
    def test_push_matched_by_transaction_id(self):
        t = make_backend(NOW)
        a = landlord_with_lease(t)
        charge = charge_for_lease(t, a["leaseId"])
        attempt_id = pending_attempt(t, charge["_id"], "push", peyTransactionId="fake_TX1")
        status, body = post_webhook(
            t, payment(t, charge["numRef"], peyTransactionId="fake_TX1", bankAccountId=a["peyBankAccountId"])
        )
        assert body == {"outcome": "matched"}
        after, attempt, payments = row(t, charge["_id"]), row(t, attempt_id), all_rows(t, "payments")
        assert after["status"] == "paid" and after["paidVia"] == "codi"
        assert after["paidDate"] == "2026-11-15" and after["daysLate"] == 0
        assert attempt["status"] == "paid"
        assert len(payments) == 1
        assert payments[0]["matchedBy"] == "pey_id" and payments[0]["isDuplicate"] is False and payments[0]["amountCentavos"] == 1
        assert after["paidPaymentId"] == payments[0]["_id"]

    def test_same_webhook_id_and_same_transaction_twice_processed_once(self):
        t = make_backend(NOW)
        a = landlord_with_lease(t)
        charge = charge_for_lease(t, a["leaseId"])
        pending_attempt(t, charge["_id"], "push", peyTransactionId="fake_TX2")
        body = payment(t, charge["numRef"], peyTransactionId="fake_TX2")
        assert post_webhook(t, body, webhook_id="msg_same")[1] == {"outcome": "matched"}
        assert post_webhook(t, body, webhook_id="msg_same")[1] == {"outcome": "duplicate_event"}
        assert post_webhook(t, body, webhook_id="msg_retry")[1] == {"outcome": "duplicate_event"}
        assert counts(t) == {"events": 2, "payments": 1}

    def test_qr_matched_by_code_qr_id_and_second_payment_is_hidden_duplicate(self):
        t = make_backend(NOW)
        a = landlord_with_lease(t)
        charge = charge_for_lease(t, a["leaseId"])
        pending_attempt(t, charge["_id"], "qr", peyQrId="abcdef1234")
        first = post_webhook(t, payment(t, charge["numRef"], kind="qr", peyQrId="abcdef1234"))
        assert first[1] == {"outcome": "matched"}
        paid_at = row(t, charge["_id"])["paidAt"]
        t.clock.set(NOW + 60_000)
        second = post_webhook(t, payment(t, charge["numRef"], kind="qr", peyQrId="abcdef1234"))
        assert second[1] == {"outcome": "duplicate_payment"}
        payments = all_rows(t, "payments")
        assert [p["isDuplicate"] for p in payments] == [False, True]
        assert row(t, charge["_id"])["paidAt"] == paid_at

    def test_num_ref_fallback_checked_against_the_bank_account(self):
        t = make_backend(NOW)
        a = landlord_with_lease(t)
        charge = charge_for_lease(t, a["leaseId"])
        wrong = post_webhook(t, payment(t, charge["numRef"], peyTransactionId="fake_TX3", bankAccountId="fake_OTHER"))
        assert wrong[1] == {"outcome": "unmatched"}
        ok = post_webhook(t, payment(t, charge["numRef"], peyTransactionId="fake_TX4", bankAccountId=a["peyBankAccountId"]))
        assert ok[1] == {"outcome": "matched"}
        assert [p["matchedBy"] for p in all_rows(t, "payments")] == ["none", "num_ref"]
        assert row(t, charge["_id"])["status"] == "paid"

    def test_underpayment_recorded_without_paying_and_other_env_skipped(self):
        t = make_backend(NOW)
        a = landlord_with_lease(t, rent_centavos=500)
        charge = charge_for_lease(t, a["leaseId"])
        under = post_webhook(t, payment(t, charge["numRef"], amountCentavos=499))
        assert under[1] == {"outcome": "matched"}
        assert row(t, charge["_id"])["status"] == "scheduled"
        other = post_webhook(t, payment(t, charge["numRef"], amountCentavos=500, externalMetadata={"env": "prod"}))
        assert other[1] == {"outcome": "other_env"}
        payments = all_rows(t, "payments")
        assert len(payments) == 1 and payments[0]["amountMismatch"] is True

    def test_underpayment_leaves_attempt_pending(self):
        t = make_backend(NOW)
        a = landlord_with_lease(t, rent_centavos=500)
        charge = charge_for_lease(t, a["leaseId"])
        attempt_id = pending_attempt(t, charge["_id"], "push", peyTransactionId="fake_TXU")
        res = post_webhook(t, payment(t, charge["numRef"], peyTransactionId="fake_TXU", amountCentavos=499))
        assert res[1] == {"outcome": "matched"}
        assert row(t, charge["_id"])["status"] == "sent"
        assert row(t, attempt_id)["status"] == "pending"
        assert [[p["amountMismatch"], p["attemptId"]] for p in all_rows(t, "payments")] == [[True, attempt_id]]

    def test_missing_non_numeric_or_zero_amount_is_an_error_and_pays_nothing(self):
        t = make_backend(NOW)
        a = landlord_with_lease(t)
        charge = charge_for_lease(t, a["leaseId"])
        attempt_id = pending_attempt(t, charge["_id"], "push", peyTransactionId="fake_TXN")
        for amount in ("<undefined>", "abc", 0, -1):
            body = payment(t, charge["numRef"], peyTransactionId="fake_TXN")
            if amount == "<undefined>":
                del body["amount"]  # JSON.stringify drops undefined
            else:
                body["amount"] = amount
            assert post_webhook(t, body)[1] == {"outcome": "error"}
        assert [row(t, charge["_id"])["status"], row(t, attempt_id)["status"]] == ["sent", "pending"]
        assert counts(t) == {"events": 4, "payments": 0}

    def test_payment_after_grace_records_days_late(self):
        t = make_backend(NOW)
        a = landlord_with_lease(t, due_day=10)
        charge = charge_for_lease(t, a["leaseId"])
        patch(t, charge["_id"], {"status": "late"})
        post_webhook(t, payment(t, charge["numRef"]))
        after = row(t, charge["_id"])
        assert after["status"] == "paid" and after["daysLate"] == 5


class TestIdempotency:
    """No transactions: duplicates and races must never pay twice or insert two payments."""

    def setup_paid_charge(self, rent=1):
        t = make_backend(NOW)
        a = landlord_with_lease(t, rent_centavos=rent)
        charge = charge_for_lease(t, a["leaseId"])
        pending_attempt(t, charge["_id"], "push", peyTransactionId="fake_TXC")
        return t, a, charge

    def test_concurrent_deliveries_of_the_same_webhook_id(self):
        t, a, charge = self.setup_paid_charge()
        body = payment(t, charge["numRef"], peyTransactionId="fake_TXC")
        results, barrier = [], threading.Barrier(8)

        def go():
            barrier.wait()
            results.append(post_webhook(t, body, webhook_id="msg_conc")[1]["outcome"])

        threads = [threading.Thread(target=go) for _ in range(8)]
        [x.start() for x in threads]
        [x.join() for x in threads]
        assert results.count("matched") == 1 and set(results) <= {"matched", "duplicate_event"}
        assert len(all_rows(t, "payments")) == 1
        assert row(t, charge["_id"])["status"] == "paid"

    def test_concurrent_deliveries_of_the_same_transaction_under_different_ids(self):
        t, a, charge = self.setup_paid_charge()
        body = payment(t, charge["numRef"], peyTransactionId="fake_TXC")
        results, barrier = [], threading.Barrier(8)

        def go(i):
            barrier.wait()
            results.append(post_webhook(t, body, webhook_id=f"msg_c{i}")[1]["outcome"])

        threads = [threading.Thread(target=go, args=(i,)) for i in range(8)]
        [x.start() for x in threads]
        [x.join() for x in threads]
        assert results.count("matched") == 1 and set(results) <= {"matched", "duplicate_event"}
        payments = all_rows(t, "payments")
        assert len(payments) == 1 and payments[0]["isDuplicate"] is False

    def test_concurrent_different_transactions_for_one_charge_pay_it_once(self):
        t, a, charge = self.setup_paid_charge()
        results, barrier = [], threading.Barrier(6)

        def go(i):
            barrier.wait()
            body = payment(t, charge["numRef"], peyTransactionId=f"fake_TX_race{i}")
            results.append(post_webhook(t, body, webhook_id=f"msg_r{i}")[1]["outcome"])

        threads = [threading.Thread(target=go, args=(i,)) for i in range(6)]
        [x.start() for x in threads]
        [x.join() for x in threads]
        assert results.count("matched") == 1 and results.count("duplicate_payment") == 5
        payments = all_rows(t, "payments")
        assert len(payments) == 6 and len([p for p in payments if not p["isDuplicate"]]) == 1
        winner = [p for p in payments if not p["isDuplicate"]][0]
        assert row(t, charge["_id"])["paidPaymentId"] == winner["_id"]

    def test_webhook_claimed_but_in_flight_is_not_processed_again(self):
        t, a, charge = self.setup_paid_charge()
        assert t.run(lambda ctx: ctx.db.claim("webhook:msg_inflight"))
        body = payment(t, charge["numRef"], peyTransactionId="fake_TXC")
        assert post_webhook(t, body, webhook_id="msg_inflight")[1] == {"outcome": "duplicate_event"}
        assert counts(t) == {"events": 0, "payments": 0}
        assert row(t, charge["_id"])["status"] == "sent"

    def test_transaction_claimed_by_another_delivery_inserts_nothing(self):
        t, a, charge = self.setup_paid_charge()
        assert t.run(lambda ctx: ctx.db.claim("payment:fake_TXC"))
        body = payment(t, charge["numRef"], peyTransactionId="fake_TXC")
        assert post_webhook(t, body)[1] == {"outcome": "duplicate_event"}
        assert len(all_rows(t, "payments")) == 0
        assert row(t, charge["_id"])["status"] == "sent"

    def test_charge_already_being_paid_by_another_transaction_is_a_duplicate_payment(self):
        t, a, charge = self.setup_paid_charge()
        assert t.run(lambda ctx: ctx.db.claim(f"charge-paid:{charge['_id']}"))
        body = payment(t, charge["numRef"], peyTransactionId="fake_TXC")
        assert post_webhook(t, body)[1] == {"outcome": "duplicate_payment"}
        payments = all_rows(t, "payments")
        assert len(payments) == 1 and payments[0]["isDuplicate"] is True
        assert row(t, charge["_id"]).get("paidPaymentId") is None

    def test_underpayment_does_not_consume_the_charge_claim(self):
        t, a, charge = self.setup_paid_charge(rent=500)
        post_webhook(t, payment(t, charge["numRef"], peyTransactionId="fake_TXC", amountCentavos=499))
        assert row(t, charge["_id"])["status"] == "sent"
        res = post_webhook(t, payment(t, charge["numRef"], peyTransactionId="fake_TXD", amountCentavos=500))
        assert res[1] == {"outcome": "matched"} and row(t, charge["_id"])["status"] == "paid"

    def test_processing_failure_returns_500_and_leaves_an_audit_event(self, monkeypatch):
        from rc.functions.pey import webhook as wh

        t, a, charge = self.setup_paid_charge()

        def boom(*args, **kwargs):
            raise RuntimeError("db down")

        monkeypatch.setattr(wh, "notify_payment_received", boom)
        status, body = post_webhook(t, payment(t, charge["numRef"], peyTransactionId="fake_TXC"), webhook_id="msg_boom")
        assert (status, body) == (500, {"error": "processing_failed"})
        events = all_rows(t, "webhook_events")
        # the failure happened after the event was recorded: exactly one trace, never two
        assert [e["webhookId"] for e in events] == ["msg_boom"]


class TestDeliverWebhook:
    def test_refused_outside_fake_mode(self):
        import pytest

        t = make_backend(NOW)
        t.set_env({"PEY_MODE": "live"})
        with pytest.raises(RuntimeError):
            t.run(lambda ctx: ctx.run_action("pey/fake:deliverWebhook", {"body": json.dumps({"type": "x"})}))
        assert all_rows(t, "webhook_events") == []

    def test_delivers_a_signed_simulated_webhook_in_process(self):
        t = make_backend(NOW)
        out = t.run(lambda ctx: ctx.run_action("pey/fake:deliverWebhook", {"body": json.dumps({"type": "x"})}))
        assert out["status"] == 200 and out["webhookId"].startswith("msg_fake_")
        events = all_rows(t, "webhook_events")
        assert len(events) == 1 and events[0]["simulated"] is True and events[0]["outcome"] == "ignored"
