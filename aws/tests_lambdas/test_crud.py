"""Port of convex/crud.test.ts."""

import re

import pytest

from b2_util import all_rows, match, rejects
from helpers import charge_for_lease, landlord_with_lease, make_clabe, setup


@pytest.fixture
def t17():
    return setup(now_iso="2026-11-17T18:00:00Z")


def test_creating_a_lease_makes_a_tenant_link_and_charge(t17):
    t = t17
    a = landlord_with_lease(t, rent_centavos=1_250_000, due_day=31)
    tok = {"sessionToken": a["landlord"]["token"]}

    lease = t.query("leases:getForLandlord", {**tok, "leaseId": a["leaseId"]})
    match(lease, {"unitLabel": "Depto 3", "tenantName": "Ana López", "status": "active", "dueDay": 31})

    charge = charge_for_lease(t, a["leaseId"])
    match(
        charge,
        {
            "period": "2026-11",
            "dueDate": "2026-11-30",
            "graceEndDate": "2026-12-03",
            "amountCentavos": 1_250_000,
            "status": "scheduled",
            "numRef": "1",
        },
    )

    cobros = t.query("charges:listForLandlord", tok)
    assert cobros["period"] == "2026-11"
    match(cobros["rows"][0], {"unitLabel": "Depto 3", "tenantName": "Ana López", "badge": "Pendiente"})
    assert cobros["overdue"] == []
    assert t.query("charges:listForLandlord", {**tok, "period": "2026-10"})["rows"] == []

    history = t.query("charges:listForLease", {**tok, "leaseId": a["leaseId"]})
    assert len(history) == 1
    match(history[0], {"period": "2026-11", "amountCentavos": 1_250_000, "status": "scheduled", "badge": "Pendiente"})

    link = t.query("tenantLinks:getForLease", {**tok, "leaseId": a["leaseId"]})
    assert re.fullmatch(r"[A-Za-z0-9_-]{22}", link["token"])
    assert link["url"] == f"https://rentacuenta.com/t/{link['token']}"
    fresh = t.mutation("tenantLinks:regenerate", {**tok, "leaseId": a["leaseId"]})
    assert fresh["token"] != link["token"]
    links = all_rows(t, "tenant_links")
    assert len([l for l in links if l.get("revokedAt") is None]) == 1

    units = t.query("units:list", tok)
    match(units[0], {"label": "Depto 3", "activeLeaseId": a["leaseId"]})
    tenants = t.query("tenants:list", tok)
    match(tenants[0], {"name": "Ana López", "hasAccount": False, "activeLeaseIds": [a["leaseId"]]})


def test_validation_occupied_duplicate_failed_account_bad_terms(t17):
    t = t17
    a = landlord_with_lease(t)
    tok = {"sessionToken": a["landlord"]["token"]}
    base = {
        **tok,
        "unitId": a["unitId"],
        "tenantId": a["tenantId"],
        "bankAccountId": a["bankAccountId"],
        "rentCentavos": 100,
        "dueDay": 5,
        "startDate": "2026-12-01",
    }
    rejects(lambda: t.mutation("leases:create", base), "UNIDAD_OCUPADA")
    rejects(lambda: t.mutation("units:archive", {**tok, "unitId": a["unitId"]}), "UNIDAD_OCUPADA")
    rejects(lambda: t.mutation("tenants:create", {**tok, "name": "Ana otra vez", "phone": a["tenantPhone"]}), "INQUILINO_EXISTE")
    rejects(lambda: t.mutation("tenants:create", {**tok, "name": "Yo", "phone": a["landlord"]["phone"]}), "TELEFONO_PROPIO")

    unit2 = t.mutation("units:create", {**tok, "label": "Depto 4", "address": "Calle 1"})
    failed_account = t.mutation(
        "bankAccounts:register",
        {**tok, "alias": "x", "holderName": "y", "clabe": make_clabe("00218070000000001"), "entity": "PERSON"},
    )
    t.run(lambda ctx: ctx.db.patch(failed_account, {"status": "REGISTER_FAILED"}))
    rejects(lambda: t.mutation("leases:create", {**base, "unitId": unit2, "bankAccountId": failed_account}), "CUENTA_NO_VALIDA")
    for bad in [{"rentCentavos": 0}, {"rentCentavos": 1.5}, {"dueDay": 32}, {"startDate": "2026-13-01"}]:
        rejects(lambda: t.mutation("leases:create", {**base, "unitId": unit2, **bad}), "DATOS_INVALIDOS")
    future = t.mutation("leases:create", {**base, "unitId": unit2})
    assert not charge_for_lease(t, future)

    t.mutation("leases:end", {**tok, "leaseId": a["leaseId"], "endDate": "2026-11-30"})
    rejects(lambda: t.mutation("units:archive", {**tok, "unitId": a["unitId"]}), "UNIDAD_OCUPADA")
    t.mutation("leases:end", {**tok, "leaseId": a["leaseId"], "endDate": "2026-11-17"})
    t.mutation("units:archive", {**tok, "unitId": a["unitId"]})
    assert [u["label"] for u in t.query("units:list", tok)] == ["Depto 4"]
    assert len(t.query("units:list", {**tok, "includeArchived": True})) == 2
