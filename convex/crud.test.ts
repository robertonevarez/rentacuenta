import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api } from "./_generated/api";
import { chargeForLease, landlordWithLease, makeClabe, setup } from "./test.helpers";

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(Date.UTC(2026, 10, 17, 18, 0, 0));
});
afterEach(() => {
  vi.useRealTimers();
});

describe("units, tenants and leases", () => {
  test("creating a lease makes a tenant link and this month's charge", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { rentCentavos: 1_250_000, dueDay: 31 });
    const tok = { sessionToken: a.landlord.token };

    const lease = await t.query(api.leases.getForLandlord, { ...tok, leaseId: a.leaseId });
    expect(lease).toMatchObject({ unitLabel: "Depto 3", tenantName: "Ana López", status: "active", dueDay: 31 });

    const charge = await chargeForLease(t, a.leaseId);
    expect(charge).toMatchObject({
      period: "2026-11",
      dueDate: "2026-11-30",
      graceEndDate: "2026-12-03",
      amountCentavos: 1_250_000,
      status: "scheduled",
      numRef: "1",
    });

    const cobros = await t.query(api.charges.listForLandlord, tok);
    expect(cobros.period).toBe("2026-11");
    expect(cobros.rows[0]).toMatchObject({ unitLabel: "Depto 3", tenantName: "Ana López", badge: "Pendiente" });
    expect(cobros.overdue).toEqual([]);
    expect((await t.query(api.charges.listForLandlord, { ...tok, period: "2026-10" })).rows).toEqual([]);

    const history = await t.query(api.charges.listForLease, { ...tok, leaseId: a.leaseId });
    expect(history).toHaveLength(1);
    expect(history[0]).toMatchObject({ period: "2026-11", amountCentavos: 1_250_000, status: "scheduled", badge: "Pendiente" });

    const link = await t.query(api.tenantLinks.getForLease, { ...tok, leaseId: a.leaseId });
    expect(link!.token).toMatch(/^[A-Za-z0-9_-]{22}$/);
    expect(link!.url).toBe(`https://rentacuenta.com/t/${link!.token}`);
    const fresh = await t.mutation(api.tenantLinks.regenerate, { ...tok, leaseId: a.leaseId });
    expect(fresh.token).not.toBe(link!.token);
    const links = await t.run((ctx) => ctx.db.query("tenant_links").collect());
    expect(links.filter((l) => l.revokedAt === undefined)).toHaveLength(1);

    const units = await t.query(api.units.list, tok);
    expect(units[0]).toMatchObject({ label: "Depto 3", activeLeaseId: a.leaseId });
    const tenants = await t.query(api.tenants.list, tok);
    expect(tenants[0]).toMatchObject({ name: "Ana López", hasAccount: false, activeLeaseIds: [a.leaseId] });
  });

  test("validation: occupied unit, duplicate tenant, failed account, bad terms", async () => {
    const t = setup();
    const a = await landlordWithLease(t);
    const tok = { sessionToken: a.landlord.token };
    const base = {
      ...tok,
      unitId: a.unitId,
      tenantId: a.tenantId,
      bankAccountId: a.bankAccountId,
      rentCentavos: 100,
      dueDay: 5,
      startDate: "2026-12-01",
    };
    await expect(t.mutation(api.leases.create, base)).rejects.toThrow("UNIDAD_OCUPADA");
    await expect(t.mutation(api.units.archive, { ...tok, unitId: a.unitId })).rejects.toThrow("UNIDAD_OCUPADA");
    await expect(
      t.mutation(api.tenants.create, { ...tok, name: "Ana otra vez", phone: a.tenantPhone }),
    ).rejects.toThrow("INQUILINO_EXISTE");
    await expect(t.mutation(api.tenants.create, { ...tok, name: "Yo", phone: a.landlord.phone })).rejects.toThrow(
      "TELEFONO_PROPIO",
    );

    const unit2 = await t.mutation(api.units.create, { ...tok, label: "Depto 4", address: "Calle 1" });
    const failedAccount = await t.mutation(api.bankAccounts.register, {
      ...tok,
      alias: "x",
      holderName: "y",
      clabe: makeClabe("00218070000000001"),
      entity: "PERSON",
    });
    await t.run((ctx) => ctx.db.patch(failedAccount, { status: "REGISTER_FAILED" }));
    await expect(
      t.mutation(api.leases.create, { ...base, unitId: unit2, bankAccountId: failedAccount }),
    ).rejects.toThrow("CUENTA_NO_VALIDA");
    for (const bad of [{ rentCentavos: 0 }, { rentCentavos: 1.5 }, { dueDay: 32 }, { startDate: "2026-13-01" }]) {
      await expect(t.mutation(api.leases.create, { ...base, unitId: unit2, ...bad })).rejects.toThrow(
        "DATOS_INVALIDOS",
      );
    }
    const future = await t.mutation(api.leases.create, { ...base, unitId: unit2 });
    expect(await chargeForLease(t, future)).toBeFalsy();

    await t.mutation(api.leases.end, { ...tok, leaseId: a.leaseId, endDate: "2026-11-30" });
    await expect(t.mutation(api.units.archive, { ...tok, unitId: a.unitId })).rejects.toThrow("UNIDAD_OCUPADA");
    await t.mutation(api.leases.end, { ...tok, leaseId: a.leaseId, endDate: "2026-11-17" });
    await t.mutation(api.units.archive, { ...tok, unitId: a.unitId });
    expect((await t.query(api.units.list, tok)).map((u) => u.label)).toEqual(["Depto 4"]);
    expect(await t.query(api.units.list, { ...tok, includeArchived: true })).toHaveLength(2);
  });
});
