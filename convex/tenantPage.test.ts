import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import { chargeForLease, landlordWithLease, routeFetchToTest, setup, type TestConvex } from "./test.helpers";

const NOW = Date.UTC(2026, 10, 17, 18, 0, 0);

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(NOW);
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

async function runNow(t: TestConvex) {
  vi.advanceTimersByTime(2_000);
  await t.finishInProgressScheduledFunctions();
}

async function linkToken(t: TestConvex, leaseId: Id<"leases">) {
  return await t.run(async (ctx) => {
    const links = await ctx.db.query("tenant_links").collect();
    return links.find((l) => l.leaseId === leaseId && l.revokedAt === undefined)!.token;
  });
}

async function withLink(t: TestConvex, opts: Parameters<typeof landlordWithLease>[1] = {}) {
  const a = await landlordWithLease(t, opts);
  return { ...a, token: await linkToken(t, a.leaseId), charge: await chargeForLease(t, a.leaseId) };
}

describe("tenantPage.get", () => {
  test("first names, unit, the charge to pay and the history; nothing else", async () => {
    const t = setup();
    const a = await withLink(t, { rentCentavos: 1_250_000 });
    const page = await t.query(api.tenantPage.get, { token: a.token });
    expect(page).toEqual({
      status: "ok",
      tenantFirstName: "Ana",
      unitLabel: "Depto 3",
      landlordFirstName: "Roberto",
      leaseStatus: "active",
      rentCentavos: 1_250_000,
      dueDay: 15,
      currentCharge: {
        _id: a.charge._id,
        period: "2026-11",
        periodLabel: "noviembre 2026",
        amountCentavos: 1_250_000,
        dueDate: "2026-11-15",
        status: "scheduled",
        badge: "Pendiente",
        payable: true,
        latestAttempt: null,
      },
      unpaidCount: 1,
      extras: [],
      history: [
        {
          _id: a.charge._id,
          kind: "rent",
          period: "2026-11",
          periodLabel: "noviembre 2026",
          dueDate: "2026-11-15",
          amountCentavos: 1_250_000,
          status: "scheduled",
          badge: "Pendiente",
        },
      ],
    });
  });

  test("the current charge is the oldest unpaid one", async () => {
    const t = setup();
    const a = await withLink(t);
    await t.run((ctx) =>
      ctx.db.insert("charges", {
        leaseId: a.leaseId,
        landlordId: a.landlord.userId,
        tenantId: a.tenantId,
        period: "2026-10",
        dueDate: "2026-10-15",
        graceEndDate: "2026-10-18",
        amountCentavos: 1,
        numRef: "9999",
        status: "late",
      }),
    );
    const page = await t.query(api.tenantPage.get, { token: a.token });
    if (page.status !== "ok") throw new Error("unavailable");
    expect(page.currentCharge).toMatchObject({ period: "2026-10", badge: "Atrasado", payable: true });
    expect(page.unpaidCount).toBe(2);
    expect(page.history.map((h) => h.period)).toEqual(["2026-11", "2026-10"]);
  });

  test("unknown and revoked tokens are unavailable", async () => {
    const t = setup();
    const a = await withLink(t);
    expect(await t.query(api.tenantPage.get, { token: "nope" })).toEqual({ status: "unavailable" });
    expect(await t.query(api.tenantPage.get, { token: "" })).toEqual({ status: "unavailable" });
    await t.mutation(api.tenantLinks.regenerate, { sessionToken: a.landlord.token, leaseId: a.leaseId });
    expect(await t.query(api.tenantPage.get, { token: a.token })).toEqual({ status: "unavailable" });
    await expect(t.mutation(api.tenantPage.pagarPush, { token: a.token, chargeId: a.charge._id })).rejects.toThrow(
      "NO_ENCONTRADO",
    );
    await expect(t.mutation(api.tenantPage.pagarQr, { token: a.token, chargeId: a.charge._id })).rejects.toThrow(
      "NO_ENCONTRADO",
    );
  });
});

describe("paying from the web page", () => {
  test("QR: one open QR per charge, shown on the page, paid live", async () => {
    const t = setup();
    vi.stubGlobal("fetch", routeFetchToTest(t));
    const a = await withLink(t);
    const args = { token: a.token, chargeId: a.charge._id };
    const { attemptId } = await t.mutation(api.tenantPage.pagarQr, args);
    expect((await t.mutation(api.tenantPage.pagarQr, args)).attemptId).toBe(attemptId);
    await runNow(t);
    expect((await t.mutation(api.tenantPage.pagarQr, args)).attemptId).toBe(attemptId);
    const row = await t.run((ctx) => ctx.db.get(attemptId));
    expect(row).toMatchObject({ kind: "qr", status: "pending", initiatedBy: "tenant_web" });
    expect(row!.initiatedByUserId).toBeUndefined();

    const page = await t.query(api.tenantPage.get, { token: a.token });
    if (page.status !== "ok") throw new Error("unavailable");
    expect(page.currentCharge!.latestAttempt).toEqual({
      _id: attemptId,
      kind: "qr",
      status: "pending",
      expiresAt: row!.expiresAt,
      qrString: row!.qrString,
    });
    const view = await t.query(api.tenantPage.attempt, { token: a.token, attemptId });
    expect(view).toEqual({
      _id: attemptId,
      kind: "qr",
      status: "pending",
      qrString: row!.qrString,
      expiresAt: row!.expiresAt,
      amountCentavos: 1,
      chargeId: a.charge._id,
      chargeStatus: "sent",
    });

    await t.mutation(api.devtools.simulatePayment, { sessionToken: a.landlord.token, attemptId });
    await runNow(t);
    expect(await t.query(api.tenantPage.attempt, { token: a.token, attemptId })).toMatchObject({
      status: "paid",
      chargeStatus: "paid",
    });
    const paid = await t.query(api.tenantPage.get, { token: a.token });
    if (paid.status !== "ok") throw new Error("unavailable");
    expect(paid.currentCharge).toMatchObject({ status: "paid", badge: "Pagado", payable: false, paidDate: "2026-11-17" });
    expect(paid.currentCharge!.latestAttempt).toMatchObject({ status: "paid" });
    expect(paid.currentCharge!.latestAttempt!.qrString).toBeUndefined();
    await expect(t.mutation(api.tenantPage.pagarQr, args)).rejects.toThrow("YA_PAGADO");
  });

  test("push goes to the tenant row's celular; a second one is refused while open", async () => {
    const t = setup();
    const a = await withLink(t);
    const args = { token: a.token, chargeId: a.charge._id };
    const { attemptId } = await t.mutation(api.tenantPage.pagarPush, args);
    expect(await t.run((ctx) => ctx.db.get(attemptId))).toMatchObject({
      kind: "push",
      phone: a.tenantPhone,
      initiatedBy: "tenant_web",
    });
    await expect(t.mutation(api.tenantPage.pagarPush, args)).rejects.toThrow("SOLICITUD_PENDIENTE");
  });

  test("only charges and attempts of the link's lease", async () => {
    const t = setup();
    const a = await withLink(t);
    const b = await withLink(t);
    await expect(t.mutation(api.tenantPage.pagarPush, { token: a.token, chargeId: b.charge._id })).rejects.toThrow(
      "NO_ENCONTRADO",
    );
    const { attemptId } = await t.mutation(api.tenantPage.pagarQr, { token: b.token, chargeId: b.charge._id });
    expect(await t.query(api.tenantPage.attempt, { token: a.token, attemptId })).toBeNull();
    expect(await t.query(api.tenantPage.attempt, { token: "nope", attemptId })).toBeNull();
    expect(await t.query(api.tenantPage.attempt, { token: b.token, attemptId })).not.toBeNull();
  });

  test("an ended lease: charges due by the end date stay payable, later ones do not", async () => {
    const t = setup();
    const a = await withLink(t);
    // Ended with the link still valid (the landlord generated a new one after the end).
    await t.run((ctx) => ctx.db.patch(a.leaseId, { status: "ended", endDate: "2026-11-16" }));
    expect(await t.mutation(api.tenantPage.pagarPush, { token: a.token, chargeId: a.charge._id })).toHaveProperty(
      "attemptId",
    );
    const b = await withLink(t);
    await t.run((ctx) => ctx.db.patch(b.leaseId, { status: "ended", endDate: "2026-11-10" }));
    await expect(t.mutation(api.tenantPage.pagarQr, { token: b.token, chargeId: b.charge._id })).rejects.toThrow(
      "RENTA_TERMINADA",
    );
    const page = await t.query(api.tenantPage.get, { token: b.token });
    expect(page).toMatchObject({ status: "ok", unpaidCount: 0, currentCharge: { payable: false } });
  });

  test("CUENTA_NO_VALIDA when the landlord's account is not ACTIVE", async () => {
    const t = setup();
    const a = await withLink(t);
    await t.run((ctx) => ctx.db.patch(a.bankAccountId, { status: "PENDING" }));
    await expect(t.mutation(api.tenantPage.pagarQr, { token: a.token, chargeId: a.charge._id })).rejects.toThrow(
      "CUENTA_NO_VALIDA",
    );
  });
});
