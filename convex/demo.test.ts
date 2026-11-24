import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import type { Doc } from "./_generated/dataModel";
import * as demo from "./demo";
import { DEMO_LANDLORD, DEMO_TENANTS, type DemoTenantKey } from "./demo";
import { testEnv } from "./test.env";
import { landlordWithLease, routeFetchToTest, setup, signIn, type TestConvex } from "./test.helpers";

const D = "2026-11-15";

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(Date.UTC(2026, 10, 15, 18, 0, 0));
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
  delete testEnv.PEY_MODE;
});

/** Runs what is scheduled for now (the Pey action, a simulated webhook) but not later expiries. */
async function runNow(t: TestConvex) {
  vi.advanceTimersByTime(2_000);
  await t.finishInProgressScheduledFunctions();
}

async function leaseOf(t: TestConvex, key: DemoTenantKey) {
  return await t.run(async (ctx) => {
    const tenant = (await ctx.db
      .query("tenants")
      .withIndex("by_phone", (q) => q.eq("phone", DEMO_TENANTS[key].phone))
      .unique())!;
    const lease = (await ctx.db
      .query("leases")
      .withIndex("by_tenant", (q) => q.eq("tenantId", tenant._id))
      .unique())!;
    const all = await ctx.db
      .query("charges")
      .withIndex("by_lease_period", (q) => q.eq("leaseId", lease._id))
      .collect();
    return { tenant, lease, charges: all.filter((c) => c.kind !== "extra"), extras: all.filter((c) => c.kind === "extra") };
  });
}

async function seededCounts(t: TestConvex) {
  return await t.run(async (ctx) => {
    const tables = ["users", "bank_accounts", "units", "tenants", "leases", "charges", "payments", "tenant_links"] as const;
    const out: Record<string, number> = {};
    for (const table of tables) out[table] = (await ctx.db.query(table).collect()).filter((r) => r.seeded).length;
    return out;
  });
}

describe("demo seed", () => {
  test("is internal only", () => {
    for (const fn of [demo.seed, demo.reset]) {
      expect((fn as unknown as { isInternal: boolean }).isInternal).toBe(true);
    }
  });

  test("creates the landlord, five linked tenants, an ACTIVE fake account and five leases", async () => {
    const t = setup();
    await t.mutation(internal.demo.seed, { demoDate: D });
    const data = await t.run(async (ctx) => ({
      users: await ctx.db.query("users").collect(),
      tenants: await ctx.db.query("tenants").collect(),
      leases: await ctx.db.query("leases").collect(),
      accounts: await ctx.db.query("bank_accounts").collect(),
      links: await ctx.db.query("tenant_links").collect(),
      today: await ctx.db
        .query("app_state")
        .withIndex("by_key", (q) => q.eq("key", "today"))
        .unique(),
    }));
    expect(data.users).toHaveLength(6);
    expect(data.users.every((u) => u.seeded)).toBe(true);
    const landlord = data.users.find((u) => u.phone === DEMO_LANDLORD.phone)!;
    expect(landlord.name).toBe("Carlos Ramírez");
    expect(data.accounts).toHaveLength(1);
    expect(data.accounts[0]).toMatchObject({
      landlordId: landlord._id,
      alias: "Cuenta de rentas",
      holderName: "Carlos Ramírez",
      clabe: "012180001234567899",
      status: "ACTIVE",
      mode: "fake",
      seeded: true,
    });
    expect(data.accounts[0].peyBankAccountId).toMatch(/^fake_[0-9A-Z]{26}$/);
    expect(data.tenants).toHaveLength(5);
    for (const tenant of data.tenants) {
      const user = data.users.find((u) => u.phone === tenant.phone)!;
      expect(tenant.userId).toBe(user._id);
      expect(tenant.name).toBe(user.name);
    }
    expect(data.leases).toHaveLength(5);
    for (const lease of data.leases) {
      expect(lease).toMatchObject({ landlordId: landlord._id, status: "active", startDate: "2025-10-01", seeded: true });
    }
    expect(data.links).toHaveLength(5);
    expect(data.today?.value).toBe(D);
  });

  test("Ana's charges follow the spec: 12 paid, 11 on time, M-12 four days late, M scheduled and live", async () => {
    const t = setup();
    await t.mutation(internal.demo.seed, { demoDate: D });
    const { lease, charges } = await leaseOf(t, "ana");
    expect(lease).toMatchObject({ rentCentavos: 1_250_000, dueDay: 15 });
    expect(charges).toHaveLength(13);
    const paid = charges.filter((c) => c.status === "paid");
    expect(paid).toHaveLength(12);
    expect(paid.filter((c) => c.daysLate === 0)).toHaveLength(11);
    expect(charges[0]).toMatchObject({
      period: "2025-11",
      dueDate: "2025-11-15",
      paidDate: "2025-11-19",
      daysLate: 4,
      paidVia: "codi",
    });
    for (const c of paid.slice(1)) expect(c.paidDate).toBe(c.dueDate);
    expect(charges[12]).toMatchObject({
      period: "2026-11",
      dueDate: D,
      status: "scheduled",
      demoLive: true,
      amountCentavos: 1_250_000,
      seeded: true,
    });
    expect(charges.slice(0, 12).every((c) => !c.demoLive)).toBe(true);
  });

  test("Ana's deposit: one paid Depósito extra in the lease's first month, outside this month's Cobros", async () => {
    const t = setup();
    await t.mutation(internal.demo.seed, { demoDate: D });
    const { lease, extras } = await leaseOf(t, "ana");
    expect(lease.startDate).toBe("2025-10-01");
    expect(extras).toHaveLength(1);
    expect(extras[0]).toMatchObject({
      kind: "extra",
      category: "deposit",
      label: "Depósito",
      period: "2025-10",
      dueDate: "2025-10-01",
      paidDate: "2025-10-01",
      status: "paid",
      paidVia: "codi",
      daysLate: 0,
      amountCentavos: 1_250_000,
      seeded: true,
    });
    for (const key of ["luis", "maria", "jorge", "sofia"] as const) {
      expect((await leaseOf(t, key)).extras).toHaveLength(0);
    }
    const carlos = await signIn(t, DEMO_LANDLORD.phone);
    const cobros = await t.query(api.charges.listForLandlord, { sessionToken: carlos });
    expect(cobros.rows.every((r) => r.kind === "rent")).toBe(true);
    const receipt = await t.query(api.receipts.get, { sessionToken: carlos, chargeId: extras[0]._id });
    expect(receipt).toMatchObject({ kind: "extra", concept: "Depósito en garantía", paidVia: "codi" });
  });

  test("in live mode the demo charge is one centavo and the history keeps the full rent", async () => {
    testEnv.PEY_MODE = "live";
    const t = setup();
    await t.mutation(internal.demo.seed, { demoDate: D });
    const { charges } = await leaseOf(t, "ana");
    expect(charges[12]).toMatchObject({ demoLive: true, amountCentavos: 1 });
    expect(charges[11].amountCentavos).toBe(1_250_000);
  });

  test("every paid charge has a matching seeded payment", async () => {
    const t = setup();
    await t.mutation(internal.demo.seed, { demoDate: D });
    const { charges, payments } = await t.run(async (ctx) => ({
      charges: await ctx.db.query("charges").collect(),
      payments: await ctx.db.query("payments").collect(),
    }));
    const paid = charges.filter((c) => c.status === "paid");
    expect(payments).toHaveLength(paid.length);
    for (const charge of paid) {
      const payment = payments.find((p) => p._id === charge.paidPaymentId)!;
      expect(payment).toMatchObject({
        chargeId: charge._id,
        type: "seed",
        seeded: true,
        matchedBy: "none",
        isDuplicate: false,
        amountMismatch: false,
        amountCentavos: charge.amountCentavos,
        datePaid: charge.paidAt,
      });
      expect(payment.trackingKey).toMatch(/^MBAN0100\d{14}$/);
      expect(charge.paidDate! <= D).toBe(true);
      expect(new Date(charge.paidAt! - 6 * 3_600_000).toISOString().slice(0, 10)).toBe(charge.paidDate);
    }
    expect(new Set(charges.map((c) => c.numRef)).size).toBe(charges.length);
  });

  test("Historial gives Carlos every month from the deposit through this one, in two years", async () => {
    const t = setup();
    await t.mutation(internal.demo.seed, { demoDate: D });
    const token = await signIn(t, DEMO_LANDLORD.phone);
    const history = await t.query(api.charges.historyForLandlord, { sessionToken: token });
    const periods = history.months.map((m) => m.period);
    expect(periods[0]).toBe("2026-11");
    expect(periods[periods.length - 1]).toBe("2025-10");
    expect(periods).toEqual([...periods].sort().reverse());
    expect(history.years.map((y) => y.year)).toEqual(["2026", "2025"]);
    const charges = await t.run((ctx) => ctx.db.query("charges").collect());
    const ofYear = (year: string) => charges.filter((c) => c.period.startsWith(year) && c.period <= "2026-11");
    for (const total of history.years) {
      const year = ofYear(total.year);
      expect(total.dueCentavos).toBe(year.reduce((sum, c) => sum + c.amountCentavos, 0));
      expect(total.collectedCentavos).toBe(
        year.filter((c) => c.status === "paid").reduce((sum, c) => sum + c.amountCentavos, 0),
      );
    }
    expect((await t.query(api.charges.listForLandlord, { sessionToken: token })).hasHistory).toBe(true);
    const october = await t.query(api.charges.listForLandlordMonth, { sessionToken: token, period: "2026-10" });
    expect(october.rows).toHaveLength(history.months[1].chargeCount);
  });

  test("Cobros shows this month's five rentals and Sofía's last month as overdue", async () => {
    const t = setup();
    await t.mutation(internal.demo.seed, { demoDate: D });
    const token = await signIn(t, DEMO_LANDLORD.phone);
    const cobros = await t.query(api.charges.listForLandlord, { sessionToken: token });
    expect(cobros.today).toBe(D);
    expect(cobros.rows.map((r) => [r.tenantName, r.unitLabel, r.dueDate, r.badge])).toEqual([
      ["Jorge Ruiz", "Casa Coyoacán", "2026-11-09", "Atrasado"],
      ["Luis Hernández", "Depto 1", "2026-11-10", "Pagado"],
      ["Ana López", "Depto 3", "2026-11-15", "Pendiente"],
      ["Sofía Torres", "Local 2", "2026-11-17", "Pendiente"],
      ["María Fernández", "Depto 2", "2026-11-20", "Pendiente"],
    ]);
    expect(cobros.overdue.map((r) => [r.tenantName, r.period, r.status])).toEqual([
      ["Sofía Torres", "2026-10", "late"],
    ]);
    const me = await t.query(api.auth.me, { sessionToken: token });
    expect(me).toMatchObject({ isLandlord: true, isTenant: false });
  });

  test("each tenant sees their rental in Tu renta", async () => {
    const t = setup();
    await t.mutation(internal.demo.seed, { demoDate: D });
    for (const key of Object.keys(DEMO_TENANTS) as DemoTenantKey[]) {
      const spec = DEMO_TENANTS[key];
      const token = await signIn(t, spec.phone);
      const rentals = await t.query(api.charges.listForTenant, { sessionToken: token });
      expect(rentals).toHaveLength(1);
      expect(rentals[0]).toMatchObject({
        unitLabel: spec.unitLabel,
        landlordName: "Carlos Ramírez",
        rentCentavos: spec.rentCentavos,
      });
      expect(rentals[0].charges[0].period).toBe("2026-11");
    }
  });

  test("the other scenarios have the intended current state and history", async () => {
    const t = setup();
    await t.mutation(internal.demo.seed, { demoDate: D });
    const luis = await leaseOf(t, "luis");
    expect(luis.charges).toHaveLength(9);
    expect(luis.charges.every((c) => c.status === "paid" && c.daysLate === 0)).toBe(true);
    expect(luis.charges.at(-1)).toMatchObject({ period: "2026-11", paidDate: "2026-11-10" });

    const maria = await leaseOf(t, "maria");
    expect(maria.charges).toHaveLength(7);
    expect(maria.charges.filter((c) => (c.daysLate ?? 0) > 3)).toHaveLength(1);
    expect(maria.charges.at(-1)).toMatchObject({ status: "scheduled", dueDate: "2026-11-20" });

    const jorge = await leaseOf(t, "jorge");
    expect(jorge.charges).toHaveLength(11);
    expect(jorge.charges.filter((c) => (c.daysLate ?? 0) > 3).length).toBeGreaterThanOrEqual(3);
    expect(jorge.charges.at(-1)).toMatchObject({ status: "late", period: "2026-11" });

    const sofia = await leaseOf(t, "sofia");
    expect(sofia.charges.map((c) => c.status).slice(-2)).toEqual(["late", "scheduled"]);
    expect(sofia.charges.slice(0, -2).every((c) => c.status === "paid")).toBe(true);
  });

  test("receipts work for a seeded paid charge", async () => {
    const t = setup();
    await t.mutation(internal.demo.seed, { demoDate: D });
    const { charges } = await leaseOf(t, "luis");
    const charge = charges.at(-1)!;
    const token = await signIn(t, DEMO_TENANTS.luis.phone);
    const receipt = await t.query(api.receipts.get, { sessionToken: token, chargeId: charge._id });
    expect(receipt).toMatchObject({
      folio: `RC-${charge.numRef}`,
      landlordName: "Carlos Ramírez",
      tenantName: "Luis Hernández",
      unitLabel: "Depto 1",
      amountCentavos: 980_000,
      paidVia: "codi",
      paidDate: "2026-11-10",
      dueDate: "2026-11-10",
      daysLate: 0,
    });
    expect(receipt.trackingKey).toMatch(/^MBAN0100/);
    const landlordToken = await signIn(t, DEMO_LANDLORD.phone);
    expect(await t.query(api.receipts.get, { sessionToken: landlordToken, chargeId: charge._id })).toMatchObject({
      folio: receipt.folio,
    });
  });

  test("reset can give Ana a real celular, linked to her account", async () => {
    const t = setup();
    await t.mutation(internal.demo.seed, { demoDate: D });
    await t.mutation(internal.demo.reset, { demoDate: D, anaPhone: "+52 1 656 123 4567" });
    const { ana, user } = await t.run(async (ctx) => ({
      ana: await ctx.db.query("tenants").withIndex("by_phone", (q) => q.eq("phone", "6561234567")).unique(),
      user: await ctx.db.query("users").withIndex("by_phone", (q) => q.eq("phone", "6561234567")).unique(),
    }));
    expect(ana?.name).toBe(DEMO_TENANTS.ana.name);
    expect(ana?.userId).toBe(user?._id);
    await expect(t.mutation(internal.demo.reset, { demoDate: D, anaPhone: "123" })).rejects.toThrow("TELEFONO_INVALIDO");
  });

  test("the 08:07 job never pushes the demo charge", async () => {
    const t = setup();
    await t.mutation(internal.demo.seed, { demoDate: D });
    await t.mutation(internal.jobs.morningPushes, {});
    const attempts = await t.run(async (ctx) => {
      const live = (await ctx.db.query("charges").collect()).find((c) => c.demoLive)!;
      return await ctx.db
        .query("payment_attempts")
        .withIndex("by_charge", (q) => q.eq("chargeId", live._id))
        .collect();
    });
    expect(attempts).toHaveLength(0);
  });

  test("seeding twice does not duplicate", async () => {
    const t = setup();
    await t.mutation(internal.demo.seed, { demoDate: D });
    const before = await seededCounts(t);
    const again = await t.mutation(internal.demo.seed, { demoDate: "2026-12-01" });
    expect(again.alreadySeeded).toBe(true);
    expect(await seededCounts(t)).toEqual(before);
  });

  test("refuses to seed over a non-demo account holding a demo phone", async () => {
    const t = setup();
    await t.run((ctx) => ctx.db.insert("users", { phone: DEMO_LANDLORD.phone, name: "Otro", createdAt: 0 }));
    await expect(t.mutation(internal.demo.seed, { demoDate: D })).rejects.toThrow("demo phone");
  });

  test("reset is idempotent, removes what the demo created and leaves other data alone", async () => {
    const t = setup();
    const other = await landlordWithLease(t);
    await t.mutation(internal.demo.seed, { demoDate: D });
    const before = await seededCounts(t);
    const carlos = await signIn(t, DEMO_LANDLORD.phone);
    const ana = await leaseOf(t, "ana");
    const live = ana.charges.at(-1)!;
    await t.mutation(api.payments.cobrarAhora, { sessionToken: carlos, chargeId: live._id, kind: "qr" });
    const extraUnit = await t.mutation(api.units.create, { sessionToken: carlos, label: "Bodega" });

    const first = await t.mutation(internal.demo.reset, { demoDate: D });
    expect(first.deleted.payment_attempts).toBe(1);
    expect(first.deleted.sessions).toBe(1);
    const second = await t.mutation(internal.demo.reset, { demoDate: D });
    expect(second.deleted.payment_attempts).toBeUndefined();
    expect(await seededCounts(t)).toEqual(before);

    const state = await t.run(async (ctx) => ({
      users: await ctx.db.query("users").collect(),
      leases: await ctx.db.query("leases").collect(),
      liveCharges: (await ctx.db.query("charges").collect()).filter((c) => c.demoLive),
      attempts: await ctx.db.query("payment_attempts").collect(),
      extraUnit: await ctx.db.get(extraUnit),
      otherLease: await ctx.db.get(other.leaseId),
    }));
    expect(state.users.filter((u) => !u.seeded).map((u) => u._id)).toEqual([other.landlord.userId]);
    expect(state.otherLease).not.toBeNull();
    expect(state.leases).toHaveLength(6);
    expect(state.liveCharges).toHaveLength(1);
    expect(state.liveCharges[0]).toMatchObject({ status: "scheduled", dueDate: D });
    expect(state.attempts).toHaveLength(0);
    expect(state.extraUnit).toBeNull();
    await expect(t.query(api.auth.me, { sessionToken: carlos })).rejects.toThrow("NO_AUTORIZADO");
    const otherCobros = await t.query(api.charges.listForLandlord, { sessionToken: other.landlord.token });
    expect(otherCobros.rows).toHaveLength(1);
  });

  test("every demo date gives a consistent set of scenarios", async () => {
    const dates = ["2026-11-01", "2026-11-03", "2026-11-05", "2026-11-28", "2026-11-30", "2027-01-31", "2027-02-28", "2028-02-29"];
    for (const date of dates) {
      const t = setup();
      await t.mutation(internal.demo.seed, { demoDate: date });
      const all = await t.run(async (ctx) => ({
        leases: await ctx.db.query("leases").collect(),
        charges: await ctx.db.query("charges").collect(),
      }));
      for (const charge of all.charges) {
        const lease = all.leases.find((l) => l._id === charge.leaseId)!;
        expect(charge.dueDate >= lease.startDate, `${date} ${charge.period}`).toBe(true);
        if (charge.paidDate) expect(charge.paidDate <= date, `${date} paid ${charge.paidDate}`).toBe(true);
      }
      const period = date.slice(0, 7);
      const current = async (key: DemoTenantKey) => {
        const { charges } = await leaseOf(t, key);
        return charges.find((c) => c.period === period) as Doc<"charges">;
      };
      expect(await current("ana"), date).toMatchObject({ dueDate: date, status: "scheduled", demoLive: true });
      expect((await current("luis")).status, date).toBe("paid");
      const maria = await current("maria");
      expect(maria.status, date).toBe("scheduled");
      expect(maria.dueDate >= date, date).toBe(true);
      const sofia = await current("sofia");
      expect(sofia.status, date).toBe("scheduled");
      expect(sofia.dueDate >= date, date).toBe(true);
      const jorge = await leaseOf(t, "jorge");
      expect(jorge.charges.some((c) => c.status === "late"), date).toBe(true);
      const sofiaAll = await leaseOf(t, "sofia");
      expect(sofiaAll.charges.at(-2)?.status, date).toBe("late");
    }
  });
});

describe("demo score, end to end", () => {
  async function liveChargeId(t: TestConvex) {
    const { charges } = await leaseOf(t, "ana");
    return charges.find((c) => c.demoLive)!._id;
  }

  test("79.8 Bueno after the seed; a CoDi payment on the due date gives 83.0 Excelente", async () => {
    const t = setup();
    vi.stubGlobal("fetch", routeFetchToTest(t));
    await t.mutation(internal.demo.seed, { demoDate: D });
    const ana = await signIn(t, DEMO_TENANTS.ana.phone);
    const carlos = await signIn(t, DEMO_LANDLORD.phone);
    const before = await t.query(api.score.mine, { sessionToken: ana });
    expect(before).toMatchObject({
      today: D,
      hasRentals: true,
      score: 79.8,
      tier: "Bueno",
      monthsCounted: 12,
      onTimeMonths: 11,
      streakMonths: 11,
      totalDaysLate: 4,
    });
    expect(before.months[0]).toMatchObject({ period: "2026-10", periodLabel: "octubre 2026", onTime: true, daysLate: 0 });
    const links = (await t.query(internal.demo.links, {}))!;
    expect(links.reportUrl).toBe(`https://rentacuenta.com/r/${links.shareToken}`);
    expect(links.tenantUrl).toBe(`https://rentacuenta.com/t/${links.tenantToken}`);
    expect(await t.query(api.reports.byToken, { token: links.shareToken! })).toMatchObject({ score: 79.8, tier: "Bueno" });

    const { attemptId } = await t.mutation(api.payments.cobrarAhora, {
      sessionToken: carlos,
      chargeId: await liveChargeId(t),
      kind: "push",
    });
    await runNow(t);
    await t.mutation(api.devtools.simulatePayment, { sessionToken: carlos, attemptId });
    await runNow(t);
    const after = await t.query(api.score.mine, { sessionToken: ana });
    expect(after).toMatchObject({ score: 83, tier: "Excelente", monthsCounted: 13, onTimeMonths: 12, streakMonths: 12 });
    expect(after.months[0]).toMatchObject({ period: "2026-11", paidDate: D, onTime: true, daysLate: 0 });
    expect(await t.query(api.reports.byToken, { token: links.shareToken! })).toMatchObject({
      score: 83,
      tier: "Excelente",
      monthsCounted: 13,
    });
  });

  test("paid through the tenant's own push one day late: 82.9", async () => {
    const t = setup();
    vi.stubGlobal("fetch", routeFetchToTest(t));
    await t.mutation(internal.demo.seed, { demoDate: D });
    const ana = await signIn(t, DEMO_TENANTS.ana.phone);
    vi.setSystemTime(Date.UTC(2026, 10, 16, 18, 0, 0));
    const { attemptId } = await t.mutation(api.payments.pagarPush, { sessionToken: ana, chargeId: await liveChargeId(t) });
    await runNow(t);
    await t.mutation(api.devtools.simulatePayment, { sessionToken: ana, attemptId });
    await runNow(t);
    expect(await t.query(api.score.mine, { sessionToken: ana })).toMatchObject({ score: 82.9, totalDaysLate: 5 });
  });

  test("a landlord without rentals of their own has no score", async () => {
    const t = setup();
    await t.mutation(internal.demo.seed, { demoDate: D });
    const carlos = await signIn(t, DEMO_LANDLORD.phone);
    expect(await t.query(api.score.mine, { sessionToken: carlos })).toMatchObject({
      hasRentals: false,
      score: null,
      tier: "En construcción",
      components: [],
      months: [],
    });
  });

  test("reset replaces the seeded share link", async () => {
    const t = setup();
    await t.mutation(internal.demo.seed, { demoDate: D });
    const first = (await t.query(internal.demo.links, {}))!;
    await t.mutation(internal.demo.reset, { demoDate: D });
    const second = (await t.query(internal.demo.links, {}))!;
    expect(second.shareToken).not.toBe(first.shareToken);
    expect(await t.query(api.reports.byToken, { token: first.shareToken! })).toEqual({ status: "unavailable" });
    expect(await t.run(async (ctx) => (await ctx.db.query("share_links").collect()).length)).toBe(1);
  });
});
