import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import { VALID_CLABE, nextPhone, setup, signUp, type TestConvex } from "./test.helpers";

const NOW = Date.UTC(2026, 10, 17, 18, 0, 0);
const DAY = 86_400_000;

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(NOW);
});
afterEach(() => {
  vi.useRealTimers();
});

async function activeAccount(t: TestConvex, sessionToken: string) {
  const bankAccountId = await t.mutation(api.bankAccounts.register, {
    sessionToken,
    alias: "BBVA",
    holderName: "Carlos Ramírez",
    clabe: VALID_CLABE,
    entity: "PERSON",
  });
  await t.run((ctx) => ctx.db.patch(bankAccountId, { status: "ACTIVE", peyBankAccountId: `fake_${bankAccountId}` }));
  return bankAccountId;
}

/** Ana invites the landlord's celular for Depto 3, $12,500 on the 20th, from today. */
async function invited(t: TestConvex, overrides: { dueDay?: number; startDate?: string } = {}) {
  const tenant = await signUp(t, { name: "Ana López" });
  const landlordPhone = nextPhone();
  const created = await t.mutation(api.invites.create, {
    sessionToken: tenant.token,
    landlordPhone: `+52 ${landlordPhone}`,
    landlordName: " Carlos ",
    unitLabel: " Depto 3 ",
    rentCentavos: 1_250_000,
    dueDay: overrides.dueDay ?? 20,
    startDate: overrides.startDate ?? "2026-11-17",
  });
  return { tenant, landlordPhone, ...created };
}

describe("invites.create", () => {
  test("stores a pending invite for 14 days with a public URL", async () => {
    const t = setup();
    const i = await invited(t);
    expect(i.url).toBe(`https://rentacuenta.com/i/${i.token}`);
    const row = await t.run((ctx) => ctx.db.get(i.inviteId));
    expect(row).toMatchObject({
      fromUserId: i.tenant.userId,
      landlordPhone: i.landlordPhone,
      landlordName: "Carlos",
      unitLabel: "Depto 3",
      status: "pending",
    });
    expect(i.expiresAt).toBe(row!.createdAt + 14 * DAY);
    expect(await t.query(api.invites.getPublic, { token: i.token })).toEqual({
      status: "pending",
      fromFirstName: "Ana",
      unitLabel: "Depto 3",
      expiresAt: i.expiresAt,
    });
    const mine = await t.query(api.invites.listMine, { sessionToken: i.tenant.token });
    expect(mine).toHaveLength(1);
    expect(mine[0]).toMatchObject({ _id: i.inviteId, status: "pending", url: i.url, landlordPhone: i.landlordPhone });
  });

  test("auth.me counts the caller's sent invites, pending only while open", async () => {
    const t = setup();
    const i = await invited(t);
    expect(await t.query(api.auth.me, { sessionToken: i.tenant.token })).toMatchObject({
      sentInvitesTotal: 1,
      sentInvitesPending: 1,
    });
    const second = await t.mutation(api.invites.create, {
      sessionToken: i.tenant.token,
      landlordPhone: nextPhone(),
      unitLabel: "Casa",
      rentCentavos: 900_000,
      dueDay: 20,
      startDate: "2026-11-17",
    });
    await t.mutation(api.invites.revoke, { sessionToken: i.tenant.token, inviteId: second.inviteId });
    expect(await t.query(api.auth.me, { sessionToken: i.tenant.token })).toMatchObject({
      sentInvitesTotal: 2,
      sentInvitesPending: 1,
    });
    vi.setSystemTime(NOW + 15 * DAY);
    expect(await t.query(api.auth.me, { sessionToken: i.tenant.token })).toMatchObject({
      sentInvitesTotal: 2,
      sentInvitesPending: 0,
    });
    const stranger = await signUp(t);
    expect(await t.query(api.auth.me, { sessionToken: stranger.token })).toMatchObject({
      sentInvitesTotal: 0,
      sentInvitesPending: 0,
    });
  });

  test("refusals", async () => {
    const t = setup();
    const tenant = await signUp(t);
    const base = {
      sessionToken: tenant.token,
      landlordPhone: nextPhone(),
      unitLabel: "Depto 3",
      rentCentavos: 1_250_000,
      dueDay: 20,
      startDate: "2026-11-17",
    };
    await expect(t.mutation(api.invites.create, { ...base, landlordPhone: "123" })).rejects.toThrow("TELEFONO_INVALIDO");
    await expect(t.mutation(api.invites.create, { ...base, landlordPhone: tenant.phone })).rejects.toThrow(
      "TELEFONO_PROPIO",
    );
    for (const bad of [
      { unitLabel: "  " },
      { rentCentavos: 0 },
      { rentCentavos: 10.5 },
      { dueDay: 32 },
      { startDate: "2026-11-16" },
      { startDate: "2028-01-01" },
      // The 10th has passed this month, so the earliest start is December 1st.
      { dueDay: 10, startDate: "2026-11-17" },
    ]) {
      await expect(t.mutation(api.invites.create, { ...base, ...bad }), JSON.stringify(bad)).rejects.toThrow(
        "DATOS_INVALIDOS",
      );
    }
    expect(await t.mutation(api.invites.create, { ...base, dueDay: 10, startDate: "2026-12-01" })).toHaveProperty(
      "inviteId",
    );
  });
});

describe("the landlord's side", () => {
  test("listForMe and auth.me show pending invites to my celular only", async () => {
    const t = setup();
    const i = await invited(t);
    const landlord = await signUp(t, { phone: i.landlordPhone, name: "Carlos Ramírez" });
    const list = await t.query(api.invites.listForMe, { sessionToken: landlord.token });
    expect(list).toEqual([
      {
        _id: i.inviteId,
        fromName: "Ana López",
        fromPhone: i.tenant.phone,
        unitLabel: "Depto 3",
        rentCentavos: 1_250_000,
        dueDay: 20,
        startDate: "2026-11-17",
        createdAt: expect.any(Number),
        expiresAt: i.expiresAt,
      },
    ]);
    expect((await t.query(api.auth.me, { sessionToken: landlord.token })).pendingInvites).toHaveLength(1);
    const stranger = await signUp(t);
    expect(await t.query(api.invites.listForMe, { sessionToken: stranger.token })).toEqual([]);
  });

  test("accept creates the unit, linked tenant, lease, tenant link and first charge in one go", async () => {
    const t = setup();
    const i = await invited(t);
    const landlord = await signUp(t, { phone: i.landlordPhone, name: "Carlos Ramírez" });
    const bankAccountId = await activeAccount(t, landlord.token);
    const stranger = await signUp(t);
    await expect(
      t.mutation(api.invites.accept, { sessionToken: stranger.token, inviteId: i.inviteId, bankAccountId }),
    ).rejects.toThrow("NO_ENCONTRADO");

    const result = await t.mutation(api.invites.accept, { sessionToken: landlord.token, inviteId: i.inviteId, bankAccountId });
    const data = await t.run(async (ctx) => ({
      invite: await ctx.db.get(i.inviteId),
      unit: await ctx.db.get(result.unitId),
      tenant: await ctx.db.get(result.tenantId),
      lease: await ctx.db.get(result.leaseId),
      links: await ctx.db.query("tenant_links").collect(),
      charges: await ctx.db.query("charges").collect(),
    }));
    expect(data.invite).toMatchObject({ status: "accepted", acceptedByUserId: landlord.userId, leaseId: result.leaseId });
    expect(data.unit).toMatchObject({ landlordId: landlord.userId, label: "Depto 3" });
    expect(data.tenant).toMatchObject({
      landlordId: landlord.userId,
      name: "Ana López",
      phone: i.tenant.phone,
      userId: i.tenant.userId,
    });
    expect(data.lease).toMatchObject({
      landlordId: landlord.userId,
      bankAccountId,
      rentCentavos: 1_250_000,
      dueDay: 20,
      startDate: "2026-11-17",
      status: "active",
      createdFrom: "invite",
    });
    expect(data.links).toHaveLength(1);
    expect(data.charges).toHaveLength(1);
    expect(data.charges[0]).toMatchObject({ period: "2026-11", dueDate: "2026-11-20", status: "scheduled" });

    const rentals = await t.query(api.charges.listForTenant, { sessionToken: i.tenant.token });
    expect(rentals[0]).toMatchObject({ unitLabel: "Depto 3", landlordName: "Carlos Ramírez" });
    expect((await t.query(api.invites.listMine, { sessionToken: i.tenant.token }))[0].status).toBe("accepted");
    expect(await t.query(api.invites.getPublic, { token: i.token })).toMatchObject({ status: "accepted" });
    await expect(
      t.mutation(api.invites.accept, { sessionToken: landlord.token, inviteId: i.inviteId, bankAccountId }),
    ).rejects.toThrow("INVITACION_NO_DISPONIBLE");
    expect(await t.query(api.invites.listForMe, { sessionToken: landlord.token })).toEqual([]);
  });

  test("accept moves a start date that has passed and reuses the landlord's tenant row", async () => {
    const t = setup();
    const i = await invited(t, { dueDay: 18, startDate: "2026-11-17" });
    const landlord = await signUp(t, { phone: i.landlordPhone });
    const bankAccountId = await activeAccount(t, landlord.token);
    const existing = await t.mutation(api.tenants.create, { sessionToken: landlord.token, name: "Ana", phone: i.tenant.phone });
    vi.setSystemTime(NOW + 2 * DAY);
    await t.mutation(internal.appState.setToday, { date: "2026-11-19" });
    const result = await t.mutation(api.invites.accept, { sessionToken: landlord.token, inviteId: i.inviteId, bankAccountId });
    expect(result.tenantId).toBe(existing);
    const lease = await t.run((ctx) => ctx.db.get(result.leaseId));
    // The 18th has passed on the 19th: the lease starts on December 1st and November is not charged.
    expect(lease!.startDate).toBe("2026-12-01");
    expect(await t.run((ctx) => ctx.db.query("charges").collect())).toHaveLength(0);
  });

  test("an account that is not usable is refused", async () => {
    const t = setup();
    const i = await invited(t);
    const landlord = await signUp(t, { phone: i.landlordPhone });
    const bankAccountId = await activeAccount(t, landlord.token);
    await t.run((ctx) => ctx.db.patch(bankAccountId, { status: "ERROR" }));
    await expect(
      t.mutation(api.invites.accept, { sessionToken: landlord.token, inviteId: i.inviteId, bankAccountId }),
    ).rejects.toThrow("CUENTA_NO_VALIDA");
    expect((await t.run((ctx) => ctx.db.get(i.inviteId)))!.status).toBe("pending");
  });

  test("decline", async () => {
    const t = setup();
    const i = await invited(t);
    const landlord = await signUp(t, { phone: i.landlordPhone });
    await t.mutation(api.invites.decline, { sessionToken: landlord.token, inviteId: i.inviteId });
    expect((await t.run((ctx) => ctx.db.get(i.inviteId)))!.status).toBe("declined");
    expect(await t.query(api.invites.getPublic, { token: i.token })).toMatchObject({ status: "declined" });
    await expect(t.mutation(api.invites.decline, { sessionToken: landlord.token, inviteId: i.inviteId })).rejects.toThrow(
      "INVITACION_NO_DISPONIBLE",
    );
  });
});

describe("revoke and expiry", () => {
  test("the tenant revokes; the page and the landlord no longer see it", async () => {
    const t = setup();
    const i = await invited(t);
    const landlord = await signUp(t, { phone: i.landlordPhone });
    await expect(t.mutation(api.invites.revoke, { sessionToken: landlord.token, inviteId: i.inviteId })).rejects.toThrow(
      "NO_ENCONTRADO",
    );
    await t.mutation(api.invites.revoke, { sessionToken: i.tenant.token, inviteId: i.inviteId });
    await t.mutation(api.invites.revoke, { sessionToken: i.tenant.token, inviteId: i.inviteId });
    expect(await t.query(api.invites.getPublic, { token: i.token })).toEqual({ status: "unavailable" });
    expect(await t.query(api.invites.listForMe, { sessionToken: landlord.token })).toEqual([]);
    await expect(t.mutation(api.invites.decline, { sessionToken: landlord.token, inviteId: i.inviteId })).rejects.toThrow(
      "INVITACION_NO_DISPONIBLE",
    );
  });

  test("after 14 days it reads as expired before the midnight job writes it", async () => {
    const t = setup();
    const i = await invited(t);
    const landlord = await signUp(t, { phone: i.landlordPhone });
    const bankAccountId = await activeAccount(t, landlord.token);
    vi.setSystemTime(i.expiresAt);
    expect(await t.query(api.invites.getPublic, { token: i.token })).toEqual({ status: "unavailable" });
    expect(await t.query(api.invites.listForMe, { sessionToken: landlord.token })).toEqual([]);
    expect((await t.query(api.invites.listMine, { sessionToken: i.tenant.token }))[0].status).toBe("expired");
    await expect(
      t.mutation(api.invites.accept, { sessionToken: landlord.token, inviteId: i.inviteId, bankAccountId }),
    ).rejects.toThrow("INVITACION_NO_DISPONIBLE");
    await expect(t.mutation(api.invites.revoke, { sessionToken: i.tenant.token, inviteId: i.inviteId })).rejects.toThrow(
      "INVITACION_NO_DISPONIBLE",
    );
    expect((await t.run((ctx) => ctx.db.get(i.inviteId)))!.status).toBe("pending");
    await t.mutation(internal.jobs.midnight, {});
    expect((await t.run((ctx) => ctx.db.get(i.inviteId)))!.status).toBe("expired");
  });

  test("an unknown token is unavailable", async () => {
    const t = setup();
    expect(await t.query(api.invites.getPublic, { token: "nope" })).toEqual({ status: "unavailable" });
  });
});
