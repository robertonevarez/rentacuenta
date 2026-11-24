import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import crons from "./crons";
import { chargeForLease, landlordWithLease, setup, type TestConvex } from "./test.helpers";
import type { Id } from "./_generated/dataModel";

const at = (iso: string) => Date.parse(iso);

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(at("2026-11-17T18:00:00Z"));
});
afterEach(() => {
  vi.useRealTimers();
});

async function chargesFor(t: TestConvex, leaseId: Id<"leases">) {
  return await t.run((ctx) =>
    ctx.db
      .query("charges")
      .withIndex("by_lease_period", (q) => q.eq("leaseId", leaseId))
      .collect(),
  );
}

describe("crons", () => {
  test("five jobs at the documented UTC times", () => {
    const jobs = (crons as unknown as { crons: Record<string, { schedule: { cron?: string } }> }).crons;
    expect(Object.values(jobs).map((j) => j.schedule.cron).sort()).toEqual([
      "*/10 * * * *",
      "0 15 * * *",
      "1 6 * * *",
      "17 */3 * * *",
      "7 14 * * *",
    ]);
  });
});

describe("midnight job", () => {
  test("sets today and creates each month's charge exactly once", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { dueDay: 5 });
    vi.setSystemTime(at("2026-12-01T06:01:00Z"));
    const first = await t.mutation(internal.jobs.midnight, {});
    expect(first).toMatchObject({ today: "2026-12-01", chargesCreated: 1 });
    const second = await t.mutation(internal.jobs.midnight, {});
    expect(second.chargesCreated).toBe(0);
    const charges = await chargesFor(t, a.leaseId);
    expect(charges.map((c) => [c.period, c.numRef])).toEqual([
      ["2026-11", "1"],
      ["2026-12", "2"],
    ]);
    expect(await t.query(api.appState.today, { sessionToken: a.landlord.token })).toBe("2026-12-01");
  });

  test("marks unpaid charges late only after the 3-day grace, once", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { dueDay: 10 });
    vi.setSystemTime(at("2026-11-17T06:01:00Z"));
    await t.mutation(internal.jobs.midnight, {});
    let charge = await chargeForLease(t, a.leaseId);
    expect(charge.status).toBe("late");

    const b = await landlordWithLease(t, { dueDay: 14 });
    expect((await t.mutation(internal.jobs.midnight, {})).markedLate).toBe(0);
    charge = await chargeForLease(t, b.leaseId);
    expect(charge.status).toBe("scheduled");
    vi.setSystemTime(at("2026-11-18T06:01:00Z"));
    expect((await t.mutation(internal.jobs.midnight, {})).markedLate).toBe(1);
    expect((await t.mutation(internal.jobs.midnight, {})).markedLate).toBe(0);
    await t.run(async (ctx) => {
      const paid = (await ctx.db.query("charges").collect()).filter((c) => c.status === "late");
      expect(paid).toHaveLength(2);
    });
  });

  test("does not mark late while the lease's bank account cannot receive payments", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { dueDay: 10 });
    await t.run((ctx) => ctx.db.patch(a.bankAccountId, { status: "ERROR" }));
    expect((await t.mutation(internal.jobs.midnight, {})).markedLate).toBe(0);
    expect((await chargeForLease(t, a.leaseId)).status).toBe("scheduled");
    await t.run((ctx) => ctx.db.patch(a.bankAccountId, { status: "ACTIVE" }));
    expect((await t.mutation(internal.jobs.midnight, {})).markedLate).toBe(1);
  });

  test("expires stale attempts and moves sent charges back to expired, idempotently", async () => {
    const t = setup();
    const a = await landlordWithLease(t, { dueDay: 25 });
    const charge = await chargeForLease(t, a.leaseId);
    const now = Date.now();
    const [pendingId, stuckId] = await t.run(async (ctx) => {
      await ctx.db.patch(charge._id, { status: "sent" });
      const common = {
        chargeId: charge._id,
        initiatedBy: "landlord" as const,
        amountCentavos: 1,
        numRef: charge.numRef,
        expirationSeconds: 600,
        mode: "fake" as const,
      };
      return [
        await ctx.db.insert("payment_attempts", {
          ...common,
          kind: "qr",
          status: "pending",
          expiresAt: now + 600_000,
          createdAt: now,
        }),
        await ctx.db.insert("payment_attempts", { ...common, kind: "push", status: "created", createdAt: now }),
      ];
    });
    expect(await t.mutation(internal.jobs.expireAttempt, { attemptId: pendingId })).toBe(false);
    vi.setSystemTime(now + 601_000);
    const result = await t.mutation(internal.jobs.midnight, {});
    expect(result.attemptsExpired).toBe(2);
    expect((await t.mutation(internal.jobs.midnight, {})).attemptsExpired).toBe(0);
    expect(await t.mutation(internal.jobs.expireAttempt, { attemptId: pendingId })).toBe(false);
    const [p, s, c] = await t.run(async (ctx) => [
      await ctx.db.get(pendingId),
      await ctx.db.get(stuckId),
      await ctx.db.get(charge._id),
    ] as const);
    expect([p!.status, s!.status, c!.status]).toEqual(["expired", "expired", "expired"]);
  });

  test("expires pending invites past 14 days and skips ended leases", async () => {
    const t = setup();
    const a = await landlordWithLease(t);
    await t.mutation(api.leases.end, { sessionToken: a.landlord.token, leaseId: a.leaseId, endDate: "2026-11-30" });
    await t.run((ctx) =>
      ctx.db.insert("invites", {
        fromUserId: a.landlord.userId,
        landlordPhone: "5500000000",
        unitLabel: "Casa",
        rentCentavos: 1,
        dueDay: 1,
        startDate: "2026-11-01",
        token: "tok",
        status: "pending",
        createdAt: Date.now(),
        expiresAt: Date.now() + 14 * 86_400_000,
      }),
    );
    vi.setSystemTime(at("2026-12-02T06:01:00Z"));
    const result = await t.mutation(internal.jobs.midnight, {});
    expect(result).toMatchObject({ chargesCreated: 0, invitesExpired: 1 });
    expect((await t.mutation(internal.jobs.midnight, {})).invitesExpired).toBe(0);
  });
});

describe("morning pushes", () => {
  test("due and reminder pushes go out once per charge and kind, however often the job runs", async () => {
    const t = setup();
    const due = await landlordWithLease(t, { dueDay: 17, rentCentavos: 1_250_000 });
    const reminder = await landlordWithLease(t, { dueDay: 14 });
    await landlordWithLease(t, { dueDay: 20 });
    const first = await t.mutation(internal.jobs.morningPushes, {});
    expect(first).toMatchObject({ today: "2026-11-17", dueCandidates: 1, reminderCandidates: 1, sent: 2, refused: 0 });
    const second = await t.mutation(internal.jobs.morningPushes, {});
    expect(second).toMatchObject({ dueCandidates: 0, reminderCandidates: 0, sent: 0 });

    vi.advanceTimersByTime(2_000);
    await t.finishInProgressScheduledFunctions();
    expect((await t.mutation(internal.jobs.morningPushes, {})).sent).toBe(0);

    const attempts = await t.run((ctx) => ctx.db.query("payment_attempts").collect());
    const dueCharge = await chargeForLease(t, due.leaseId);
    const reminderCharge = await chargeForLease(t, reminder.leaseId);
    expect(attempts.map((a) => [a.chargeId, a.kind, a.initiatedBy, a.status, a.phone]).sort()).toEqual(
      [
        [dueCharge._id, "push", "cron_due", "pending", due.tenantPhone],
        [reminderCharge._id, "push", "cron_reminder", "pending", reminder.tenantPhone],
      ].sort(),
    );
    expect(dueCharge.autoDuePushAt).toBeDefined();
    expect(reminderCharge.autoReminderPushAt).toBeDefined();
    expect(dueCharge.status).toBe("sent");
  });

  test("a guard refusal is recorded once as a failed attempt; unpayable leases and open pushes are skipped", async () => {
    const t = setup();
    const live = await landlordWithLease(t, { dueDay: 17 });
    await t.run((ctx) => ctx.db.patch(live.bankAccountId, { mode: "live" }));
    const inactive = await landlordWithLease(t, { dueDay: 17 });
    await t.run((ctx) => ctx.db.patch(inactive.bankAccountId, { status: "ERROR" }));
    const ended = await landlordWithLease(t, { dueDay: 17 });
    await t.run((ctx) => ctx.db.patch(ended.leaseId, { status: "ended" }));
    const asked = await landlordWithLease(t, { dueDay: 17 });
    await t.mutation(api.payments.cobrarAhora, {
      sessionToken: asked.landlord.token,
      chargeId: (await chargeForLease(t, asked.leaseId))._id,
      kind: "push",
    });

    const result = await t.mutation(internal.jobs.morningPushes, {});
    expect(result).toMatchObject({ dueCandidates: 4, sent: 0, refused: 1, skipped: 3 });
    expect(await t.mutation(internal.jobs.morningPushes, {})).toMatchObject({ dueCandidates: 2, refused: 0, sent: 0 });
    const attempts = await t.run((ctx) => ctx.db.query("payment_attempts").collect());
    expect(attempts.map((a) => [a.initiatedBy, a.status, a.failureCode ?? null]).sort()).toEqual([
      ["cron_due", "failed", "GUARD_PHONE_NOT_ALLOWED"],
      ["landlord", "created", null],
    ]);
  });
});
