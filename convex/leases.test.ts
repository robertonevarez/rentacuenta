import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import { setState } from "./lib/appState";
import { PEY_TEST_CLABE } from "./lib/validation";
import { landlordWithLease, setup, signUp, type TestConvex } from "./test.helpers";

const at = (iso: string) => Date.parse(iso);

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(at("2026-11-17T18:00:00Z"));
});
afterEach(() => {
  vi.useRealTimers();
});

type Setup = Awaited<ReturnType<typeof landlordWithLease>>;

async function chargesFor(t: TestConvex, leaseId: Id<"leases">) {
  return await t.run((ctx) =>
    ctx.db
      .query("charges")
      .withIndex("by_lease_period", (q) => q.eq("leaseId", leaseId))
      .collect(),
  );
}

/** Another lease for the same landlord and tenant on a new unit. */
async function secondLease(t: TestConvex, a: Setup, dueDay: number, startDate: string) {
  const unitId = await t.mutation(api.units.create, { sessionToken: a.landlord.token, label: `Casa ${dueDay}` });
  return await t.mutation(api.leases.create, {
    sessionToken: a.landlord.token,
    unitId,
    tenantId: a.tenantId,
    bankAccountId: a.bankAccountId,
    rentCentavos: 100,
    dueDay,
    startDate,
  });
}

async function pendingAttempt(t: TestConvex, chargeId: Id<"charges">) {
  return await t.run(async (ctx) => {
    await ctx.db.patch(chargeId, { status: "sent" });
    const charge = (await ctx.db.get(chargeId))!;
    return await ctx.db.insert("payment_attempts", {
      chargeId,
      kind: "qr",
      initiatedBy: "landlord",
      amountCentavos: charge.amountCentavos,
      numRef: charge.numRef,
      status: "pending",
      expirationSeconds: 600,
      expiresAt: Date.now() + 30 * 86_400_000,
      mode: "fake",
      createdAt: Date.now(),
    });
  });
}

describe("lease start date", () => {
  test("starts today, or on the 1st of next month once this month's pay day has passed", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { dueDay: 20 });
    for (const [dueDay, bad] of [
      [20, "2026-12-01"],
      [20, "2026-11-01"],
      [5, "2026-11-17"],
      [5, "2026-12-05"],
    ] as const) {
      await expect(secondLease(t, a, dueDay, bad)).rejects.toThrow("DATOS_INVALIDOS");
    }

    const today = await secondLease(t, a, 17, "2026-11-17");
    expect((await chargesFor(t, today)).map((c) => c.dueDate)).toEqual(["2026-11-17"]);

    const nextMonth = await secondLease(t, a, 5, "2026-12-01");
    expect(await chargesFor(t, nextMonth)).toEqual([]);
    vi.setSystemTime(at("2026-12-01T06:01:00Z"));
    await t.mutation(internal.jobs.midnight, {});
    expect((await chargesFor(t, nextMonth)).map((c) => c.dueDate)).toEqual(["2026-12-05"]);
  });

  test("uses the stored date, not the clock, for the rule and the first charge", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { dueDay: 20 });
    await t.run((ctx) => setState(ctx, "today", "2026-10-31"));
    await expect(secondLease(t, a, 31, "2026-11-17")).rejects.toThrow("DATOS_INVALIDOS");
    const leaseId = await secondLease(t, a, 31, "2026-10-31");
    expect((await chargesFor(t, leaseId)).map((c) => [c.period, c.dueDate])).toEqual([["2026-10", "2026-10-31"]]);
  });

  test("a month whose pay day falls before the start date is never charged or marked late", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { dueDay: 5, startDate: "2026-11-10" });
    expect(await chargesFor(t, a.leaseId)).toEqual([]);
    vi.setSystemTime(at("2026-11-20T06:01:00Z"));
    expect(await t.mutation(internal.jobs.midnight, {})).toMatchObject({ chargesCreated: 0, markedLate: 0 });
    vi.setSystemTime(at("2026-12-01T06:01:00Z"));
    await t.mutation(internal.jobs.midnight, {});
    expect((await chargesFor(t, a.leaseId)).map((c) => c.period)).toEqual(["2026-12"]);
  });
});

describe("tenant links", () => {
  test("a tenant's links are per lease: new leases and regenerating keep the others; ending revokes", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { dueDay: 20 });
    const tok = { sessionToken: a.landlord.token };
    const first = await t.query(api.tenantLinks.getForLease, { ...tok, leaseId: a.leaseId });
    const other = await secondLease(t, a, 20, "2026-11-17");
    expect((await t.query(api.tenantLinks.getForLease, { ...tok, leaseId: a.leaseId }))!.token).toBe(first!.token);

    const regenerated = await t.mutation(api.tenantLinks.regenerate, { ...tok, leaseId: other });
    expect((await t.query(api.tenantLinks.getForLease, { ...tok, leaseId: a.leaseId }))!.token).toBe(first!.token);

    await t.mutation(api.leases.end, { ...tok, leaseId: a.leaseId });
    expect(await t.query(api.tenantLinks.getForLease, { ...tok, leaseId: a.leaseId })).toBeNull();
    expect((await t.query(api.tenantLinks.getForLease, { ...tok, leaseId: other }))!.token).toBe(regenerated.token);
  });
});

describe("ending a lease", () => {
  test("a future end date keeps the lease active and charging until midnight passes it", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { dueDay: 20 });
    const tok = { sessionToken: a.landlord.token };
    await t.mutation(api.leases.end, { ...tok, leaseId: a.leaseId, endDate: "2026-12-25" });
    expect(await t.query(api.leases.getForLandlord, { ...tok, leaseId: a.leaseId })).toMatchObject({
      status: "active",
      endDate: "2026-12-25",
    });
    expect(await t.query(api.tenantLinks.getForLease, { ...tok, leaseId: a.leaseId })).not.toBeNull();

    vi.setSystemTime(at("2026-12-01T06:01:00Z"));
    expect(await t.mutation(internal.jobs.midnight, {})).toMatchObject({ chargesCreated: 1, leasesEnded: 0 });
    vi.setSystemTime(at("2026-12-25T06:01:00Z"));
    expect((await t.mutation(internal.jobs.midnight, {})).leasesEnded).toBe(0);
    vi.setSystemTime(at("2026-12-26T06:01:00Z"));
    expect((await t.mutation(internal.jobs.midnight, {})).leasesEnded).toBe(1);
    expect((await t.query(api.leases.getForLandlord, { ...tok, leaseId: a.leaseId })).status).toBe("ended");
    expect(await t.query(api.tenantLinks.getForLease, { ...tok, leaseId: a.leaseId })).toBeNull();
    vi.setSystemTime(at("2027-01-01T06:01:00Z"));
    expect((await t.mutation(internal.jobs.midnight, {})).chargesCreated).toBe(0);
    expect((await chargesFor(t, a.leaseId)).map((c) => c.period)).toEqual(["2026-11", "2026-12"]);
  });

  test("charges due after the end date are dropped unless a request is pending; none are marked late", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { dueDay: 20 });
    await t.mutation(api.leases.end, { sessionToken: a.landlord.token, leaseId: a.leaseId, endDate: "2026-11-18" });
    expect(await chargesFor(t, a.leaseId)).toEqual([]);

    const b = await landlordWithLease(t, { dueDay: 20 });
    const [charge] = await chargesFor(t, b.leaseId);
    await pendingAttempt(t, charge._id);
    await t.mutation(api.leases.end, { sessionToken: b.landlord.token, leaseId: b.leaseId, endDate: "2026-11-18" });
    expect(await chargesFor(t, b.leaseId)).toHaveLength(1);

    vi.setSystemTime(at("2026-11-25T06:01:00Z"));
    expect(await t.mutation(internal.jobs.midnight, {})).toMatchObject({ leasesEnded: 2, markedLate: 0 });
    expect((await t.run((ctx) => ctx.db.get(charge._id)))!.status).toBe("sent");
  });
});

describe("updating a lease", () => {
  test("rent and pay day changes re-derive this month's unpaid charge, not one with a pending request", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { dueDay: 20, rentCentavos: 100 });
    const tok = { sessionToken: a.landlord.token, leaseId: a.leaseId };
    const [before] = await chargesFor(t, a.leaseId);
    await t.mutation(api.leases.update, { ...tok, rentCentavos: 200, dueDay: 25 });
    const [after] = await chargesFor(t, a.leaseId);
    expect(after).toMatchObject({
      _id: before._id,
      numRef: before.numRef,
      amountCentavos: 200,
      dueDate: "2026-11-25",
      graceEndDate: "2026-11-28",
      status: "scheduled",
    });

    await pendingAttempt(t, after._id);
    await t.mutation(api.leases.update, { ...tok, rentCentavos: 300 });
    expect((await chargesFor(t, a.leaseId))[0]).toMatchObject({ amountCentavos: 200, dueDate: "2026-11-25" });
  });

  test("a pay day moved before the start date drops this month's charge; moved back, it returns", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { dueDay: 20, startDate: "server" });
    const tok = { sessionToken: a.landlord.token, leaseId: a.leaseId };
    expect((await chargesFor(t, a.leaseId)).map((c) => c.dueDate)).toEqual(["2026-11-20"]);
    await t.mutation(api.leases.update, { ...tok, dueDay: 10 });
    expect(await chargesFor(t, a.leaseId)).toEqual([]);
    await t.mutation(api.leases.update, { ...tok, dueDay: 28 });
    expect((await chargesFor(t, a.leaseId)).map((c) => c.dueDate)).toEqual(["2026-11-28"]);
  });
});

describe("Cobros", () => {
  test("earlier unpaid charges are listed as overdue, oldest first, and stay once the lease ends", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { dueDay: 5 });
    const tok = { sessionToken: a.landlord.token };
    expect((await t.query(api.charges.listForLandlord, tok)).overdue).toEqual([]);
    const [nov] = await chargesFor(t, a.leaseId);
    await t.run(async (ctx) => {
      const base = { leaseId: nov.leaseId, landlordId: nov.landlordId, tenantId: nov.tenantId, amountCentavos: 1 };
      for (const [period, numRef, status] of [
        ["2026-10", "90", "paid"],
        ["2026-09", "91", "late"],
      ] as const) {
        const dueDate = `${period}-05`;
        await ctx.db.insert("charges", { ...base, period, dueDate, graceEndDate: dueDate, numRef, status });
      }
    });
    vi.setSystemTime(at("2026-12-01T06:01:00Z"));
    await t.mutation(internal.jobs.midnight, {});

    const cobros = await t.query(api.charges.listForLandlord, tok);
    expect(cobros.period).toBe("2026-12");
    expect(cobros.rows.map((r) => r.period)).toEqual(["2026-12"]);
    expect(cobros.overdue.map((r) => [r.period, r.badge, r.leaseEnded])).toEqual([
      ["2026-09", "Atrasado", false],
      ["2026-11", "Atrasado", false],
    ]);
    expect(Object.keys(cobros.overdue[1]).sort()).toEqual(Object.keys(cobros.rows[0]).sort());

    // Both were due before the end date, so the tenant can still pay them; December's is dropped.
    await t.mutation(api.leases.end, { ...tok, leaseId: a.leaseId, endDate: "2026-12-01" });
    const ended = await t.query(api.charges.listForLandlord, tok);
    expect(ended.rows).toEqual([]);
    expect(ended.overdue.map((r) => [r.period, r.leaseEnded])).toEqual([
      ["2026-09", true],
      ["2026-11", true],
    ]);
  });

  test("an ended lease keeps only the unpaid months due by its end date in overdue, as the tenant can pay", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { dueDay: 5 });
    const tok = { sessionToken: a.landlord.token };
    const [nov] = await chargesFor(t, a.leaseId);
    const [sep, oct] = await t.run(async (ctx) => {
      const base = { leaseId: nov.leaseId, landlordId: nov.landlordId, tenantId: nov.tenantId, amountCentavos: 1 };
      const ids = [];
      for (const [period, numRef] of [
        ["2026-09", "91"],
        ["2026-10", "92"],
      ] as const) {
        const dueDate = `${period}-05`;
        ids.push(
          await ctx.db.insert("charges", { ...base, period, dueDate, graceEndDate: dueDate, numRef, status: "scheduled" }),
        );
      }
      return ids;
    });
    // October's request keeps it from being dropped, but it falls due after the end date.
    await pendingAttempt(t, oct);
    await t.mutation(api.leases.end, { ...tok, leaseId: a.leaseId, endDate: "2026-10-01" });

    const cobros = await t.query(api.charges.listForLandlord, tok);
    expect(cobros.rows).toEqual([]);
    expect(cobros.overdue.map((r) => [r._id, r.leaseEnded, r.badge])).toEqual([[sep, true, "Pendiente"]]);

    const tenant = await signUp(t, { phone: a.tenantPhone });
    const [rental] = await t.query(api.charges.listForTenant, { sessionToken: tenant.token });
    expect(rental.charges.filter((c) => c.payable).map((c) => c._id)).toEqual([sep]);
  });
});

describe("review fixes (items 27 and the Milestone 3 follow-up)", () => {
  test("a live test CLABE can only back a 0.01 rent; in fake mode any rent is fine", async () => {
    const t = setup();
    const a = await landlordWithLease(t);
    const tok = { sessionToken: a.landlord.token };
    const testAccount = await t.mutation(api.bankAccounts.register, {
      ...tok,
      alias: "Prueba",
      holderName: "Roberto",
      clabe: PEY_TEST_CLABE,
      entity: "PERSON",
    });
    await t.run((ctx) => ctx.db.patch(testAccount, { status: "ACTIVE" }));
    const newLease = async (rentCentavos: number) => {
      const unitId = await t.mutation(api.units.create, { ...tok, label: `Casa ${rentCentavos}` });
      return await t.mutation(api.leases.create, {
        ...tok,
        unitId,
        tenantId: a.tenantId,
        bankAccountId: testAccount,
        rentCentavos,
        dueDay: 20,
        startDate: "2026-11-17",
      });
    };
    await expect(newLease(1_250_000)).resolves.toBeTruthy();

    await t.run((ctx) => ctx.db.patch(testAccount, { mode: "live" }));
    await expect(newLease(1_250_000)).rejects.toThrow("CLABE_DE_PRUEBA");
    const onePeso = await newLease(1);
    await expect(t.mutation(api.leases.update, { ...tok, leaseId: onePeso, rentCentavos: 500 })).rejects.toThrow(
      "CLABE_DE_PRUEBA",
    );
    await t.run((ctx) => ctx.db.patch(a.bankAccountId, { mode: "live" }));
    await t.mutation(api.leases.update, { ...tok, leaseId: a.leaseId, rentCentavos: 500 });
    await expect(
      t.mutation(api.leases.update, { ...tok, leaseId: a.leaseId, bankAccountId: testAccount }),
    ).rejects.toThrow("CLABE_DE_PRUEBA");
  });

  test("a tenant keeps seeing an ended lease, and can pay what was due on or before its end", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { dueDay: 5 });
    const tenant = await signUp(t, { phone: a.tenantPhone });
    const tok = { sessionToken: tenant.token };
    const second = await t.mutation(api.units.create, { sessionToken: a.landlord.token, label: "Casa Z" });
    await t.mutation(api.leases.create, {
      sessionToken: a.landlord.token,
      unitId: second,
      tenantId: a.tenantId,
      bankAccountId: a.bankAccountId,
      rentCentavos: 1,
      dueDay: 20,
      startDate: "2026-11-17",
    });
    await t.mutation(api.leases.end, { sessionToken: a.landlord.token, leaseId: a.leaseId, endDate: "2026-11-10" });

    const rentals = await t.query(api.charges.listForTenant, tok);
    expect(rentals.map((r) => [r.unitLabel, r.status])).toEqual([
      ["Casa Z", "active"],
      ["Depto 3", "ended"],
    ]);
    const ended = rentals[1];
    expect(ended).toMatchObject({ leaseId: a.leaseId, endDate: "2026-11-10" });
    const november = ended.charges.find((c) => c.period === "2026-11")!;
    expect(november).toMatchObject({ dueDate: "2026-11-05", payable: true });
    await expect(t.mutation(api.payments.pagarPush, { ...tok, chargeId: november._id })).resolves.toBeTruthy();
    expect(rentals[0].charges.every((c) => c.payable === (c.status !== "paid"))).toBe(true);
  });
});
