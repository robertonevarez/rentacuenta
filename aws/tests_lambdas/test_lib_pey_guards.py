from rc.lib.pey.client import guarded_create_push, guarded_create_qr
from rc.lib.pey.guards import assert_sendable
from rc.lib.pey.types import PeyClient
from rc.lib.validation import PEY_TEST_CLABE

BASE = {
    "kind": "push", "live": True, "amountCentavos": 1, "phone": "5512345678",
    "bankAccount": {"landlordId": "L1", "status": "ACTIVE", "clabe": "012180001234567899", "isPeyTestAccount": False},
    "lease": {"landlordId": "L1"}, "charge": {"status": "scheduled"},
    "hasPendingAttemptOfKind": False, "oneCentavoOnly": True, "allowList": ["5512345678"],
}


def code(**overrides):
    r = assert_sendable({**BASE, **overrides})
    return "ok" if r["ok"] else r["code"]


def test_allows_one_centavo_push():
    assert code() == "ok"


def test_hard_cap():
    assert code(amountCentavos=10_001, oneCentavoOnly=False) == "GUARD_OVER_CAP"
    assert code(amountCentavos=1_250_000, oneCentavoOnly=False) == "GUARD_OVER_CAP"
    assert code(amountCentavos=10_000, oneCentavoOnly=False) == "ok"


def test_invalid_amounts():
    for a in (0, -1, 1.5, float("nan")):
        assert code(amountCentavos=a) == "GUARD_AMOUNT_INVALID"


def test_test_clabe_only_one_centavo():
    acct = {**BASE["bankAccount"], "clabe": PEY_TEST_CLABE, "isPeyTestAccount": True}
    assert code(bankAccount=acct, amountCentavos=2, oneCentavoOnly=False) == "GUARD_TEST_CLABE_AMOUNT"
    assert code(bankAccount={**BASE["bankAccount"], "clabe": PEY_TEST_CLABE}, amountCentavos=100, oneCentavoOnly=False) == "GUARD_TEST_CLABE_AMOUNT"
    assert code(bankAccount=acct, amountCentavos=1) == "ok"


def test_one_centavo_mode():
    assert code(amountCentavos=2) == "GUARD_ONE_CENTAVO_ONLY"
    assert code(amountCentavos=2, oneCentavoOnly=False) == "ok"


def test_allow_list():
    assert code(allowList=[]) == "GUARD_PHONE_NOT_ALLOWED"
    assert code(phone="5599999999") == "GUARD_PHONE_NOT_ALLOWED"
    assert code(phone=None) == "GUARD_PHONE_NOT_ALLOWED"
    assert code(kind="qr", phone=None, allowList=[]) == "ok"


def test_account_charge_pending():
    assert code(bankAccount={**BASE["bankAccount"], "status": "PENDING"}) == "GUARD_ACCOUNT_NOT_ACTIVE"
    assert code(lease={"landlordId": "L2"}) == "GUARD_ACCOUNT_NOT_OWNED"
    assert code(charge={"status": "paid"}) == "GUARD_CHARGE_PAID"
    assert code(hasPendingAttemptOfKind=True) == "GUARD_PENDING_EXISTS"


FAKE = {"live": False, "oneCentavoOnly": True, "allowList": []}


def test_fake_skips_real_money_rules():
    assert code(**FAKE, amountCentavos=1_250_000) == "ok"
    assert code(**FAKE, kind="qr", phone=None, amountCentavos=1_250_000) == "ok"
    acct = {**BASE["bankAccount"], "clabe": PEY_TEST_CLABE, "isPeyTestAccount": True}
    assert code(**FAKE, bankAccount=acct, amountCentavos=1_250_000) == "ok"
    assert code(**FAKE, phone="5599999999") == "ok"


def test_same_amount_refused_when_live():
    assert code(amountCentavos=1_250_000) == "GUARD_OVER_CAP"
    assert code(amountCentavos=9_999) == "GUARD_ONE_CENTAVO_ONLY"


def test_fake_still_checks_the_rest():
    assert code(**FAKE, amountCentavos=0) == "GUARD_AMOUNT_INVALID"
    assert code(**FAKE, amountCentavos=12.5) == "GUARD_AMOUNT_INVALID"
    assert code(**FAKE, bankAccount={**BASE["bankAccount"], "status": "ERROR"}) == "GUARD_ACCOUNT_NOT_ACTIVE"
    assert code(**FAKE, lease={"landlordId": "L2"}) == "GUARD_ACCOUNT_NOT_OWNED"
    assert code(**FAKE, charge={"status": "paid"}) == "GUARD_CHARGE_PAID"
    assert code(**FAKE, phone=None) == "GUARD_PHONE_NOT_ALLOWED"
    assert code(**FAKE, hasPendingAttemptOfKind=True) == "GUARD_PENDING_EXISTS"


class Spy(PeyClient):
    mode = "fake"

    def __init__(self):
        self.pushes, self.qrs = [], []

    def create_push(self, input):
        self.pushes.append(input)
        return {"ok": True, "transactionId": "tx", "codiId": "c"}

    def create_qr(self, input):
        self.qrs.append(input)
        return {"ok": True, "id": "qr", "qrString": "{}"}


REQUEST = {"concept": "Renta", "expiration": 600, "numRef": "1", "bankAccountId": "acct", "metadata": {}}


def test_refused_push_never_reaches_client():
    client = Spy()
    r = guarded_create_push(client, {**BASE, "kind": "push", "phone": "5512345678", "allowList": []}, REQUEST)
    assert r == {"ok": False, "guard": "GUARD_PHONE_NOT_ALLOWED"}
    over = guarded_create_qr(client, {**BASE, "kind": "qr", "amountCentavos": 20_000}, REQUEST)
    assert over == {"ok": False, "guard": "GUARD_OVER_CAP"}
    assert client.pushes == [] and client.qrs == []


def test_allowed_push_sends_guarded_amount_in_pesos():
    client = Spy()
    r = guarded_create_push(client, {**BASE, "kind": "push", "phone": "5512345678"}, REQUEST)
    assert r["ok"] is True
    assert client.pushes == [{**REQUEST, "amount": 0.01, "phoneNumber": "5512345678"}]
