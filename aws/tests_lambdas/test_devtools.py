"""Port of convex/devtools.test.ts."""

from helpers import charge_for_lease, landlord_with_lease, setup
from rc.runtime import REGISTRY, load_functions
from rc.testing import expect_app_error
import pytest

NOW_ISO = "2026-11-15T18:00:00Z"


class TestFakePeyEndToEnd:
    def test_simulate_payment_sends_a_signed_webhook_that_marks_the_charge_paid(self):
        t = setup(now_iso=NOW_ISO)
        a = landlord_with_lease(t)
        charge = charge_for_lease(t, a["leaseId"])

        def prepare(ctx):
            ctx.db.patch(charge["_id"], {"status": "sent"})
            return ctx.db.insert(
                "payment_attempts",
                {
                    "chargeId": charge["_id"],
                    "kind": "push",
                    "initiatedBy": "landlord",
                    "amountCentavos": 1,
                    "numRef": charge["numRef"],
                    "status": "pending",
                    "peyTransactionId": "fake_01TESTTRANSACTION0000000000",
                    "expirationSeconds": 600,
                    "expiresAt": ctx.now() + 600_000,
                    "mode": "fake",
                    "createdAt": ctx.now(),
                },
            )

        attempt_id = t.run(prepare)
        t.mutation("devtools:simulatePayment", {"sessionToken": a["landlord"]["token"], "attemptId": attempt_id})
        t.finish_all_scheduled()
        after = t.run(lambda ctx: ctx.db.get(charge["_id"]))
        events = t.run(lambda ctx: ctx.db.query("webhook_events").collect())
        assert after["status"] == "paid" and after["paidVia"] == "codi"
        assert events[0]["outcome"] == "matched" and events[0]["simulated"] is True
        rows = t.query("charges:listForLandlord", {"sessionToken": a["landlord"]["token"]})["rows"]
        assert rows[0]["badge"] == "Pagado"

    def test_simulated_payments_and_webhooks_are_refused_in_live_mode(self):
        t = setup(now_iso=NOW_ISO)
        a = landlord_with_lease(t)
        charge = charge_for_lease(t, a["leaseId"])
        attempt_id = t.run(
            lambda ctx: ctx.db.insert(
                "payment_attempts",
                {
                    "chargeId": charge["_id"],
                    "kind": "qr",
                    "initiatedBy": "landlord",
                    "amountCentavos": 1,
                    "numRef": charge["numRef"],
                    "status": "pending",
                    "expirationSeconds": 600,
                    "mode": "fake",
                    "createdAt": ctx.now(),
                },
            )
        )
        t.set_env({"PEY_MODE": "live"})
        expect_app_error(
            lambda: t.mutation("devtools:simulatePayment", {"sessionToken": a["landlord"]["token"], "attemptId": attempt_id}),
            "SOLO_MODO_FAKE",
        )
        with pytest.raises(Exception, match="fake mode"):
            t.action("pey/fake:deliverWebhook", {"body": "{}"})

    def test_allow_list_is_internal_only_and_starts_empty(self):
        t = setup(now_iso=NOW_ISO)
        assert t.query("allowList:list", {}) == []
        t.mutation("allowList:add", {"phone": "5512345678", "label": "iPhone Roberto"})
        t.mutation("allowList:add", {"phone": "5512345678", "label": "iPhone Roberto"})
        assert len(t.query("allowList:list", {})) == 1
        assert t.mutation("allowList:remove", {"phone": "5512345678"}) == 1
        load_functions()
        for name in ("allowList:add", "allowList:remove", "allowList:list"):
            assert not REGISTRY[name].public

    def test_crypto_runtime_check_runs_pbkdf2_and_random_inside_a_mutation(self):
        t = setup(now_iso=NOW_ISO)
        a = t.mutation("diagnostics:cryptoCheck", {})
        b = t.mutation("diagnostics:cryptoCheck", {})
        assert a["derivedBytes"] == 32
        assert a["saltHex"] != b["saltHex"]
