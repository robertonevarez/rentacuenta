import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import { DEMO_LANDLORD, DEMO_TENANTS } from "./demo";
import { computeScore } from "./lib/score";
import { routeFetchToTest, setup, signIn, type TestConvex } from "./test.helpers";

const D = "2026-11-21";

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(Date.UTC(2026, 10, 21, 18, 0, 0));
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

async function runNow(t: TestConvex) {
  vi.advanceTimersByTime(2_000);
  await t.finishInProgressScheduledFunctions();
}

async function anaCharges(t: TestConvex) {
  return await t.run(async (ctx) => {
    const tenant = (await ctx.db
      .query("tenants")
      .withIndex("by_phone", (q) => q.eq("phone", DEMO_TENANTS.ana.phone))
      .unique())!;
    return await ctx.db
      .query("charges")
      .withIndex("by_tenant", (q) => q.eq("tenantId", tenant._id))
      .collect();
  });
}

describe("score.mine: history and next step", () => {
  test("Ana on the demo day: history ends at 79.8, and paying today makes it 83.0", async () => {
    const t = setup();
    await t.mutation(internal.demo.seed, { demoDate: D });
    const ana = await signIn(t, DEMO_TENANTS.ana.phone);
    const mine = await t.query(api.score.mine, { sessionToken: ana });
    expect(mine.score).toBe(79.8);
    expect(mine.history).toHaveLength(12);
    expect(mine.history[0]).toMatchObject({ period: "2025-11", periodLabel: "noviembre 2025" });
    expect(mine.history.at(-1)).toEqual({ period: "2026-10", periodLabel: "octubre 2026", score: 79.8, tier: "Bueno" });
    expect(mine.nextStep).toEqual({
      period: "2026-11",
      periodLabel: "noviembre 2026",
      dueDate: D,
      graceEndDate: "2026-11-24",
      amountCentavos: 1_250_000,
      scoreIfOnTime: 83,
      tierIfOnTime: "Excelente",
      scoreIfLate: 59.1,
      tierIfLate: "En construcción",
    });

    // The same numbers as running the score function with the month paid today.
    const charges = await anaCharges(t);
    const paidToday = charges.map((c) => (c.period === "2026-11" ? { ...c, status: "paid" as const, paidVia: "codi" as const, paidDate: D } : c));
    expect(computeScore(paidToday, D).score).toBe(mine.nextStep!.scoreIfOnTime);
  });

  test("after the payment: the history gains November at 83.0 and the next step is December", async () => {
    const t = setup();
    vi.stubGlobal("fetch", routeFetchToTest(t));
    await t.mutation(internal.demo.seed, { demoDate: D });
    const ana = await signIn(t, DEMO_TENANTS.ana.phone);
    const carlos = await signIn(t, DEMO_LANDLORD.phone);
    const live = (await anaCharges(t)).find((c) => c.demoLive)!;
    const { attemptId } = await t.mutation(api.payments.cobrarAhora, { sessionToken: carlos, chargeId: live._id, kind: "push" });
    await runNow(t);
    await t.mutation(api.devtools.simulatePayment, { sessionToken: carlos, attemptId });
    await runNow(t);
    const mine = await t.query(api.score.mine, { sessionToken: ana });
    expect(mine.score).toBe(83);
    expect(mine.history).toHaveLength(13);
    expect(mine.history.at(-1)).toMatchObject({ period: "2026-11", score: 83, tier: "Excelente" });
    expect(mine.history.at(-2)).toMatchObject({ period: "2026-10", score: 79.8 });
    expect(mine.nextStep).toMatchObject({ period: "2026-12", dueDate: "2026-12-21", graceEndDate: "2026-12-24" });
    const charges = await anaCharges(t);
    const december = {
      period: "2026-12",
      dueDate: "2026-12-21",
      graceEndDate: "2026-12-24",
      amountCentavos: 1_250_000,
      status: "paid" as const,
      paidVia: "codi" as const,
      paidDate: "2026-12-21",
    };
    expect(mine.nextStep!.scoreIfOnTime).toBe(computeScore([...charges, december], D).score);
  });

  test("nobody's tenant: no history, no next step", async () => {
    const t = setup();
    await t.mutation(internal.demo.seed, { demoDate: D });
    const carlos = await signIn(t, DEMO_LANDLORD.phone);
    expect(await t.query(api.score.mine, { sessionToken: carlos })).toMatchObject({
      hasRentals: false,
      score: null,
      history: [],
      nextStep: null,
    });
  });

  test("the shape: no landlord, unit, phone or ids in score.mine; the lender report is unchanged", async () => {
    const t = setup();
    await t.mutation(internal.demo.seed, { demoDate: D });
    const ana = await signIn(t, DEMO_TENANTS.ana.phone);
    const mine = await t.query(api.score.mine, { sessionToken: ana });
    expect(Object.keys(mine).sort()).toEqual(
      [
        "today",
        "hasRentals",
        "score",
        "tier",
        "monthsCounted",
        "onTimeMonths",
        "streakMonths",
        "totalDaysLate",
        "components",
        "months",
        "history",
        "nextStep",
      ].sort(),
    );
    expect(Object.keys(mine.nextStep!).sort()).toEqual(
      [
        "period",
        "periodLabel",
        "dueDate",
        "graceEndDate",
        "amountCentavos",
        "scoreIfOnTime",
        "tierIfOnTime",
        "scoreIfLate",
        "tierIfLate",
      ].sort(),
    );
    for (const point of mine.history) expect(Object.keys(point).sort()).toEqual(["period", "periodLabel", "score", "tier"]);
    const text = JSON.stringify(mine);
    for (const leak of ["Carlos", DEMO_LANDLORD.phone, DEMO_TENANTS.ana.phone, "Depto", "clabe", "_id"]) {
      expect(text).not.toContain(leak);
    }
    const links = (await t.query(internal.demo.links, {}))!;
    const report = await t.query(api.reports.byToken, { token: links.shareToken! });
    expect(report).not.toHaveProperty("history");
    expect(report).not.toHaveProperty("nextStep");
  });
});
