"""Port of convex/tenants.test.ts."""

from b2_util import get, match, rejects
from helpers import landlord_with_lease, next_phone, setup, sign_up


def test_update_renames_and_changes_celular_relinking():
    t = setup()
    a = landlord_with_lease(t)
    old_user = sign_up(t, phone=a["tenantPhone"])
    new_phone = next_phone()
    new_user = sign_up(t, phone=new_phone)
    tok = {"sessionToken": a["landlord"]["token"], "tenantId": a["tenantId"]}
    assert len(t.query("charges:listForTenant", {"sessionToken": old_user["token"]})) == 1

    t.mutation("tenants:update", {**tok, "name": " Ana María López ", "phone": f"({new_phone[:2]}) {new_phone[2:]}"})
    match(get(t, a["tenantId"]), {"name": "Ana María López", "phone": new_phone, "userId": new_user["userId"]})
    assert len(t.query("charges:listForTenant", {"sessionToken": old_user["token"]})) == 0
    assert len(t.query("charges:listForTenant", {"sessionToken": new_user["token"]})) == 1
    leases = t.query("leases:list", {"sessionToken": a["landlord"]["token"]})
    match(leases[0], {"tenantName": "Ana María López", "tenantPhone": new_phone})

    unknown = next_phone()
    t.mutation("tenants:update", {**tok, "phone": unknown})
    row = get(t, a["tenantId"])
    assert row["phone"] == unknown
    assert row.get("userId") is None


def test_same_celular_keeps_link_refusals_match_create():
    t = setup()
    a = landlord_with_lease(t)
    tenant_user = sign_up(t, phone=a["tenantPhone"])
    tok = {"sessionToken": a["landlord"]["token"], "tenantId": a["tenantId"]}
    t.mutation("tenants:update", {**tok, "phone": a["tenantPhone"]})
    assert get(t, a["tenantId"])["userId"] == tenant_user["userId"]

    rejects(lambda: t.mutation("tenants:update", {**tok, "phone": "12345"}), "TELEFONO_INVALIDO")
    rejects(lambda: t.mutation("tenants:update", {**tok, "phone": a["landlord"]["phone"]}), "TELEFONO_PROPIO")
    rejects(lambda: t.mutation("tenants:update", {**tok, "name": "  "}), "DATOS_INVALIDOS")
    second = next_phone()
    t.mutation("tenants:create", {"sessionToken": a["landlord"]["token"], "name": "Luis", "phone": second})
    rejects(lambda: t.mutation("tenants:update", {**tok, "phone": second}), "INQUILINO_EXISTE")
    other = sign_up(t)
    rejects(lambda: t.mutation("tenants:update", {**tok, "sessionToken": other["token"], "name": "X"}), "NO_ENCONTRADO")
