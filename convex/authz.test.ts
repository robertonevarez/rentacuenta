import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api } from "./_generated/api";
import { chargeForLease, landlordWithLease, setup, signUp } from "./test.helpers";

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(Date.UTC(2026, 10, 17, 18, 0, 0));
});
afterEach(() => {
  vi.useRealTimers();
});

describe("authorization", () => {
  test("every public function requires a valid session", async () => {
    const t = setup();
    const bad = { sessionToken: "invalid" };
    await expect(t.query(api.units.list, bad)).rejects.toThrow("NO_AUTORIZADO");
    await expect(t.query(api.tenants.list, bad)).rejects.toThrow("NO_AUTORIZADO");
    await expect(t.query(api.leases.list, bad)).rejects.toThrow("NO_AUTORIZADO");
    await expect(t.query(api.bankAccounts.listMine, bad)).rejects.toThrow("NO_AUTORIZADO");
    await expect(t.query(api.charges.listForLandlord, bad)).rejects.toThrow("NO_AUTORIZADO");
    await expect(t.query(api.charges.listForTenant, bad)).rejects.toThrow("NO_AUTORIZADO");
    await expect(t.query(api.appState.today, bad)).rejects.toThrow("NO_AUTORIZADO");
    await expect(t.mutation(api.units.create, { ...bad, label: "x" })).rejects.toThrow("NO_AUTORIZADO");
  });

  test("a landlord cannot read or modify another landlord's data", async () => {
    const t = setup();
    const a = await landlordWithLease(t);
    const b = await signUp(t, { name: "Otro casero" });
    const tok = { sessionToken: b.token };

    expect(await t.query(api.units.list, tok)).toEqual([]);
    expect(await t.query(api.tenants.list, tok)).toEqual([]);
    expect(await t.query(api.leases.list, tok)).toEqual([]);
    expect(await t.query(api.bankAccounts.listMine, tok)).toEqual([]);
    expect((await t.query(api.charges.listForLandlord, tok)).rows).toEqual([]);

    await expect(t.query(api.leases.getForLandlord, { ...tok, leaseId: a.leaseId })).rejects.toThrow(
      "NO_ENCONTRADO",
    );
    await expect(t.query(api.tenantLinks.getForLease, { ...tok, leaseId: a.leaseId })).rejects.toThrow(
      "NO_ENCONTRADO",
    );
    await expect(t.query(api.charges.listForLease, { ...tok, leaseId: a.leaseId })).rejects.toThrow("NO_ENCONTRADO");
    await expect(t.mutation(api.tenantLinks.regenerate, { ...tok, leaseId: a.leaseId })).rejects.toThrow(
      "NO_ENCONTRADO",
    );
    await expect(t.mutation(api.units.update, { ...tok, unitId: a.unitId, label: "mío" })).rejects.toThrow(
      "NO_ENCONTRADO",
    );
    await expect(t.mutation(api.units.archive, { ...tok, unitId: a.unitId })).rejects.toThrow("NO_ENCONTRADO");
    await expect(t.mutation(api.leases.end, { ...tok, leaseId: a.leaseId })).rejects.toThrow("NO_ENCONTRADO");
    await expect(
      t.mutation(api.leases.update, { ...tok, leaseId: a.leaseId, rentCentavos: 2 }),
    ).rejects.toThrow("NO_ENCONTRADO");

    const ownUnit = await t.mutation(api.units.create, { ...tok, label: "Casa B" });
    const ownTenant = await t.mutation(api.tenants.create, { ...tok, name: "Luis", phone: "5511112222" });
    await expect(
      t.mutation(api.leases.create, {
        ...tok,
        unitId: ownUnit,
        tenantId: ownTenant,
        bankAccountId: a.bankAccountId,
        rentCentavos: 1,
        dueDay: 1,
        startDate: "2026-11-01",
      }),
    ).rejects.toThrow("NO_ENCONTRADO");
    await expect(
      t.mutation(api.leases.create, {
        ...tok,
        unitId: a.unitId,
        tenantId: ownTenant,
        bankAccountId: a.bankAccountId,
        rentCentavos: 1,
        dueDay: 1,
        startDate: "2026-11-01",
      }),
    ).rejects.toThrow("NO_ENCONTRADO");

    const unit = await t.run((ctx) => ctx.db.get(a.unitId));
    expect(unit!.label).toBe("Depto 3");
  });

  test("a tenant account sees no landlord data, and roles are reported separately", async () => {
    const t = setup();
    const a = await landlordWithLease(t);
    const tenant = await signUp(t, { phone: a.tenantPhone, name: "Ana López" });
    const tok = { sessionToken: tenant.token };
    const me = await t.query(api.auth.me, tok);
    expect(me).toMatchObject({ isTenant: true, isLandlord: false });
    expect((await t.query(api.auth.me, { sessionToken: a.landlord.token })).isLandlord).toBe(true);

    expect((await t.query(api.charges.listForLandlord, tok)).rows).toEqual([]);
    expect(await t.query(api.bankAccounts.listMine, tok)).toEqual([]);
    await expect(t.query(api.leases.getForLandlord, { ...tok, leaseId: a.leaseId })).rejects.toThrow(
      "NO_ENCONTRADO",
    );

    const charge = await chargeForLease(t, a.leaseId);
    const attemptId = await t.run((ctx) =>
      ctx.db.insert("payment_attempts", {
        chargeId: charge._id,
        kind: "qr",
        initiatedBy: "landlord",
        amountCentavos: 1,
        numRef: charge.numRef,
        status: "pending",
        expirationSeconds: 600,
        mode: "fake",
        createdAt: Date.now(),
      }),
    );
    const stranger = await signUp(t);
    await expect(
      t.mutation(api.devtools.simulatePayment, { sessionToken: stranger.token, attemptId }),
    ).rejects.toThrow("NO_ENCONTRADO");
  });

  test("a tenant sees the rentals they pay, without the landlord's phone or CLABE", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { rentCentavos: 1_250_000, dueDay: 5 });
    const tenant = await signUp(t, { phone: a.tenantPhone, name: "Ana López" });
    const rentals = await t.query(api.charges.listForTenant, { sessionToken: tenant.token });
    expect(rentals).toHaveLength(1);
    expect(rentals[0]).toMatchObject({
      leaseId: a.leaseId,
      unitLabel: "Depto 3",
      landlordName: "Roberto",
      rentCentavos: 1_250_000,
      dueDay: 5,
    });
    expect(rentals[0].charges.length).toBeGreaterThan(0);
    const json = JSON.stringify(rentals);
    expect(json).not.toContain(a.landlord.phone);
    expect(json).not.toMatch(/clabe/i);

    expect(await t.query(api.charges.listForTenant, { sessionToken: a.landlord.token })).toEqual([]);
    const stranger = await signUp(t);
    expect(await t.query(api.charges.listForTenant, { sessionToken: stranger.token })).toEqual([]);

    await t.mutation(api.leases.end, { sessionToken: a.landlord.token, leaseId: a.leaseId });
    const ended = await t.query(api.charges.listForTenant, { sessionToken: tenant.token });
    expect(ended).toHaveLength(1);
    expect(ended[0]).toMatchObject({ leaseId: a.leaseId, status: "ended" });
  });

  test("landlord rows never carry score data", async () => {
    const t = setup();
    const a = await landlordWithLease(t);
    const result = await t.query(api.charges.listForLandlord, { sessionToken: a.landlord.token });
    expect(result.rows).toHaveLength(1);
    expect(JSON.stringify(result)).not.toMatch(/score/i);
  });
});
