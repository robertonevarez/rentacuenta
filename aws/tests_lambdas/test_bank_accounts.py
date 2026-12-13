"""Port of convex/bankAccounts.test.ts."""

import json

import pytest

from b2_util import all_rows, get, match, rejects
from helpers import charge_for_lease, landlord_with_lease, make_clabe, setup, sign_up, valid_clabe
from rc.lib.pey import client as pey_client_module
from rc.lib.pey.fake import FAKE_ACTIVATION_DELAY_MS
from rc.lib.pey.live import make_live_client
from rc.lib.validation import PEY_TEST_CLABE

NOW_ISO = "2026-11-17T18:00:00Z"

_clabe_counter = 0


def next_clabe():
    """A different valid CLABE on each call, since one person can't add the same CLABE twice."""
    global _clabe_counter
    _clabe_counter += 1
    return make_clabe("0021807" + str(_clabe_counter).rjust(10, "0"))


def register(t, token, clabe=None):
    return t.mutation(
        "bankAccounts:register",
        {"sessionToken": token, "alias": "Mi cuenta", "holderName": "Roberto Nevarez", "clabe": clabe or next_clabe(), "entity": "PERSON"},
    )


def run_due_now(t):
    """Runs functions scheduled to run now, leaving later ones (like the 30 s fake activation) queued."""
    t.finish_in_progress_scheduled()


def account(t, id_):
    return get(t, id_)


def json_response(status, body):
    return status, json.dumps(body)


def stub_fetch(monkeypatch, fn):
    """Routes the live Pey client's HTTP through fn(method, url, headers, body) -> (status, text)."""
    monkeypatch.setattr(pey_client_module, "make_live_client", lambda key: make_live_client(key, transport=fn))


@pytest.fixture
def t():
    return setup(now_iso=NOW_ISO)




# ---------------------------------------------------------------- register CLABE

def test_invalid_clabe_refused_before_anything_stored(t):
    user = sign_up(t)
    rejects(lambda: register(t, user["token"], "012180015826225710"), "CLABE_INVALIDA")
    rejects(lambda: register(t, user["token"], "1234"), "CLABE_INVALIDA")
    assert all_rows(t, "bank_accounts") == []


def test_fake_mode_registering_pending_active_via_signed_webhook(t):
    user = sign_up(t)
    id_ = register(t, user["token"], PEY_TEST_CLABE)
    match(account(t, id_), {"status": "REGISTERING", "mode": "fake", "isPeyTestAccount": True})

    run_due_now(t)
    pending = account(t, id_)
    assert pending["status"] == "PENDING"
    import re

    assert re.fullmatch(r"fake_[0-9A-Z]{26}", pending["peyBankAccountId"])

    t.clock.advance(FAKE_ACTIVATION_DELAY_MS)
    t.finish_all_scheduled()
    assert account(t, id_)["status"] == "ACTIVE"
    events = all_rows(t, "webhook_events")
    assert len(events) == 1
    match(events[0], {"type": "bank.account.updated", "simulated": True, "outcome": "bank_account_updated"})

    listed = t.query("bankAccounts:listMine", {"sessionToken": user["token"]})
    assert [a["status"] for a in listed] == ["ACTIVE"]


def test_fake_mode_poll_activates_after_30s_without_webhook(t):
    user = sign_up(t)
    id_ = register(t, user["token"])
    run_due_now(t)
    assert t.action("bankAccounts:pollPending", {}) == {"checked": 1, "total": 1}
    assert account(t, id_)["status"] == "PENDING"
    t.clock.advance(FAKE_ACTIVATION_DELAY_MS + 1000)
    t.action("bankAccounts:pollPending", {})
    assert account(t, id_)["status"] == "ACTIVE"


def test_live_mode_without_api_key_fails_closed_and_makes_no_request(t, monkeypatch):
    calls = []
    stub_fetch(monkeypatch, lambda *a: calls.append(a) or (200, "{}"))
    t.set_env({"PEY_MODE": "live", "PEY_API_KEY": None})
    user = sign_up(t)
    id_ = register(t, user["token"])
    run_due_now(t)
    match(account(t, id_), {"status": "REGISTER_FAILED", "mode": "live"})
    assert "PEY_NOT_CONFIGURED" in account(t, id_)["errorMessage"]
    assert calls == []


def test_live_client_stubbed_pey_400_poll_error_404_503(t, monkeypatch):
    t.set_env({"PEY_MODE": "live", "PEY_API_KEY": "test-key-not-real"})
    calls = []
    responses = {}

    def fetch(method, url, headers, body):
        calls.append(f"{method} {url}")
        assert headers["Authorization"] == "Bearer test-key-not-real"
        path = "/" + url.split("://", 1)[1].split("/", 1)[1]
        return responses.get(f"{method} {path}") or json_response(500, {"error": {"type": "INTERNAL_SERVER_ERROR", "message": "x"}})

    stub_fetch(monkeypatch, fetch)
    user = sign_up(t)

    responses["POST /bank-account"] = json_response(
        400, {"error": {"message": "clabe is not valid", "type": "INVALID_CLABE", "requestId": "r1"}}
    )
    failed = register(t, user["token"])
    run_due_now(t)
    assert account(t, failed)["status"] == "REGISTER_FAILED"

    ids = ["01AAAAAAAAAAAAAAAAAAAAAAA1", "01AAAAAAAAAAAAAAAAAAAAAAA2", "01AAAAAAAAAAAAAAAAAAAAAAA3"]
    rows = []
    for pey_id in ids:
        responses["POST /bank-account"] = json_response(200, {"id": pey_id, "codiStatus": "PENDING"})
        rows.append(register(t, user["token"]))
        run_due_now(t)
    responses[f"GET /bank-account/{ids[0]}"] = json_response(
        200, {"id": ids[0], "codiStatus": "ERROR", "errorMessage": "Banco sin CoDi®"}
    )
    responses[f"GET /bank-account/{ids[1]}"] = json_response(
        404, {"error": {"message": "Bank Account not found", "type": "BANK_ACCOUNT_NOT_FOUND"}}
    )
    responses[f"GET /bank-account/{ids[2]}"] = json_response(503, {"error": {"message": "maintenance", "type": "SERVICE_UNAVAILABLE"}})
    assert t.action("bankAccounts:pollPending", {}) == {"checked": 2, "total": 3}
    match(account(t, rows[0]), {"status": "ERROR", "errorMessage": "Banco sin CoDi®"})
    assert "BANK_ACCOUNT_NOT_FOUND" in account(t, rows[1])["errorMessage"]
    assert account(t, rows[2])["status"] == "PENDING"
    assert all("https://api.pey.mx/" in c for c in calls)


def test_polled_updates_active_only_falls_to_error_error_terminal(t):
    user = sign_up(t)
    id_ = register(t, user["token"])
    run_due_now(t)

    def apply(status):
        return t.mutation("bankAccounts:applyStatus", {"bankAccountId": id_, "codiStatus": status})

    apply("PROCESSING")
    apply("ACTIVE")
    assert apply("PENDING") is False
    assert account(t, id_)["status"] == "ACTIVE"
    assert apply("ERROR") is True
    assert apply("ACTIVE") is False
    assert account(t, id_)["status"] == "ERROR"


def test_poll_rechecks_live_active_used_by_leases_and_fails_stuck(t, monkeypatch):
    t.set_env({"PEY_MODE": "live", "PEY_API_KEY": "test-key-not-real"})
    pey_ids = ["01AAAAAAAAAAAAAAAAAAAAAAB1", "01AAAAAAAAAAAAAAAAAAAAAAB2"]
    calls = []
    registered = [0]

    def fetch(method, url, headers, body):
        calls.append(f"{method} /" + url.split("://", 1)[1].split("/", 1)[1])
        if method == "POST":
            i = registered[0]
            registered[0] += 1
            return json_response(200, {"id": pey_ids[i], "codiStatus": "ACTIVE"})
        return json_response(200, {"id": pey_ids[0], "codiStatus": "ERROR", "errorMessage": "Cuenta cancelada"})

    stub_fetch(monkeypatch, fetch)
    user = sign_up(t)
    used = register(t, user["token"])
    run_due_now(t)
    unused = register(t, user["token"])
    run_due_now(t)
    unit_id = t.mutation("units:create", {"sessionToken": user["token"], "label": "Depto"})
    tenant_id = t.mutation("tenants:create", {"sessionToken": user["token"], "name": "Ana", "phone": "5512340000"})
    t.mutation(
        "leases:create",
        {
            "sessionToken": user["token"],
            "unitId": unit_id,
            "tenantId": tenant_id,
            "bankAccountId": used,
            "rentCentavos": 1,
            "dueDay": 20,
            "startDate": "2026-11-17",
        },
    )
    stuck = register(t, user["token"])

    calls.clear()
    assert t.action("bankAccounts:pollPending", {}) == {"checked": 1, "total": 1}
    assert calls == [f"GET /bank-account/{pey_ids[0]}"]
    assert account(t, used)["status"] == "ERROR"
    assert account(t, unused)["status"] == "ACTIVE"
    assert account(t, stuck)["status"] == "REGISTERING"

    t.clock.advance(10 * 60_000 + 1000)
    t.action("bankAccounts:pollPending", {})
    assert account(t, stuck)["status"] == "REGISTER_FAILED"
    listed = t.query("bankAccounts:listMine", {"sessionToken": user["token"]})
    assert [a["status"] for a in listed] == ["REGISTER_FAILED", "ACTIVE", "ERROR"]
    for row in listed:
        assert "errorMessage" not in row


# ---------------------------------------------------------------- review fixes

def test_same_clabe_cant_be_added_twice_unless_earlier_failed(t):
    user = sign_up(t)
    clabe = next_clabe()
    first = register(t, user["token"], clabe)
    rejects(lambda: register(t, user["token"], clabe), "CLABE_REPETIDA")
    rejects(lambda: register(t, user["token"], f" {clabe[:9]} {clabe[9:]} "), "CLABE_REPETIDA")

    other = sign_up(t)
    assert register(t, other["token"], clabe)

    t.run(lambda ctx: ctx.db.patch(first, {"status": "REGISTER_FAILED", "errorMessage": "INVALID_CLABE: x"}))
    retry = register(t, user["token"], clabe)
    t.run(lambda ctx: ctx.db.patch(retry, {"status": "ERROR"}))
    assert register(t, user["token"], clabe)


def test_list_mine_explains_failures_with_code_and_counts_active_leases(t):
    user = sign_up(t)
    rejected = register(t, user["token"])
    timed_out = register(t, user["token"])
    unavailable = register(t, user["token"])
    fell = register(t, user["token"])
    active = register(t, user["token"])

    def patch(ctx):
        ctx.db.patch(rejected, {"status": "REGISTER_FAILED", "errorMessage": "INVALID_CLABE: clabe is not valid"})
        ctx.db.patch(timed_out, {"status": "REGISTER_FAILED", "errorMessage": "REGISTER_TIMEOUT: no response"})
        ctx.db.patch(unavailable, {"status": "REGISTER_FAILED", "errorMessage": "HTTP_502: <html>"})
        ctx.db.patch(fell, {"status": "ERROR", "errorMessage": "Cuenta cancelada"})
        ctx.db.patch(active, {"status": "ACTIVE"})

    t.run(patch)
    unit_id = t.mutation("units:create", {"sessionToken": user["token"], "label": "Depto"})
    tenant_id = t.mutation("tenants:create", {"sessionToken": user["token"], "name": "Ana", "phone": "5512340001"})
    t.mutation(
        "leases:create",
        {
            "sessionToken": user["token"],
            "unitId": unit_id,
            "tenantId": tenant_id,
            "bankAccountId": active,
            "rentCentavos": 1,
            "dueDay": 20,
            "startDate": "2026-11-17",
        },
    )

    by_id = {a["_id"]: a for a in t.query("bankAccounts:listMine", {"sessionToken": user["token"]})}
    match(by_id[rejected], {"status": "REGISTER_FAILED", "failureCode": "CLABE_RECHAZADA", "activeLeaseCount": 0})
    match(by_id[timed_out], {"status": "REGISTER_FAILED", "failureCode": "SIN_RESPUESTA"})
    match(by_id[unavailable], {"failureCode": "SIN_RESPUESTA"})
    match(by_id[fell], {"status": "ERROR", "failureCode": "CLABE_RECHAZADA"})
    match(by_id[active], {"status": "ACTIVE", "activeLeaseCount": 1})
    assert by_id[active].get("failureCode") is None
    import re

    text = json.dumps(list(by_id.values()))
    assert not re.search(r"clabe is not valid|Cuenta cancelada|no response|html", text)


def test_registration_call_that_never_answers_fails_the_row(t, monkeypatch):
    t.set_env({"PEY_MODE": "live", "PEY_API_KEY": "test-key-not-real"})

    def fetch(*a):
        raise OSError("socket hang up")

    stub_fetch(monkeypatch, fetch)
    user = sign_up(t)
    id_ = register(t, user["token"])
    run_due_now(t)
    assert account(t, id_)["status"] == "REGISTER_FAILED"
    row = t.query("bankAccounts:listMine", {"sessionToken": user["token"]})[0]
    match(row, {"status": "REGISTER_FAILED", "failureCode": "SIN_RESPUESTA"})


def test_ten_minute_sweep_fails_registration_that_never_reported_back(t):
    user = sign_up(t)
    id_ = register(t, user["token"])
    assert t.mutation("bankAccounts:failStuckRegistering", {}) == 0
    t.clock.advance(10 * 60_000 + 1)
    assert t.mutation("bankAccounts:failStuckRegistering", {}) == 1
    assert account(t, id_)["status"] == "REGISTER_FAILED"


def test_fake_account_stops_working_once_deployment_runs_live(t, monkeypatch):
    a = landlord_with_lease(t, due_day=5)
    tok = {"sessionToken": a["landlord"]["token"]}
    charge = charge_for_lease(t, a["leaseId"])
    t.set_env({"PEY_MODE": "live"})

    row = t.query("bankAccounts:listMine", tok)[0]
    match(row, {"status": "ERROR", "failureCode": "MODO_PRUEBA", "mode": "fake", "activeLeaseCount": 1})
    assert t.query("leases:list", tok)[0]["bankAccountStatus"] == "ERROR"
    rejects(lambda: t.mutation("payments:cobrarAhora", {**tok, "chargeId": charge["_id"], "kind": "qr"}), "CUENTA_NO_VALIDA")
    unit_id = t.mutation("units:create", {**tok, "label": "Depto 9"})
    rejects(
        lambda: t.mutation(
            "leases:create",
            {
                **tok,
                "unitId": unit_id,
                "tenantId": a["tenantId"],
                "bankAccountId": a["bankAccountId"],
                "rentCentavos": 1,
                "dueDay": 20,
                "startDate": "2026-11-17",
            },
        ),
        "CUENTA_NO_VALIDA",
    )

    # The tenant can't pay into it, so the charge is not marked late past grace.
    t.clock.set_iso("2026-11-20T06:01:00Z")
    assert t.mutation("jobs:midnight", {})["markedLate"] == 0

    # The landlord adds the same CLABE again, now live.
    t.set_env({"PEY_API_KEY": "test-key-not-real"})
    stub_fetch(monkeypatch, lambda *x: json_response(200, {"id": "01AAAAAAAAAAAAAAAAAAAAAAC1", "codiStatus": "PENDING"}))
    assert register(t, a["landlord"]["token"], valid_clabe())
