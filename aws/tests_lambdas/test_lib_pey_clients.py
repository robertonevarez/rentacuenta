import json

from rc import env
from rc.lib.pey.client import pey_client_for
from rc.lib.pey.fake import FAKE_ACTIVATION_DELAY_MS, fake_id, fake_id_time, make_fake_client, payment_payload
from rc.lib.pey.live import make_live_client
from rc.testing import TestBackend

NOW = 1_800_000_000_000


def test_fake_activation_is_stateless_30s():
    t = [NOW]
    c = make_fake_client(lambda: t[0])
    r = c.register_bank_account({"alias": "a", "name": "n", "clabe": "012180001234567899", "entity": "PERSON"})
    assert r["ok"] and r["id"].startswith("fake_") and r["codiStatus"] == "PENDING"
    assert fake_id_time(r["id"]) == NOW
    assert c.get_bank_account(r["id"])["codiStatus"] == "PENDING"
    t[0] += FAKE_ACTIVATION_DELAY_MS
    assert c.get_bank_account(r["id"])["codiStatus"] == "ACTIVE"
    assert c.get_bank_account("nope")["type"] == "BANK_ACCOUNT_NOT_FOUND"
    bad = c.register_bank_account({"alias": "a", "name": "n", "clabe": "012180001234567890", "entity": "PERSON"})
    assert bad == {"ok": False, "httpStatus": 400, "type": "INVALID_CLABE", "message": "clabe is not valid"}


def test_fake_push_and_qr():
    c = make_fake_client(lambda: NOW)
    p = c.create_push({})
    assert p["transactionId"].startswith("fake_") and len(p["codiId"]) == 20 and p["codiId"].isdigit()
    q = c.create_qr({})
    assert json.loads(q["qrString"]) == {"TYP": 1, "v": "01", "ic": 0, "IDC": q["id"]} and len(q["id"]) == 10


def test_payment_payload_shapes():
    base = {"amountCentavos": 1, "numRef": "7", "concept": "Renta", "datePaidMs": NOW, "externalMetadata": {"a": "b"}}
    push = payment_payload({**base, "kind": "push", "peyTransactionId": "fake_X", "bankAccountId": "ba"})
    assert push["type"] == "codi.pn.payment_received" and push["transactionId"] == "fake_X"
    assert push["amount"] == 0.01 and push["datePaid"] == NOW // 1000 and push["bankAccountId"] == "ba"
    qr = payment_payload({**base, "kind": "qr", "peyQrId": "abc"})
    assert qr["type"] == "codi.qr.payment_received" and qr["codiQrId"] == "abc" and qr["transactionId"].startswith("fake_")


def test_live_client_requests_and_errors():
    calls = []

    def transport(method, url, headers, body):
        calls.append((method, url, headers, body))
        if url.endswith("/bank-account/bad%20id"):
            return 404, json.dumps({"error": {"type": "BANK_ACCOUNT_NOT_FOUND", "message": "nope", "requestId": "r1"}})
        if url.endswith("/codi/pn"):
            raise OSError("boom")
        if url.endswith("/codi/qr"):
            return 502, "<html>bad gateway</html>"
        return 200, json.dumps({"id": "b1", "codiStatus": "PENDING"})

    c = make_live_client("key", transport)
    assert c.mode == "live"
    assert c.register_bank_account({"clabe": "x"}) == {"ok": True, "id": "b1", "codiStatus": "PENDING"}
    method, url, headers, body = calls[0]
    assert (method, url) == ("POST", "https://api.pey.mx/bank-account")
    assert headers["Authorization"] == "Bearer key" and headers["Content-Type"] == "application/json"
    assert json.loads(body) == {"clabe": "x"}
    assert c.get_bank_account("bad id") == {
        "ok": False, "httpStatus": 404, "type": "BANK_ACCOUNT_NOT_FOUND", "message": "nope", "requestId": "r1"}
    assert calls[1][3] is None and "Content-Type" not in calls[1][2]
    assert c.create_push({})["type"] == "NETWORK_ERROR"
    qr = c.create_qr({"amount": 1})
    assert qr["type"] == "HTTP_502" and qr["message"].startswith("<html>")
    assert json.loads(calls[-1][3])["generateImage"] is False


def test_client_selection():
    TestBackend(env={"PEY_MODE": "fake"})
    assert pey_client_for().mode == "fake"
    assert pey_client_for("live").create_qr({})["type"] == "PEY_NOT_CONFIGURED"
    env.update_for_tests({"PEY_MODE": "live"})
    assert pey_client_for("live").create_qr({})["type"] == "PEY_NOT_CONFIGURED"
    env.update_for_tests({"PEY_API_KEY": "k"})
    assert pey_client_for("live").mode == "live"
    assert pey_client_for("fake").mode == "fake"
