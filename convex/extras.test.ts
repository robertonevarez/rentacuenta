import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import type { MutationCtx } from "./_generated/server";
import { DEMO_LANDLORD, DEMO_TENANTS } from "./demo";
import { ensureCharge, syncCurrentCharge } from "./lib/charges";
import { conceptFor, conceptForCharge } from "./lib/payments";
import { paymentPayload } from "./pey/fake";
import {
  chargeForLease,
  landlordWithLease,
  postWebhook,
  routeFetchToTest,
  setup,
  signIn,
  signUp,
  type TestConvex,
} from "./test.helpers";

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

const chargeRow = (t: TestConvex, id: Id<"charges">) => t.run((ctx) => ctx.db.get(id));
const attemptsOf = (t: TestConvex, chargeId: Id<"charges">) =>
  t.run((ctx) =>
    ctx.db
      .query("payment_attempts")
      .withIndex("by_charge", (q) => q.eq("chargeId", chargeId))
      .collect(),
  );

async function withTenant(t: TestConvex, opts: Parameters<typeof landlordWithLease>[1] = {}) {
  const a = await landlordWithLease(t, opts);
  const tenant = await signUp(t, { phone: a.tenantPhone, name: "Ana López" });
  return { ...a, tenant, rent: await chargeForLease(t, a.leaseId) };
}

async function createWater(t: TestConvex, a: { landlord: { token: string }; leaseId: Id<"leases"> }, dueDate = "2026-11-20") {
  return await t.mutation(api.charges.createExtra, {
    sessionToken: a.landlord.token,
    leaseId: a.leaseId,
    category: "water",
    amountCentavos: 35_000,
    dueDate,
  });
}

describe("charges.createExtra", () => {
  test("stores an extra with its own numRef, label and period", async () => {
    const t = setup();
    const a = await withTenant(t);
    const id = await createWater(t, a);
    const extra = await chargeRow(t, id);
    expect(extra).toMatchObject({
      kind: "extra",
      category: "water",
      label: "Agua",
      period: "2026-11",
      dueDate: "2026-11-20",
      graceEndDate: "2026-11-23",
      amountCentavos: 35_000,
      status: "scheduled",
      leaseId: a.leaseId,
      tenantId: a.tenantId,
    });
    expect(extra!.numRef).not.toBe(a.rent.numRef);

    const other = await t.mutation(api.charges.createExtra, {
      sessionToken: a.landlord.token,
      leaseId: a.leaseId,
      category: "other",
      label: "  Reparación   de  boiler ",
      amountCentavos: 120_000,
      dueDate: "2026-11-17",
    });
    expect(await chargeRow(t, other)).toMatchObject({ category: "other", label: "Reparación de boiler" });
  });

  test("a back-dated extra past its grace reads Atrasado right away", async () => {
    const t = setup();
    const a = await withTenant(t);
    const id = await createWater(t, a, "2026-11-01");
    expect(await chargeRow(t, id)).toMatchObject({ status: "late", period: "2026-11" });
  });

  test("only the lease's landlord may create one", async () => {
    const t = setup();
    const a = await withTenant(t);
    const stranger = await landlordWithLease(t);
    const args = { leaseId: a.leaseId, category: "gas" as const, amountCentavos: 10_000, dueDate: "2026-11-20" };
    await expect(t.mutation(api.charges.createExtra, { ...args, sessionToken: stranger.landlord.token })).rejects.toThrow(
      "NO_ENCONTRADO",
    );
    await expect(t.mutation(api.charges.createExtra, { ...args, sessionToken: a.tenant.token })).rejects.toThrow(
      "NO_ENCONTRADO",
    );
    await expect(t.mutation(api.charges.createExtra, { ...args, sessionToken: "nope" })).rejects.toThrow("NO_AUTORIZADO");
  });

  test("validates amount, label and date", async () => {
    const t = setup();
    const a = await withTenant(t);
    const base = {
      sessionToken: a.landlord.token,
      leaseId: a.leaseId,
      category: "maintenance" as const,
      amountCentavos: 50_000,
      dueDate: "2026-11-20",
    };
    const bad = [
      { amountCentavos: 0 },
      { amountCentavos: 12.5 },
      { amountCentavos: 100_000_001 },
      { dueDate: "2026-02-30" },
      { dueDate: "mañana" },
      { dueDate: "2028-01-01" },
      { category: "other" as const },
      { category: "other" as const, label: "   " },
      { category: "other" as const, label: "x".repeat(25) },
    ];
    for (const change of bad) {
      await expect(t.mutation(api.charges.createExtra, { ...base, ...change }), JSON.stringify(change)).rejects.toThrow(
        "DATOS_INVALIDOS",
      );
    }
    await t.run((ctx) => ctx.db.patch(a.leaseId, { endDate: "2026-11-30" }));
    await expect(t.mutation(api.charges.createExtra, { ...base, dueDate: "2026-12-01" })).rejects.toThrow("DATOS_INVALIDOS");
    await t.run((ctx) => ctx.db.patch(a.leaseId, { status: "ended" }));
    await expect(t.mutation(api.charges.createExtra, base)).rejects.toThrow("RENTA_TERMINADA");
  });
});

describe("charges.deleteExtra", () => {
  test("deletes an unpaid extra with no request out, and its closed requests", async () => {
    const t = setup();
    vi.stubGlobal("fetch", routeFetchToTest(t));
    const a = await withTenant(t);
    const id = await createWater(t, a);
    await t.mutation(api.payments.cobrarAhora, { sessionToken: a.landlord.token, chargeId: id, kind: "push" });
    await runNow(t);
    const [attempt] = await attemptsOf(t, id);
    await t.run((ctx) => ctx.db.patch(attempt._id, { status: "expired" }));
    await t.mutation(api.charges.deleteExtra, { sessionToken: a.landlord.token, chargeId: id });
    expect(await chargeRow(t, id)).toBeNull();
    expect(await attemptsOf(t, id)).toHaveLength(0);
  });

  test("refused for someone else, for rent, while a request is open and once paid", async () => {
    const t = setup();
    vi.stubGlobal("fetch", routeFetchToTest(t));
    const a = await withTenant(t);
    const id = await createWater(t, a);
    const stranger = await landlordWithLease(t);
    const del = (sessionToken: string, chargeId: Id<"charges"> = id) =>
      t.mutation(api.charges.deleteExtra, { sessionToken, chargeId });
    await expect(del(stranger.landlord.token)).rejects.toThrow("NO_ENCONTRADO");
    await expect(del(a.tenant.token)).rejects.toThrow("NO_ENCONTRADO");
    await expect(del(a.landlord.token, a.rent._id)).rejects.toThrow("DATOS_INVALIDOS");

    const { attemptId } = await t.mutation(api.payments.cobrarAhora, {
      sessionToken: a.landlord.token,
      chargeId: id,
      kind: "push",
    });
    await expect(del(a.landlord.token)).rejects.toThrow("SOLICITUD_PENDIENTE");
    await runNow(t);
    await expect(del(a.landlord.token)).rejects.toThrow("SOLICITUD_PENDIENTE");
    await t.mutation(api.devtools.simulatePayment, { sessionToken: a.landlord.token, attemptId });
    await runNow(t);
    await expect(del(a.landlord.token)).rejects.toThrow("YA_PAGADO");

    const declaredId = await createWater(t, a, "2026-11-25");
    await t.mutation(api.declared.declare, {
      sessionToken: a.landlord.token,
      chargeId: declaredId,
      paidDate: "2026-11-17",
      method: "efectivo",
    });
    await expect(del(a.landlord.token, declaredId)).rejects.toThrow("YA_PAGADO");
    expect(await chargeRow(t, id)).toMatchObject({ status: "paid" });
  });
});

describe("extras never touch the monthly rent", () => {
  test("ensureCharge still creates the month's rent when an extra is due that month", async () => {
    const t = setup();
    const a = await withTenant(t);
    await createWater(t, a, "2026-12-05");
    const created = await t.run(async (ctx) => {
      const lease = (await ctx.db.get(a.leaseId))!;
      const first = await ensureCharge(ctx as unknown as MutationCtx, lease, "2026-12");
      const second = await ensureCharge(ctx as unknown as MutationCtx, lease, "2026-12");
      return { first, second };
    });
    expect(created.first).not.toBeNull();
    expect(created.second).toBeNull();
    const december = await t.run((ctx) =>
      ctx.db
        .query("charges")
        .withIndex("by_lease_period", (q) => q.eq("leaseId", a.leaseId).eq("period", "2026-12"))
        .collect(),
    );
    expect(december.map((c) => c.kind ?? "rent").sort()).toEqual(["extra", "rent"]);
  });

  test("syncCurrentCharge re-derives the rent, not the extra due the same month", async () => {
    const t = setup();
    const a = await withTenant(t);
    const extraId = await createWater(t, a);
    await t.run(async (ctx) => {
      await ctx.db.patch(a.leaseId, { rentCentavos: 900_000 });
      await syncCurrentCharge(ctx as unknown as MutationCtx, (await ctx.db.get(a.leaseId))!, "2026-11-17");
    });
    expect((await chargeRow(t, a.rent._id))!.amountCentavos).toBe(900_000);
    expect((await chargeRow(t, extraId))!.amountCentavos).toBe(35_000);
  });
});

describe("jobs", () => {
  test("08:07 never sends a push for an extra, due today or at the end of its grace", async () => {
    const t = setup();
    const a = await withTenant(t);
    const today = await createWater(t, a, "2026-11-17");
    const reminder = await createWater(t, a, "2026-11-14");
    const result = await t.mutation(internal.jobs.morningPushes, {});
    expect(result).toMatchObject({ dueCandidates: 0, reminderCandidates: 0, sent: 0 });
    expect(await attemptsOf(t, today)).toHaveLength(0);
    expect(await attemptsOf(t, reminder)).toHaveLength(0);
    expect((await chargeRow(t, today))!.autoDuePushAt).toBeUndefined();
    expect((await chargeRow(t, reminder))!.autoReminderPushAt).toBeUndefined();
  });

  test("midnight marks an overdue extra Atrasado and requests nothing", async () => {
    const t = setup();
    const a = await withTenant(t);
    const id = await t.run((ctx) =>
      ctx.db.insert("charges", {
        leaseId: a.leaseId,
        landlordId: a.landlord.userId,
        tenantId: a.tenantId,
        kind: "extra",
        category: "electricity",
        label: "Luz",
        period: "2026-11",
        dueDate: "2026-11-02",
        graceEndDate: "2026-11-05",
        amountCentavos: 40_000,
        numRef: "88888",
        status: "scheduled",
      }),
    );
    await t.mutation(internal.jobs.midnight, {});
    expect(await chargeRow(t, id)).toMatchObject({ status: "late" });
    expect(await attemptsOf(t, id)).toHaveLength(0);
  });
});

describe("paying an extra through CoDi", () => {
  test("its own concept: the label instead of Renta", () => {
    expect(conceptForCharge({ period: "2026-11", kind: "extra", label: "Agua" }, "Depto 3")).toBe("Agua nov 2026 Depto 3");
    expect(conceptForCharge({ period: "2026-11", kind: undefined, label: undefined }, "Depto 3")).toBe(
      "Renta nov 2026 Depto 3",
    );
    expect(conceptFor("2026-11", "Departamento 302 torre norte", "Mantenimiento").length).toBeLessThanOrEqual(40);
  });

  test("Cobrar ahora on an extra: fake Pey push, simulated payment, only the extra turns paid", async () => {
    const t = setup();
    vi.stubGlobal("fetch", routeFetchToTest(t));
    const a = await withTenant(t);
    const id = await createWater(t, a);
    const tok = { sessionToken: a.landlord.token };
    const { attemptId } = await t.mutation(api.payments.cobrarAhora, { ...tok, chargeId: id, kind: "push" });
    await runNow(t);
    expect(await t.query(api.attempts.get, { ...tok, attemptId })).toMatchObject({
      status: "pending",
      amountCentavos: 35_000,
      chargeKind: "extra",
      chargeLabel: "Agua",
    });
    await t.mutation(api.devtools.simulatePayment, { ...tok, attemptId });
    await runNow(t);
    expect(await chargeRow(t, id)).toMatchObject({ status: "paid", paidVia: "codi", paidDate: "2026-11-17" });
    expect((await chargeRow(t, a.rent._id))!.status).not.toBe("paid");
    const receipt = await t.query(api.receipts.get, { sessionToken: a.tenant.token, chargeId: id });
    expect(receipt).toMatchObject({ kind: "extra", concept: "Agua", amountCentavos: 35_000, folio: expect.stringMatching(/^RC-/) });
  });

  test("a webhook matched by the extra's numRef pays the extra", async () => {
    const t = setup();
    const a = await withTenant(t);
    const id = await createWater(t, a);
    const extra = (await chargeRow(t, id))!;
    const res = await postWebhook(
      t,
      paymentPayload({
        kind: "push",
        amountCentavos: 35_000,
        numRef: extra.numRef,
        concept: "Agua nov 2026 Depto 3",
        peyTransactionId: "tx_extra_1",
        bankAccountId: a.peyBankAccountId,
        datePaidMs: NOW,
        externalMetadata: {},
      }),
    );
    expect(res.status).toBe(200);
    expect(await chargeRow(t, id)).toMatchObject({ status: "paid", paidVia: "codi" });
    expect((await chargeRow(t, a.rent._id))!.status).not.toBe("paid");
  });
});

describe("lists", () => {
  test("rental detail, Cobros and Tu renta carry the extra with its kind and label", async () => {
    const t = setup();
    const a = await withTenant(t);
    const id = await createWater(t, a);
    const tok = { sessionToken: a.landlord.token };
    const lease = await t.query(api.charges.listForLease, { ...tok, leaseId: a.leaseId });
    expect(lease.map((c) => [c.kind, c.label])).toEqual([
      ["rent", undefined],
      ["extra", "Agua"],
    ]);
    const cobros = await t.query(api.charges.listForLandlord, tok);
    expect(cobros.rows.map((r) => [r.kind, r.label, r.badge])).toEqual([
      ["rent", undefined, "Pendiente"],
      ["extra", "Agua", "Pendiente"],
    ]);
    const detail = await t.query(api.charges.getForLandlord, { ...tok, chargeId: id });
    expect(detail).toMatchObject({ kind: "extra", category: "water", label: "Agua" });
    const [rental] = await t.query(api.charges.listForTenant, { sessionToken: a.tenant.token });
    expect(rental.charges.find((c) => c._id === id)).toMatchObject({ kind: "extra", label: "Agua", payable: true });
  });

  test("the lease's 12 rent months are not crowded out by extras", async () => {
    const t = setup();
    const a = await withTenant(t);
    await t.run(async (ctx) => {
      await ctx.db.patch(a.leaseId, { startDate: "2025-01-01" });
      const lease = (await ctx.db.get(a.leaseId))!;
      for (const period of ["2025-11", "2025-12", ...Array.from({ length: 10 }, (_, i) => `2026-${String(i + 1).padStart(2, "0")}`)]) {
        await ensureCharge(ctx as unknown as MutationCtx, lease, period);
      }
    });
    for (const day of ["2026-11-18", "2026-11-19", "2026-11-20"]) await createWater(t, a, day);
    const list = await t.query(api.charges.listForLease, { sessionToken: a.landlord.token, leaseId: a.leaseId });
    expect(list.filter((c) => c.kind === "rent")).toHaveLength(12);
    expect(list.filter((c) => c.kind === "extra").map((c) => c.dueDate)).toEqual(["2026-11-20", "2026-11-19", "2026-11-18"]);
  });
});

describe("the score never counts extras", () => {
  test("Ana's score, history and next step stay the same after extras, paid late or never", async () => {
    vi.setSystemTime(Date.UTC(2026, 10, 21, 18, 0, 0));
    const t = setup();
    vi.stubGlobal("fetch", routeFetchToTest(t));
    await t.mutation(internal.demo.seed, { demoDate: "2026-11-21" });
    const ana = await signIn(t, DEMO_TENANTS.ana.phone);
    const carlos = await signIn(t, DEMO_LANDLORD.phone);
    const before = await t.query(api.score.mine, { sessionToken: ana });
    expect(before.score).toBe(79.8);

    const anaLease = await t.run(async (ctx) => {
      const tenant = (await ctx.db
        .query("tenants")
        .withIndex("by_phone", (q) => q.eq("phone", DEMO_TENANTS.ana.phone))
        .unique())!;
      return (await ctx.db
        .query("leases")
        .withIndex("by_tenant", (q) => q.eq("tenantId", tenant._id))
        .unique())!._id;
    });
    const create = (dueDate: string) =>
      t.mutation(api.charges.createExtra, {
        sessionToken: carlos,
        leaseId: anaLease,
        category: "maintenance",
        amountCentavos: 80_000,
        dueDate,
      });
    await create("2026-10-01");
    const paidLate = await create("2026-11-01");
    const { attemptId } = await t.mutation(api.payments.cobrarAhora, { sessionToken: carlos, chargeId: paidLate, kind: "push" });
    await runNow(t);
    await t.mutation(api.devtools.simulatePayment, { sessionToken: carlos, attemptId });
    await runNow(t);
    expect(await chargeRow(t, paidLate)).toMatchObject({ status: "paid", paidVia: "codi", daysLate: 20 });

    const after = await t.query(api.score.mine, { sessionToken: ana });
    expect(after).toEqual(before);
  });
});

describe("the tenant web page", () => {
  test("lists unpaid extras under the rent, pays one, then shows it in the history", async () => {
    const t = setup();
    vi.stubGlobal("fetch", routeFetchToTest(t));
    const a = await withTenant(t);
    const id = await createWater(t, a);
    const token = await t.run(async (ctx) => (await ctx.db.query("tenant_links").collect()).find((l) => l.leaseId === a.leaseId)!.token);
    const page = await t.query(api.tenantPage.get, { token });
    if (page.status !== "ok") throw new Error("unavailable");
    expect(page.currentCharge?._id).toBe(a.rent._id);
    expect(page.unpaidCount).toBe(1);
    expect(page.extras).toEqual([
      {
        _id: id,
        label: "Agua",
        period: "2026-11",
        amountCentavos: 35_000,
        dueDate: "2026-11-20",
        status: "scheduled",
        badge: "Pendiente",
        latestAttempt: null,
      },
    ]);
    expect(page.history.map((h) => h.kind)).toEqual(["rent"]);

    const { attemptId } = await t.mutation(api.tenantPage.pagarQr, { token, chargeId: id });
    await runNow(t);
    await t.mutation(api.devtools.simulatePayment, { sessionToken: a.landlord.token, attemptId });
    await runNow(t);
    const paid = await t.query(api.tenantPage.get, { token });
    if (paid.status !== "ok") throw new Error("unavailable");
    expect(paid.extras).toEqual([]);
    expect(paid.history.map((h) => [h.kind, h.label, h.badge])).toEqual([
      ["extra", "Agua", "Pagado"],
      ["rent", undefined, "Pendiente"],
    ]);
  });
});
