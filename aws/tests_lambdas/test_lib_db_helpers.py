"""Lib helpers that touch ctx.db, scheduler and clock, run through TestBackend."""

import pytest

from rc import env
from rc.lib.app_state import get_state, set_state, stored_today
from rc.lib.auth import SESSION_TTL_MS, assert_owned, renew_session_for, require_user, require_user_for_write
from rc.lib.charges import (
    ensure_charge, extra_label_for, is_charge_editable, is_rent, lease_covers_period, lease_start_date_for,
    next_num_ref, receipt_concept_for, remove_charges_after_end, rent_charge_for, sync_current_charge,
)
from rc.lib.crypto import sha256_hex
from rc.lib.errors import AppError
from rc.lib.leases import create_tenant_link, lease_allows_payment, usable_account, validate_terms
from rc.lib.links import revoke_lease_links, share_link_status
from rc.lib.notifications import (
    late_copy, notify_due_tomorrow, notify_late, notify_new_charge, notify_payment_received, payment_received_copy,
    pesos_short, queue_notification,
)
from rc.lib.payments import (
    allow_list_phones, assert_can_see_charge, charge_context, concept_for, concept_for_charge, is_open_attempt,
    latest_attempt_of, month_name, open_attempt, period_label, request_payment,
)
from rc.lib.pey.guards import MAX_AMOUNT_CENTAVOS
from rc.testing import TestBackend

DAY = 86_400_000


@pytest.fixture(autouse=True)
def stub_scheduled_functions(monkeypatch):
    """The scheduler refuses unknown names; stand in for functions other modules provide."""
    from rc import runtime

    for name in ("push:deliver", "pey/actions:sendPush", "pey/actions:createQr"):
        if name not in runtime.REGISTRY:
            monkeypatch.setitem(runtime.REGISTRY, name, runtime.Function(name, "internal_action", lambda ctx, args: None, None))


def code_of(fn):
    with pytest.raises(AppError) as e:
        fn()
    return e.value.code


def seed(ctx, **lease_over):
    landlord = ctx.db.insert("users", {"phone": "5511110001", "name": "Carlos"})
    tuser = ctx.db.insert("users", {"phone": "5522220002", "name": "Ana"})
    account = ctx.db.insert("bank_accounts", {"landlordId": landlord, "status": "ACTIVE", "mode": "fake",
                                              "clabe": "012180001234567899", "isPeyTestAccount": False})
    tenant = ctx.db.insert("tenants", {"landlordId": landlord, "name": "Ana López", "phone": "5522220002", "userId": tuser})
    lease = {"landlordId": landlord, "tenantId": tenant, "bankAccountId": account, "status": "active",
             "startDate": "2026-01-01", "dueDay": 5, "rentCentavos": 1_250_000, **lease_over}
    lease["_id"] = ctx.db.insert("leases", lease)
    return {"landlord": landlord, "tuser": tuser, "account": account, "tenant": tenant, "lease": ctx.db.get(lease["_id"])}


def test_sessions_and_sliding_expiry():
    t = TestBackend()
    now = t.clock.ms

    def setup(ctx):
        uid = ctx.db.insert("users", {"phone": "1", "name": "U"})
        ctx.db.insert("sessions", {"userId": uid, "tokenHash": sha256_hex("tok"), "createdAt": now, "lastUsedAt": now,
                                   "expiresAt": now + SESSION_TTL_MS})
        return uid

    uid = t.run(setup)
    assert t.run(lambda c: require_user(c, "tok"))["_id"] == uid
    assert code_of(lambda: t.run(lambda c: require_user(c, "nope"))) == "NO_AUTORIZADO"
    assert code_of(lambda: t.run(lambda c: require_user(c, ""))) == "NO_AUTORIZADO"
    t.clock.advance(DAY - 1)
    t.run(lambda c: require_user_for_write(c, "tok"))
    session = t.run(lambda c: c.db.query("sessions").first())
    assert session["lastUsedAt"] == now  # within a day: no write
    t.clock.advance(2)
    expires = t.run(lambda c: renew_session_for(c, "tok"))
    session = t.run(lambda c: c.db.query("sessions").first())
    assert session["lastUsedAt"] == t.clock.ms and expires == t.clock.ms + SESSION_TTL_MS
    t.clock.advance(SESSION_TTL_MS + 1)
    assert code_of(lambda: t.run(lambda c: require_user(c, "tok"))) == "NO_AUTORIZADO"


def test_assert_owned():
    assert assert_owned({"landlordId": "u"}, {"_id": "u"}) == {"landlordId": "u"}
    assert code_of(lambda: assert_owned({"landlordId": "x"}, {"_id": "u"})) == "NO_ENCONTRADO"
    assert code_of(lambda: assert_owned(None, {"_id": "u"})) == "NO_ENCONTRADO"


def test_app_state():
    t = TestBackend(now_iso="2026-11-20T03:00:00Z")
    assert t.run(lambda c: get_state(c, "k")) is None
    t.run(lambda c: set_state(c, "k", "1"))
    t.run(lambda c: set_state(c, "k", "2"))
    assert t.run(lambda c: get_state(c, "k")) == "2"
    assert len(t.run(lambda c: c.db.query("app_state").collect())) == 1
    assert t.run(stored_today) == "2026-11-19"
    t.run(lambda c: set_state(c, "today", "2026-11-20"))
    assert t.run(stored_today) == "2026-11-20"


def test_charge_helpers():
    assert is_rent({}) and is_rent({"kind": "rent"}) and not is_rent({"kind": "extra"})
    assert extra_label_for("water", None) == "Agua"
    assert extra_label_for("other", "  Cochera   extra ") == "Cochera extra"
    assert extra_label_for("other", "  ") is None and extra_label_for("other", "x" * 25) is None
    assert receipt_concept_for({"kind": "rent"}) is None
    assert receipt_concept_for({"kind": "extra", "category": "deposit"}) == "Depósito en garantía"
    assert receipt_concept_for({"kind": "extra", "category": "other"}) == "Otro cobro"
    assert lease_start_date_for("2026-11-10", 15) == "2026-11-10"
    assert lease_start_date_for("2026-11-20", 15) == "2026-12-01"
    assert lease_start_date_for("2026-12-20", 15) == "2027-01-01"


def test_ensure_sync_and_remove_charges():
    t = TestBackend()
    s = t.run(seed)
    lease = s["lease"]
    cid = t.run(lambda c: ensure_charge(c, lease, "2026-11"))
    charge = t.run(lambda c: c.db.get(cid))
    assert charge["dueDate"] == "2026-11-05" and charge["graceEndDate"] == "2026-11-08" and charge["numRef"] == "1"
    assert charge["status"] == "scheduled" and charge["amountCentavos"] == 1_250_000
    assert t.run(lambda c: ensure_charge(c, lease, "2026-11")) is None
    assert t.run(lambda c: ensure_charge(c, lease, "2025-12")) is None  # before the lease starts
    assert t.run(lambda c: rent_charge_for(c, lease["_id"], "2026-11"))["_id"] == cid
    assert t.run(lambda c: next_num_ref(c)) == "2"

    # an extra due the same month is not the rent charge
    t.run(lambda c: c.db.insert("charges", {**{k: charge[k] for k in ("leaseId", "landlordId", "tenantId", "period")},
                                            "kind": "extra", "numRef": "9", "status": "scheduled", "dueDate": "2026-11-20"}))
    assert t.run(lambda c: rent_charge_for(c, lease["_id"], "2026-11"))["_id"] == cid

    # rent change while editable re-derives the charge
    changed = {**lease, "rentCentavos": 1_300_000, "dueDay": 10}
    t.run(lambda c: sync_current_charge(c, changed, "2026-11-02"))
    again = t.run(lambda c: c.db.get(cid))
    assert again["amountCentavos"] == 1_300_000 and again["dueDate"] == "2026-11-10"
    # an open attempt freezes it
    t.run(lambda c: c.db.insert("payment_attempts", {"chargeId": cid, "kind": "qr", "status": "pending", "createdAt": 1}))
    assert not t.run(lambda c: is_charge_editable(c, again))
    t.run(lambda c: sync_current_charge(c, {**lease, "rentCentavos": 5}, "2026-11-02"))
    assert t.run(lambda c: c.db.get(cid))["amountCentavos"] == 1_300_000

    # lease ended in October: new current charge is not created; untouched future ones are removed
    ended = {**lease, "endDate": "2026-10-31"}
    assert not lease_covers_period(ended, "2026-11")
    t.run(lambda c: c.db.query("payment_attempts").first() and c.db.delete(c.db.query("payment_attempts").first()["_id"]))
    t.run(lambda c: ensure_charge(c, lease, "2026-12"))
    # Nov rent, Dec rent and the untouched Nov extra (due 2026-11-20) all go
    assert t.run(lambda c: remove_charges_after_end(c, ended)) == 3


def test_remove_charges_after_end_keeps_touched():
    t = TestBackend()
    s = t.run(seed)
    lease = s["lease"]
    nov = t.run(lambda c: ensure_charge(c, lease, "2026-11"))
    dec = t.run(lambda c: ensure_charge(c, lease, "2026-12"))
    t.run(lambda c: c.db.insert("declared_payments", {"chargeId": dec, "leaseId": lease["_id"]}))
    ended = {**lease, "endDate": "2026-10-31"}
    assert t.run(lambda c: remove_charges_after_end(c, ended)) == 1
    assert t.run(lambda c: c.db.get(nov)) is None and t.run(lambda c: c.db.get(dec)) is not None


def test_leases_helpers():
    assert code_of(lambda: validate_terms(0, 5, "2026-01-01")) == "DATOS_INVALIDOS"
    assert code_of(lambda: validate_terms(100, 32, "2026-01-01")) == "DATOS_INVALIDOS"
    assert code_of(lambda: validate_terms(100, 1.5, "2026-01-01")) == "DATOS_INVALIDOS"
    assert code_of(lambda: validate_terms(100, 5, "2026-02-30")) == "DATOS_INVALIDOS"
    assert code_of(lambda: validate_terms(100, 5, "2026-02-01", "2026-01-31")) == "DATOS_INVALIDOS"
    validate_terms(100, 31, "2026-02-01", "2026-02-01")
    validate_terms(100, 1, "2026-02-01")
    assert lease_allows_payment({"status": "active"}, {"dueDate": "2030-01-01"})
    ended = {"status": "ended", "endDate": "2026-11-30"}
    assert lease_allows_payment(ended, {"dueDate": "2026-11-30"}) and not lease_allows_payment(ended, {"dueDate": "2026-12-01"})
    assert not lease_allows_payment({"status": "ended"}, {"dueDate": "2020-01-01"})


def test_usable_account():
    env.set_for_tests({})
    t = TestBackend()
    s = t.run(seed)
    user = {"_id": s["landlord"]}
    assert t.run(lambda c: usable_account(c, user, s["account"], 1_250_000))["_id"] == s["account"]
    assert code_of(lambda: t.run(lambda c: usable_account(c, {"_id": "other"}, s["account"], 1))) == "NO_ENCONTRADO"
    t.run(lambda c: c.db.patch(s["account"], {"mode": "live", "isPeyTestAccount": True}))
    assert code_of(lambda: t.run(lambda c: usable_account(c, user, s["account"], 5))) == "CLABE_DE_PRUEBA"
    assert t.run(lambda c: usable_account(c, user, s["account"], 1))
    t.run(lambda c: c.db.patch(s["account"], {"status": "ERROR"}))
    assert code_of(lambda: t.run(lambda c: usable_account(c, user, s["account"], 1))) == "CUENTA_NO_VALIDA"


def test_tenant_links():
    t = TestBackend()
    s = t.run(seed)
    lease = s["lease"]
    first = t.run(lambda c: create_tenant_link(c, lease, s["landlord"]))
    t.clock.advance(1000)
    second = t.run(lambda c: create_tenant_link(c, lease, s["landlord"]))
    a, b = t.run(lambda c: (c.db.get(first), c.db.get(second)))
    assert a["revokedAt"] == t.clock.ms and "revokedAt" not in b and len(b["token"]) == 22
    other = t.run(lambda c: c.db.insert("tenant_links", {"tenantId": s["tenant"], "leaseId": "leases_OTHER", "token": "z", "createdAt": 1}))
    t.run(lambda c: revoke_lease_links(c, lease))
    assert "revokedAt" not in t.run(lambda c: c.db.get(other))
    assert t.run(lambda c: c.db.get(second))["revokedAt"] == t.clock.ms


def test_share_link_status():
    assert share_link_status({"expiresAt": 10, "revokedAt": 1}, 5) == "revoked"
    assert share_link_status({"expiresAt": 10}, 10) == "expired"
    assert share_link_status({"expiresAt": 10}, 9) == "active"


def test_payment_text_helpers():
    assert concept_for("2026-11", "Depto 3") == "Renta nov 2026 Depto 3"
    assert concept_for("2026-11", "  Depto   3 ", "Agua") == "Agua nov 2026 Depto 3"
    assert len(concept_for("2026-11", "Casa muy larga con nombre larguísimo")) <= 40
    assert concept_for_charge({"period": "2026-03", "kind": "extra", "label": "Luz"}, "D1") == "Luz mar 2026 D1"
    assert concept_for_charge({"period": "2026-03", "kind": "extra"}, "D1") == "Cobro mar 2026 D1"
    assert concept_for_charge({"period": "2026-03"}, "D1") == "Renta mar 2026 D1"
    assert month_name("2026-11") == "noviembre" and period_label("2026-12") == "diciembre 2026"
    assert pesos_short(850_000) == "$8,500" and pesos_short(35_050) == "$350.50" and pesos_short(123_456_700) == "$1,234,567"
    assert is_open_attempt({"status": "created"}, 5)
    assert is_open_attempt({"status": "pending"}, 5) and is_open_attempt({"status": "pending", "expiresAt": 6}, 5)
    assert not is_open_attempt({"status": "pending", "expiresAt": 5}, 5) and not is_open_attempt({"status": "paid"}, 5)


def test_copy():
    rent = {"period": "2026-11", "amountCentavos": 1_250_000}
    assert payment_received_copy("Ana", rent) == {"title": "Pago recibido", "body": "Ana pagó $12,500 de la renta de noviembre."}
    extra = {"kind": "extra", "label": "Agua", "amountCentavos": 35_050}
    assert payment_received_copy("Ana", extra)["body"] == "Ana pagó $350.50 de Agua."
    assert late_copy("landlord", "Ana", rent)["body"] == "La renta de noviembre de Ana está atrasada."
    assert late_copy("tenant", "Ana", extra)["title"] == "Cobro atrasado"


def test_attempt_queries_and_request_payment():
    env.set_for_tests({})
    t = TestBackend(env={"PEY_ONE_CENTAVO_ONLY": "true"})
    s = t.run(seed)
    lease, account = s["lease"], t.run(lambda c: c.db.get(s["account"]))
    cid = t.run(lambda c: ensure_charge(c, lease, "2026-11"))
    charge = t.run(lambda c: c.db.get(cid))
    req = {"charge": charge, "lease": lease, "account": account, "kind": "qr", "initiatedBy": "tenant", "initiatedByUserId": s["tuser"]}
    out = t.run(lambda c: request_payment(c, req, "throw"))
    att = t.run(lambda c: c.db.get(out["attemptId"]))
    assert att["status"] == "created" and att["expirationSeconds"] == 600 and att["mode"] == "fake" and "phone" not in att
    jobs = t.scheduled()
    assert len(jobs) == 1 and jobs[0]["name"] == "pey/actions:createQr" and jobs[0]["args"] == {"attemptId": out["attemptId"]}
    assert code_of(lambda: t.run(lambda c: request_payment(c, req, "throw"))) == "SOLICITUD_PENDIENTE"
    t.clock.advance(10)
    rec = t.run(lambda c: request_payment(c, req, "record"))
    assert rec["refused"] == "GUARD_PENDING_EXISTS"
    failed = t.run(lambda c: c.db.get(rec["attemptId"]))
    assert failed["status"] == "failed" and failed["failureCode"] == "GUARD_PENDING_EXISTS"
    assert len(t.scheduled()) == 1
    assert t.run(lambda c: open_attempt(c, cid, "qr", t.clock.ms))["_id"] == out["attemptId"]
    assert t.run(lambda c: open_attempt(c, cid, "qr", t.clock.ms, out["attemptId"])) is None
    assert t.run(lambda c: open_attempt(c, cid, "push", t.clock.ms)) is None
    latest = t.run(lambda c: latest_attempt_of(c, cid))
    assert latest["_id"] == rec["attemptId"] and latest["status"] == "failed"
    assert t.run(lambda c: latest_attempt_of(c, "charges_X")) is None

    # push: phone required; live guards map to app errors
    push = {**req, "kind": "push", "phone": "5522220002"}
    t.run(lambda c: c.db.patch(out["attemptId"], {"status": "paid"}))
    assert t.run(lambda c: request_payment(c, push, "throw"))["attemptId"]
    t.run(lambda c: c.db.query("payment_attempts").collect() and [c.db.patch(a["_id"], {"status": "paid"}) for a in c.db.query("payment_attempts").collect()])
    live = {**push, "account": {**account, "mode": "live"}}
    assert code_of(lambda: t.run(lambda c: request_payment(c, live, "throw"))) == "MONTO_NO_PERMITIDO"
    assert MAX_AMOUNT_CENTAVOS == 10_000
    t.run(lambda c: c.db.insert("allowed_phones", {"phone": "5522220002"}))
    assert t.run(allow_list_phones) == ["5522220002"]
    assert t.run(lambda c: charge_context(c, charge)) == (lease, account)


def test_charge_context_and_visibility():
    t = TestBackend()
    s = t.run(seed)
    cid = t.run(lambda c: ensure_charge(c, s["lease"], "2026-11"))
    charge = t.run(lambda c: c.db.get(cid))
    lease, account = t.run(lambda c: charge_context(c, charge))
    assert lease["_id"] == s["lease"]["_id"] and account["_id"] == s["account"]
    assert code_of(lambda: t.run(lambda c: charge_context(c, {**charge, "leaseId": "leases_X"}))) == "NO_ENCONTRADO"
    assert t.run(lambda c: assert_can_see_charge(c, charge, {"_id": s["landlord"]}))[1]["_id"] == s["tenant"]
    assert t.run(lambda c: assert_can_see_charge(c, charge, {"_id": s["tuser"]}))[0] == charge
    assert code_of(lambda: t.run(lambda c: assert_can_see_charge(c, charge, {"_id": "users_X"}))) == "NO_ENCONTRADO"
    assert code_of(lambda: t.run(lambda c: assert_can_see_charge(c, None, {"_id": s["landlord"]}))) == "NO_ENCONTRADO"


def test_notifications_queue_dedupe_and_schedule():
    t = TestBackend()
    s = t.run(seed)
    cid = t.run(lambda c: ensure_charge(c, s["lease"], "2026-11"))
    charge = t.run(lambda c: c.db.get(cid))
    # no device registered: nothing recorded
    assert t.run(lambda c: notify_payment_received(c, charge)) is None
    assert t.run(lambda c: c.db.query("notifications").collect()) == []
    t.run(lambda c: c.db.insert("push_tokens", {"userId": s["landlord"], "token": "a" * 64, "environment": "development"}))
    t.run(lambda c: c.db.insert("push_tokens", {"userId": s["tuser"], "token": "b" * 64, "environment": "development"}))
    nid = t.run(lambda c: notify_payment_received(c, charge))
    n = t.run(lambda c: c.db.get(nid))
    assert n["status"] == "queued" and n["role"] == "landlord" and n["body"] == "Ana López pagó $12,500 de la renta de noviembre."
    assert t.run(lambda c: notify_payment_received(c, charge)) is None  # once per (kind, charge, user)
    jobs = t.scheduled()
    assert len(jobs) == 1 and jobs[0]["name"] == "push:deliver" and jobs[0]["args"] == {"notificationId": nid}

    deliver_at = t.clock.ms + 3_600_000
    t.run(lambda c: notify_late(c, charge, deliver_at))
    late = t.run(lambda c: [x for x in c.db.query("notifications").collect() if x["kind"] == "late"])
    assert sorted(x["role"] for x in late) == ["landlord", "tenant"] and all(x["deliverAt"] == deliver_at for x in late)
    assert sum(1 for j in t.scheduled() if j["runAt"] == deliver_at) == 2
    # a past deliverAt is dropped
    k = t.run(lambda c: queue_notification(c, {"kind": "test", "userId": s["tuser"], "copy": {"title": "t", "body": "b"}, "deliverAt": 1}))
    assert "deliverAt" not in t.run(lambda c: c.db.get(k))

    nc = t.run(lambda c: notify_new_charge(c, charge, "Carlos"))
    assert t.run(lambda c: c.db.get(nc))["title"] == "Nuevo cobro"
    t.run(lambda c: c.db.patch(s["lease"]["_id"], {"status": "ended"}))
    ended = t.run(lambda c: c.db.get(s["lease"]["_id"]))
    assert t.run(lambda c: notify_due_tomorrow(c, charge, ended)) is None  # ended lease, no endDate
    assert t.run(lambda c: notify_due_tomorrow(c, charge, s["lease"]))  # active
