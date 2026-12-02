"""Port of convex/authz.test.ts."""

import json
import re

import pytest

from b2_util import get, match, rejects
from helpers import charge_for_lease, landlord_with_lease, setup, sign_up


@pytest.fixture
def t():
    return setup(now_iso="2026-11-17T18:00:00Z")


def test_every_public_function_requires_a_valid_session(t):
    bad = {"sessionToken": "invalid"}
    for name in [
        "units:list",
        "tenants:list",
        "leases:list",
        "bankAccounts:listMine",
        "charges:listForLandlord",
        "charges:listForTenant",
        "appState:today",
    ]:
        rejects(lambda: t.query(name, bad), "NO_AUTORIZADO")
    rejects(lambda: t.mutation("units:create", {**bad, "label": "x"}), "NO_AUTORIZADO")


def test_landlord_cannot_read_or_modify_another_landlords_data(t):
    a = landlord_with_lease(t)
    b = sign_up(t, name="Otro casero")
    tok = {"sessionToken": b["token"]}

    assert t.query("units:list", tok) == []
    assert t.query("tenants:list", tok) == []
    assert t.query("leases:list", tok) == []
    assert t.query("bankAccounts:listMine", tok) == []
    assert t.query("charges:listForLandlord", tok)["rows"] == []

    lease = {**tok, "leaseId": a["leaseId"]}
    rejects(lambda: t.query("leases:getForLandlord", lease), "NO_ENCONTRADO")
    rejects(lambda: t.query("tenantLinks:getForLease", lease), "NO_ENCONTRADO")
    rejects(lambda: t.query("charges:listForLease", lease), "NO_ENCONTRADO")
    rejects(lambda: t.mutation("tenantLinks:regenerate", lease), "NO_ENCONTRADO")
    rejects(lambda: t.mutation("units:update", {**tok, "unitId": a["unitId"], "label": "mío"}), "NO_ENCONTRADO")
    rejects(lambda: t.mutation("units:archive", {**tok, "unitId": a["unitId"]}), "NO_ENCONTRADO")
    rejects(lambda: t.mutation("leases:end", lease), "NO_ENCONTRADO")
    rejects(lambda: t.mutation("leases:update", {**lease, "rentCentavos": 2}), "NO_ENCONTRADO")

    own_unit = t.mutation("units:create", {**tok, "label": "Casa B"})
    own_tenant = t.mutation("tenants:create", {**tok, "name": "Luis", "phone": "5511112222"})
    base = {**tok, "bankAccountId": a["bankAccountId"], "rentCentavos": 1, "dueDay": 1, "startDate": "2026-11-01"}
    rejects(lambda: t.mutation("leases:create", {**base, "unitId": own_unit, "tenantId": own_tenant}), "NO_ENCONTRADO")
    rejects(lambda: t.mutation("leases:create", {**base, "unitId": a["unitId"], "tenantId": own_tenant}), "NO_ENCONTRADO")

    assert get(t, a["unitId"])["label"] == "Depto 3"


def test_tenant_account_sees_no_landlord_data_and_roles_reported_separately(t):
    a = landlord_with_lease(t)
    tenant = sign_up(t, phone=a["tenantPhone"], name="Ana López")
    tok = {"sessionToken": tenant["token"]}
    match(t.query("auth:me", tok), {"isTenant": True, "isLandlord": False})
    assert t.query("auth:me", {"sessionToken": a["landlord"]["token"]})["isLandlord"] is True

    assert t.query("charges:listForLandlord", tok)["rows"] == []
    assert t.query("bankAccounts:listMine", tok) == []
    rejects(lambda: t.query("leases:getForLandlord", {**tok, "leaseId": a["leaseId"]}), "NO_ENCONTRADO")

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
    stranger = sign_up(t)
    rejects(lambda: t.mutation("devtools:simulatePayment", {"sessionToken": stranger["token"], "attemptId": attempt_id}), "NO_ENCONTRADO")


def test_tenant_sees_rentals_they_pay_without_landlord_phone_or_clabe(t):
    a = landlord_with_lease(t, rent_centavos=1_250_000, due_day=5)
    tenant = sign_up(t, phone=a["tenantPhone"], name="Ana López")
    rentals = t.query("charges:listForTenant", {"sessionToken": tenant["token"]})
    assert len(rentals) == 1
    match(
        rentals[0],
        {"leaseId": a["leaseId"], "unitLabel": "Depto 3", "landlordName": "Roberto", "rentCentavos": 1_250_000, "dueDay": 5},
    )
    assert len(rentals[0]["charges"]) > 0
    text = json.dumps(rentals)
    assert a["landlord"]["phone"] not in text
    assert not re.search(r"clabe", text, re.I)

    assert t.query("charges:listForTenant", {"sessionToken": a["landlord"]["token"]}) == []
    stranger = sign_up(t)
    assert t.query("charges:listForTenant", {"sessionToken": stranger["token"]}) == []

    t.mutation("leases:end", {"sessionToken": a["landlord"]["token"], "leaseId": a["leaseId"]})
    ended = t.query("charges:listForTenant", {"sessionToken": tenant["token"]})
    assert len(ended) == 1
    match(ended[0], {"leaseId": a["leaseId"], "status": "ended"})


def test_landlord_rows_never_carry_score_data(t):
    a = landlord_with_lease(t)
    result = t.query("charges:listForLandlord", {"sessionToken": a["landlord"]["token"]})
    assert len(result["rows"]) == 1
    assert not re.search(r"score", json.dumps(result), re.I)
