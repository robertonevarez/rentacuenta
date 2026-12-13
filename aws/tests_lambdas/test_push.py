"""Port of convex/push.test.ts."""

import datetime as dt

import pytest

from helpers import charge_for_lease, landlord_with_lease, post_webhook, setup, sign_up
from rc.lib.apns import apns_payload, deliver_notification, is_dead_token
from rc.lib.notifications import notify_payment_received, pesos_short
from rc.lib.pey.fake import payment_payload
from rc.testing import expect_app_error

TOKEN_A = "a" * 64
TOKEN_B = "b" * 64
TOKEN_C = "c" * 64
START = "2026-11-12T18:00:00Z"


def at(iso: str) -> float:
    return dt.datetime.fromisoformat(iso.replace("Z", "+00:00")).timestamp() * 1000


def world(t, due_day=15, tenant_token=TOKEN_B, landlord_token=TOKEN_A):
    """Roberto collects Ana López's $8,500 rent; both have a device registered unless told otherwise."""
    a = landlord_with_lease(t, rent_centavos=850_000, due_day=due_day)
    tenant = sign_up(t, phone=a["tenantPhone"], name="Ana López")
    if landlord_token:
        t.mutation("push:register", {"sessionToken": a["landlord"]["token"], "token": landlord_token, "environment": "development"})
    if tenant_token:
        t.mutation("push:register", {"sessionToken": tenant["token"], "token": tenant_token, "environment": "development"})
    return {**a, "tenant": tenant, "charge": charge_for_lease(t, a["leaseId"])}


def notifications(t):
    return t.run(lambda ctx: ctx.db.query("notifications").collect())


def tokens(t):
    return t.run(lambda ctx: ctx.db.query("push_tokens").collect())


def deliver_all(t):
    t.finish_all_scheduled()


def paid(t, num_ref, amount_centavos):
    return payment_payload(
        {"kind": "push", "amountCentavos": amount_centavos, "numRef": num_ref, "concept": "Renta",
         "datePaidMs": t.clock.ms, "externalMetadata": {}}
    )


class TestDeviceTokens:
    def test_register_upserts_moves_a_reused_token_and_unregister_only_removes_your_own(self):
        t = setup(now_iso=START)
        ana = sign_up(t, name="Ana")
        luis = sign_up(t, name="Luis")
        t.mutation("push:register", {"sessionToken": ana["token"], "token": TOKEN_A.upper(), "environment": "development"})
        t.mutation("push:register", {"sessionToken": ana["token"], "token": TOKEN_A, "environment": "production"})
        rows = tokens(t)
        assert [[r["userId"], r["token"], r["environment"]] for r in rows] == [[ana["userId"], TOKEN_A, "production"]]

        t.mutation("push:register", {"sessionToken": luis["token"], "token": TOKEN_A, "environment": "development"})
        rows = tokens(t)
        assert [[r["userId"], r["environment"]] for r in rows] == [[luis["userId"], "development"]]

        t.mutation("push:unregister", {"sessionToken": ana["token"], "token": TOKEN_A})
        assert len(tokens(t)) == 1
        t.mutation("push:unregister", {"sessionToken": luis["token"], "token": TOKEN_A})
        assert len(tokens(t)) == 0

    def test_refuses_malformed_tokens_and_missing_sessions(self):
        t = setup(now_iso=START)
        ana = sign_up(t)
        expect_app_error(
            lambda: t.mutation("push:register", {"sessionToken": ana["token"], "token": "not-a-token", "environment": "development"}),
            "DATOS_INVALIDOS",
        )
        expect_app_error(
            lambda: t.mutation("push:register", {"sessionToken": "nope", "token": TOKEN_A, "environment": "development"}),
            "NO_AUTORIZADO",
        )


class TestPagoRecibido:
    def test_a_codi_payment_tells_the_landlord_once_with_name_amount_and_month(self):
        t = setup(now_iso=START)
        w = world(t)
        status, body = post_webhook(t, paid(t, w["charge"]["numRef"], 850_000))
        assert body == {"outcome": "matched"}
        post_webhook(t, paid(t, w["charge"]["numRef"], 850_000))
        rows = notifications(t)
        assert [[n["kind"], n["userId"], n.get("role"), n.get("chargeId"), n["title"], n["body"], n["status"]] for n in rows] == [
            ["payment_received", w["landlord"]["userId"], "landlord", w["charge"]["_id"], "Pago recibido",
             "Ana López pagó $8,500 de la renta de noviembre.", rows[0]["status"]],
        ]
        # Deviation: the webhook handler already drains zero-delay jobs, so the delivery may have run.
        assert rows[0]["status"] in ("queued", "fake")
        deliver_all(t)
        rows = notifications(t)
        assert rows[0]["status"] == "fake" and rows[0]["tokenCount"] == 1

    def test_each_charge_notifies_each_person_at_most_once(self):
        t = setup(now_iso=START)
        w = world(t)

        def twice(ctx):
            charge = ctx.db.get(w["charge"]["_id"])
            assert notify_payment_received(ctx, charge) is not None
            assert notify_payment_received(ctx, charge) is None

        t.run(twice)
        assert len(notifications(t)) == 1

    def test_an_extra_reads_by_its_name(self):
        t = setup(now_iso=START)
        w = world(t, tenant_token=None)
        charge_id = t.mutation(
            "charges:createExtra",
            {"sessionToken": w["landlord"]["token"], "leaseId": w["leaseId"], "category": "water",
             "amountCentavos": 35_000, "dueDate": "2026-11-20"},
        )
        extra = t.run(lambda ctx: ctx.db.get(charge_id))
        post_webhook(t, paid(t, extra["numRef"], 35_000))
        assert [n["body"] for n in notifications(t)] == ["Ana López pagó $350 de Agua."]

    def test_marking_a_charge_paid_without_codi_sends_nothing(self):
        t = setup(now_iso=START)
        w = world(t)
        t.mutation(
            "declared:declare",
            {"sessionToken": w["landlord"]["token"], "chargeId": w["charge"]["_id"], "paidDate": "2026-11-12", "method": "efectivo"},
        )
        deliver_all(t)
        assert notifications(t) == []

    def test_nobody_without_a_device_is_recorded(self):
        t = setup(now_iso=START)
        w = world(t, landlord_token=None)
        post_webhook(t, paid(t, w["charge"]["numRef"], 850_000))
        assert notifications(t) == []


class TestRentaPorVencer:
    def test_the_tenant_hears_the_day_before_once_for_rent_and_extras(self):
        t = setup(now_iso="2026-11-14T15:00:00Z")
        w = world(t, due_day=15)
        t.mutation(
            "charges:createExtra",
            {"sessionToken": w["landlord"]["token"], "leaseId": w["leaseId"], "category": "water",
             "amountCentavos": 35_000, "dueDate": "2026-11-15"},
        )
        first = t.mutation("jobs:dueTomorrowReminders", {})
        assert first["today"] == "2026-11-14" and first["candidates"] == 2 and first["queued"] == 2
        assert t.mutation("jobs:dueTomorrowReminders", {})["queued"] == 0
        due = [n for n in notifications(t) if n["kind"] == "due_tomorrow"]
        assert sorted([n["userId"], n["role"], n["title"], n["body"]] for n in due) == sorted(
            [
                [w["tenant"]["userId"], "tenant", "Cobro por vencer", "Tu cobro de Agua de $350 vence mañana."],
                [w["tenant"]["userId"], "tenant", "Renta por vencer", "Tu renta de $8,500 vence mañana."],
            ]
        )
        deliver_all(t)
        assert all(n["status"] == "fake" for n in notifications(t))

    def test_paid_charges_and_ended_leases_are_skipped(self):
        t = setup(now_iso="2026-11-14T15:00:00Z")
        paid_one = world(t, due_day=15)
        t.run(lambda ctx: ctx.db.patch(paid_one["charge"]["_id"], {"status": "paid"}))
        ended = world(t, due_day=15, landlord_token=TOKEN_C, tenant_token="d" * 64)
        t.run(lambda ctx: ctx.db.patch(ended["leaseId"], {"status": "ended", "endDate": "2026-11-13"}))
        res = t.mutation("jobs:dueTomorrowReminders", {})
        assert res["candidates"] == 2 and res["queued"] == 0


class TestRentaAtrasada:
    def test_the_day_it_turns_late_tenant_and_landlord_each_hear_once_delivered_at_0900(self):
        t = setup(now_iso=START)
        w = world(t, due_day=10)
        t.clock.set_iso("2026-11-14T06:01:00Z")
        assert t.mutation("jobs:midnight", {})["markedLate"] == 1
        t.mutation("jobs:midnight", {})
        rows = notifications(t)
        assert sorted([n["userId"], n["role"], n["title"], n["body"]] for n in rows) == sorted(
            [
                [w["tenant"]["userId"], "tenant", "Renta atrasada", "Tu renta de noviembre está atrasada. Puedes pagarla con CoDi® desde la app."],
                [w["landlord"]["userId"], "landlord", "Renta atrasada", "La renta de noviembre de Ana López está atrasada."],
            ]
        )
        assert all(n["deliverAt"] == at("2026-11-14T15:00:00Z") and n["status"] == "queued" for n in rows)
        deliver_all(t)
        assert [n["status"] for n in notifications(t)] == ["fake", "fake"]

    def test_a_charge_paid_before_0900_is_not_announced_as_late(self):
        t = setup(now_iso=START)
        w = world(t, due_day=10)
        t.clock.set_iso("2026-11-14T06:01:00Z")
        t.mutation("jobs:midnight", {})
        t.run(lambda ctx: ctx.db.patch(w["charge"]["_id"], {"status": "paid", "paidVia": "declared"}))
        deliver_all(t)
        assert [[n["status"], n.get("detail")] for n in notifications(t)] == [
            ["skipped", "already_paid"],
            ["skipped", "already_paid"],
        ]

    def test_an_ended_lease_is_never_marked_late_so_nobody_hears_about_it(self):
        t = setup(now_iso=START)
        w = world(t, due_day=10)
        t.run(lambda ctx: ctx.db.patch(w["leaseId"], {"status": "ended"}))
        t.clock.set_iso("2026-11-14T06:01:00Z")
        t.mutation("jobs:midnight", {})
        assert notifications(t) == []


class TestNuevoCobro:
    def test_the_tenant_hears_who_added_what_and_for_how_much(self):
        t = setup(now_iso=START)
        w = world(t)
        charge_id = t.mutation(
            "charges:createExtra",
            {"sessionToken": w["landlord"]["token"], "leaseId": w["leaseId"], "category": "water",
             "amountCentavos": 35_000, "dueDate": "2026-11-20"},
        )
        assert [[n["kind"], n["userId"], n["chargeId"], n["title"], n["body"]] for n in notifications(t)] == [
            ["new_charge", w["tenant"]["userId"], charge_id, "Nuevo cobro", "Roberto te agregó un cobro de Agua por $350."],
        ]

    def test_a_deleted_extra_is_not_delivered(self):
        t = setup(now_iso=START)
        w = world(t)
        charge_id = t.mutation(
            "charges:createExtra",
            {"sessionToken": w["landlord"]["token"], "leaseId": w["leaseId"], "category": "gas",
             "amountCentavos": 35_000, "dueDate": "2026-11-20"},
        )
        t.mutation("charges:deleteExtra", {"sessionToken": w["landlord"]["token"], "chargeId": charge_id})
        deliver_all(t)
        assert [[n["status"], n.get("detail")] for n in notifications(t)] == [["skipped", "charge_gone"]]


class TestDelivery:
    def queued(self, t):
        ana = sign_up(t, name="Ana")

        def seed(ctx):
            for token, environment in [(TOKEN_A, "development"), (TOKEN_B, "development"), (TOKEN_C, "development"), ("d" * 64, "production")]:
                ctx.db.insert("push_tokens", {"userId": ana["userId"], "token": token, "environment": environment, "createdAt": 0, "updatedAt": 0})
            return ctx.db.insert(
                "notifications",
                {"kind": "test", "userId": ana["userId"], "title": "Hola", "body": "Prueba", "status": "queued", "createdAt": ctx.now()},
            )

        return t.run(seed)

    def test_sends_to_the_environments_tokens_and_forgets_the_ones_apns_reports_dead(self):
        import json

        t = setup(now_iso=START)
        notification_id = self.queued(t)
        seen = []

        def sender(lst, payload):
            seen.append(list(lst))
            assert json.loads(payload) == {"aps": {"alert": {"title": "Hola", "body": "Prueba"}, "sound": "default"}, "kind": "test"}
            return [
                {"token": TOKEN_A, "status": 410, "reason": "Unregistered"},
                {"token": TOKEN_B, "status": 400, "reason": "BadDeviceToken"},
                {"token": TOKEN_C, "status": 200},
            ]

        deliver = lambda: t.run(lambda ctx: deliver_notification(ctx, notification_id, sender, "development"))
        assert deliver() == "sent"
        assert seen == [[TOKEN_A, TOKEN_B, TOKEN_C]]
        assert sorted(r["token"] for r in tokens(t)) == [TOKEN_C, "d" * 64]
        row = t.run(lambda ctx: ctx.db.get(notification_id))
        assert row["status"] == "sent" and row["tokenCount"] == 3 and row["sentCount"] == 1
        # Delivered once: a second run finds nothing queued.
        assert deliver() == "missing"

    def test_a_failed_send_keeps_the_tokens_apns_did_not_reject_for_good(self):
        t = setup(now_iso=START)
        notification_id = self.queued(t)
        sender = lambda lst, payload: [{"token": tk, "status": 429, "reason": "TooManyRequests"} for tk in lst]
        assert t.run(lambda ctx: deliver_notification(ctx, notification_id, sender, "development")) == "failed"
        assert len(tokens(t)) == 4
        assert "429 TooManyRequests" in t.run(lambda ctx: ctx.db.get(notification_id))["detail"]

    def test_without_apns_settings_the_action_records_a_fake_delivery(self):
        t = setup(now_iso=START)
        notification_id = self.queued(t)
        assert t.action("push:deliver", {"notificationId": notification_id}) == "fake"
        row = t.run(lambda ctx: ctx.db.get(notification_id))
        assert row["status"] == "fake" and row["tokenCount"] == 3

    def test_the_action_uses_the_injectable_sender(self, monkeypatch):
        import rc.functions.push as push

        t = setup(now_iso=START)
        notification_id = self.queued(t)
        monkeypatch.setattr(push, "make_apns_sender", lambda: (lambda lst, payload: [{"token": tk, "status": 200} for tk in lst]))
        assert t.action("push:deliver", {"notificationId": notification_id}) == "sent"

    def test_dead_token_rules_and_payload_shape(self):
        import json

        assert is_dead_token({"token": "x", "status": 410}) is True
        assert is_dead_token({"token": "x", "status": 400, "reason": "Unregistered"}) is True
        assert is_dead_token({"token": "x", "status": 400, "reason": "BadDeviceToken"}) is True
        assert is_dead_token({"token": "x", "status": 400, "reason": "BadTopic"}) is False
        assert is_dead_token({"token": "x", "status": 500}) is False
        assert json.loads(apns_payload({"title": "T", "body": "B", "kind": "late", "chargeId": "c1", "role": "tenant"})) == {
            "aps": {"alert": {"title": "T", "body": "B"}, "sound": "default"},
            "kind": "late",
            "chargeId": "c1",
            "role": "tenant",
        }
        assert [pesos_short(850_000), pesos_short(35_050), pesos_short(1), pesos_short(123_456_700)] == [
            "$8,500", "$350.50", "$0.01", "$1,234,567",
        ]


class TestSendTest:
    def test_queues_a_test_push_on_dev_and_is_refused_on_prod(self):
        t = setup(now_iso=START)
        ana = sign_up(t, name="Ana")
        assert t.mutation("push:sendTest", {"phone": ana["phone"]}) == {"notificationId": None, "reason": "no_tokens"}
        t.mutation("push:register", {"sessionToken": ana["token"], "token": TOKEN_A, "environment": "development"})
        result = t.mutation("push:sendTest", {"userId": ana["userId"]})
        assert result["notificationId"] is not None
        deliver_all(t)
        recent = t.query("push:recent", {"userId": ana["userId"]})
        assert len(recent["devices"]) == 1
        d = recent["devices"][0]
        assert d["environment"] == "development" and isinstance(d["updatedAt"], (int, float)) and d["tokenEnd"] == "aaaaaa"
        n = recent["notifications"][0]
        assert n["kind"] == "test" and n["status"] == "fake" and n["title"] == "Avisos activados"
        t.set_env({"APP_ENV": "prod"})
        with pytest.raises(RuntimeError, match="dev deployment"):
            t.mutation("push:sendTest", {"userId": ana["userId"]})
