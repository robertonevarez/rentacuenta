import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api } from "./_generated/api";
import type { Doc, Id } from "./_generated/dataModel";
import type { MutationCtx } from "./_generated/server";
import { ensureCharge } from "./lib/charges";
import { landlordWithLease, setup, signUp, type TestConvex } from "./test.helpers";

// 2026-11-17, noon in Mexico City.
const NOW = Date.UTC(2026, 10, 17, 18, 0, 0);

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(NOW);
});
afterEach(() => {
  vi.useRealTimers();
});

/** Backdates the lease to `startDate` and adds its rent charge for each period; returns them by period. */
async function backfill(t: TestConvex, leaseId: Id<"leases">, startDate: string, periods: string[]) {
  return await t.run(async (ctx) => {
    await ctx.db.patch(leaseId, { startDate });
    const lease = (await ctx.db.get(leaseId))!;
    for (const period of periods) await ensureCharge(ctx as unknown as MutationCtx, lease, period);
    const charges = await ctx.db
      .query("charges")
      .withIndex("by_lease_period", (q) => q.eq("leaseId", leaseId))
      .collect();
    return Object.fromEntries(charges.map((c) => [c.period, c._id])) as Record<string, Id<"charges">>;
  });
}

async function patchCharge(t: TestConvex, id: Id<"charges">, fields: Partial<Doc<"charges">>) {
  await t.run(async (ctx) => {
    await ctx.db.patch(id, fields);
  });
}

const paidCodi = { status: "paid" as const, paidVia: "codi" as const, paidDate: "2026-01-15" };
const paidDeclared = { status: "paid" as const, paidVia: "declared" as const, paidDate: "2026-01-15" };

describe("charges.historyForLandlord", () => {
  test("adds up rent and extras per month by the month they were due, newest first", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { rentCentavos: 1_000_000 });
    const tok = { sessionToken: a.landlord.token };
    const ids = await backfill(t, a.leaseId, "2026-08-01", ["2026-08", "2026-09", "2026-10"]);
    await patchCharge(t, ids["2026-08"], paidCodi);
    await patchCharge(t, ids["2026-09"], paidDeclared);
    await patchCharge(t, ids["2026-10"], { status: "late" });
    // Due in October, paid in November: it still belongs to October.
    const water = await t.mutation(api.charges.createExtra, {
      ...tok,
      leaseId: a.leaseId,
      category: "water",
      amountCentavos: 35_000,
      dueDate: "2026-10-20",
    });
    await patchCharge(t, water, { ...paidCodi, paidDate: "2026-11-02" });
    // An extra dated next month is not history yet.
    await t.mutation(api.charges.createExtra, {
      ...tok,
      leaseId: a.leaseId,
      category: "gas",
      amountCentavos: 20_000,
      dueDate: "2026-12-05",
    });

    const history = await t.query(api.charges.historyForLandlord, tok);
    expect(history.period).toBe("2026-11");
    expect(history.months).toEqual([
      { period: "2026-11", collectedCentavos: 0, dueCentavos: 1_000_000, chargeCount: 1, paidCount: 0, lateCount: 0 },
      { period: "2026-10", collectedCentavos: 35_000, dueCentavos: 1_035_000, chargeCount: 2, paidCount: 1, lateCount: 1 },
      { period: "2026-09", collectedCentavos: 1_000_000, dueCentavos: 1_000_000, chargeCount: 1, paidCount: 1, lateCount: 0 },
      { period: "2026-08", collectedCentavos: 1_000_000, dueCentavos: 1_000_000, chargeCount: 1, paidCount: 1, lateCount: 0 },
    ]);
    expect(history.years).toEqual([{ year: "2026", collectedCentavos: 2_035_000, dueCentavos: 4_035_000 }]);

    // The month's rows add up to its line, rent and extra alike, without Cobros' earlier unpaid months.
    const october = await t.query(api.charges.listForLandlordMonth, { ...tok, period: "2026-10" });
    expect(october.rows.map((r) => [r.kind, r.status, r.amountCentavos])).toEqual([
      ["rent", "late", 1_000_000],
      ["extra", "paid", 35_000],
    ]);
    const november = await t.query(api.charges.listForLandlordMonth, { ...tok, period: "2026-11" });
    expect(november.rows).toHaveLength(1);
    expect(november).not.toHaveProperty("overdue");
  });

  test("months across a year boundary get one total per year", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { rentCentavos: 500_000 });
    const ids = await backfill(t, a.leaseId, "2025-11-01", ["2025-11", "2025-12", "2026-01"]);
    for (const period of ["2025-11", "2025-12", "2026-01"]) await patchCharge(t, ids[period], paidCodi);
    await patchCharge(t, ids["2025-12"], { status: "late", paidVia: undefined, paidDate: undefined });

    const history = await t.query(api.charges.historyForLandlord, { sessionToken: a.landlord.token });
    expect(history.months.map((m) => m.period)).toEqual(["2026-11", "2026-01", "2025-12", "2025-11"]);
    expect(history.years).toEqual([
      { year: "2026", collectedCentavos: 500_000, dueCentavos: 1_000_000 },
      { year: "2025", collectedCentavos: 500_000, dueCentavos: 1_000_000 },
    ]);
  });

  test("ended rentals and tenants that are gone stay in the history", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { rentCentavos: 800_000 });
    const ids = await backfill(t, a.leaseId, "2026-09-01", ["2026-09", "2026-10"]);
    await patchCharge(t, ids["2026-09"], paidCodi);
    await t.run(async (ctx) => {
      await ctx.db.delete(ids["2026-11"]);
      await ctx.db.patch(a.leaseId, { status: "ended", endDate: "2026-10-31" });
      await ctx.db.delete(a.tenantId);
    });
    const tok = { sessionToken: a.landlord.token };
    const history = await t.query(api.charges.historyForLandlord, tok);
    expect(history.months.map((m) => [m.period, m.collectedCentavos, m.dueCentavos])).toEqual([
      ["2026-10", 0, 800_000],
      ["2026-09", 800_000, 800_000],
    ]);
    const october = await t.query(api.charges.listForLandlordMonth, { ...tok, period: "2026-10" });
    expect(october.rows.map((r) => [r.tenantName, r.leaseEnded])).toEqual([["", true]]);
    const cobros = await t.query(api.charges.listForLandlord, tok);
    expect(cobros.hasHistory).toBe(true);
  });

  test("only what the landlord collects: rentals they pay as a tenant are left out", async () => {
    const t = setup();
    const roberto = await landlordWithLease(t, { rentCentavos: 1_000_000 });
    // María collects a rent from Roberto.
    const maria = await landlordWithLease(t, { rentCentavos: 700_000, tenantPhone: roberto.landlord.phone });
    await backfill(t, maria.leaseId, "2026-09-01", ["2026-09", "2026-10"]);

    const history = await t.query(api.charges.historyForLandlord, { sessionToken: roberto.landlord.token });
    expect(history.months.map((m) => [m.period, m.dueCentavos])).toEqual([["2026-11", 1_000_000]]);
    const october = await t.query(api.charges.listForLandlordMonth, {
      sessionToken: roberto.landlord.token,
      period: "2026-10",
    });
    expect(october.rows).toEqual([]);
    const mine = await t.query(api.charges.historyForLandlord, { sessionToken: maria.landlord.token });
    expect(mine.months.map((m) => m.period)).toEqual(["2026-11", "2026-10", "2026-09"]);
  });

  test("Cobros says whether there is a month to look back on", async () => {
    const t = setup();
    const a = await landlordWithLease(t);
    const tok = { sessionToken: a.landlord.token };
    expect((await t.query(api.charges.listForLandlord, tok)).hasHistory).toBe(false);
    await backfill(t, a.leaseId, "2026-10-01", ["2026-10"]);
    expect((await t.query(api.charges.listForLandlord, tok)).hasHistory).toBe(true);
  });

  test("needs a session, and each landlord sees only their own", async () => {
    const t = setup();
    const a = await landlordWithLease(t);
    await backfill(t, a.leaseId, "2026-10-01", ["2026-10"]);
    await expect(t.query(api.charges.historyForLandlord, { sessionToken: "nope" })).rejects.toThrow("NO_AUTORIZADO");
    await expect(
      t.query(api.charges.listForLandlordMonth, { sessionToken: "nope", period: "2026-10" }),
    ).rejects.toThrow("NO_AUTORIZADO");
    await expect(
      t.query(api.charges.listForLandlordMonth, { sessionToken: a.landlord.token, period: "octubre" }),
    ).rejects.toThrow("DATOS_INVALIDOS");

    const stranger = await signUp(t, { name: "Otra" });
    const history = await t.query(api.charges.historyForLandlord, { sessionToken: stranger.token });
    expect(history.months).toEqual([]);
    expect(history.years).toEqual([]);
    const month = await t.query(api.charges.listForLandlordMonth, { sessionToken: stranger.token, period: "2026-10" });
    expect(month.rows).toEqual([]);
  });
});
