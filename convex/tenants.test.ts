import { describe, expect, test } from "vitest";
import { api } from "./_generated/api";
import { landlordWithLease, nextPhone, setup, signUp } from "./test.helpers";

describe("tenants.update", () => {
  test("renames and changes the celular, re-linking the row to the new number's account", async () => {
    const t = setup();
    const a = await landlordWithLease(t);
    const oldUser = await signUp(t, { phone: a.tenantPhone });
    const newPhone = nextPhone();
    const newUser = await signUp(t, { phone: newPhone });
    const tok = { sessionToken: a.landlord.token, tenantId: a.tenantId };
    expect(await t.query(api.charges.listForTenant, { sessionToken: oldUser.token })).toHaveLength(1);

    await t.mutation(api.tenants.update, { ...tok, name: " Ana María López ", phone: `(${newPhone.slice(0, 2)}) ${newPhone.slice(2)}` });
    expect(await t.run((ctx) => ctx.db.get(a.tenantId))).toMatchObject({
      name: "Ana María López",
      phone: newPhone,
      userId: newUser.userId,
    });
    expect(await t.query(api.charges.listForTenant, { sessionToken: oldUser.token })).toHaveLength(0);
    expect(await t.query(api.charges.listForTenant, { sessionToken: newUser.token })).toHaveLength(1);
    const leases = await t.query(api.leases.list, { sessionToken: a.landlord.token });
    expect(leases[0]).toMatchObject({ tenantName: "Ana María López", tenantPhone: newPhone });

    const unknown = nextPhone();
    await t.mutation(api.tenants.update, { ...tok, phone: unknown });
    const row = await t.run((ctx) => ctx.db.get(a.tenantId));
    expect(row!.phone).toBe(unknown);
    expect(row!.userId).toBeUndefined();
  });

  test("the same celular keeps the link; refusals match create", async () => {
    const t = setup();
    const a = await landlordWithLease(t);
    const tenantUser = await signUp(t, { phone: a.tenantPhone });
    const tok = { sessionToken: a.landlord.token, tenantId: a.tenantId };
    await t.mutation(api.tenants.update, { ...tok, phone: a.tenantPhone });
    expect((await t.run((ctx) => ctx.db.get(a.tenantId)))!.userId).toBe(tenantUser.userId);

    await expect(t.mutation(api.tenants.update, { ...tok, phone: "12345" })).rejects.toThrow("TELEFONO_INVALIDO");
    await expect(t.mutation(api.tenants.update, { ...tok, phone: a.landlord.phone })).rejects.toThrow("TELEFONO_PROPIO");
    await expect(t.mutation(api.tenants.update, { ...tok, name: "  " })).rejects.toThrow("DATOS_INVALIDOS");
    const second = nextPhone();
    await t.mutation(api.tenants.create, { sessionToken: a.landlord.token, name: "Luis", phone: second });
    await expect(t.mutation(api.tenants.update, { ...tok, phone: second })).rejects.toThrow("INQUILINO_EXISTE");
    const other = await signUp(t);
    await expect(t.mutation(api.tenants.update, { ...tok, sessionToken: other.token, name: "X" })).rejects.toThrow(
      "NO_ENCONTRADO",
    );
  });
});
