import { v } from "convex/values";
import type { Doc, Id } from "./_generated/dataModel";
import { internalMutation, type MutationCtx } from "./_generated/server";
import { canReceivePayments } from "./lib/accounts";
import { setState } from "./lib/appState";
import { ensureCharge, isRent, leaseCoversPeriod } from "./lib/charges";
import { revokeLeaseLinks } from "./lib/links";
import { notifyDueTomorrow, notifyLate } from "./lib/notifications";
import { openAttempt, requestPayment } from "./lib/payments";
import { GRACE_DAYS, addDays, mexicoDate, mexicoTimeMs, periodOf } from "./lib/time";

/** Hour (Mexico City) at which notifications decided overnight are delivered. */
const NOTIFY_HOUR = 9;

const STUCK_CREATED_MS = 5 * 60_000;

/** A sent charge whose attempts have all stopped being pending goes back to "expired". */
async function settleChargeAfterExpiry(ctx: MutationCtx, chargeId: Id<"charges">) {
  const charge = await ctx.db.get(chargeId);
  if (!charge || charge.status !== "sent") return;
  const attempts = await ctx.db
    .query("payment_attempts")
    .withIndex("by_charge", (q) => q.eq("chargeId", chargeId))
    .collect();
  if (!attempts.some((a) => a.status === "pending")) {
    await ctx.db.patch(chargeId, { status: "expired" });
  }
}

/** The lease if it is active and its bank account can receive payments, else null. */
async function payableLease(ctx: MutationCtx, leaseId: Id<"leases">): Promise<Doc<"leases"> | null> {
  const lease = await ctx.db.get(leaseId);
  if (!lease || lease.status !== "active") return null;
  const account = await ctx.db.get(lease.bankAccountId);
  return canReceivePayments(account) ? lease : null;
}

export const midnight = internalMutation({
  args: {},
  handler: async (ctx) => {
    const now = Date.now();
    const today = mexicoDate(now);
    const period = periodOf(today);
    await setState(ctx, "today", today);

    let chargesCreated = 0;
    let leasesEnded = 0;
    const leases = await ctx.db
      .query("leases")
      .withIndex("by_status", (q) => q.eq("status", "active"))
      .collect();
    for (const lease of leases) {
      if (lease.endDate && lease.endDate < today) {
        await ctx.db.patch(lease._id, { status: "ended" });
        await revokeLeaseLinks(ctx, lease, now);
        leasesEnded++;
        continue;
      }
      if (leaseCoversPeriod(lease, period) && (await ensureCharge(ctx, lease, period))) {
        chargesCreated++;
      }
    }

    // Extras are marked late too, by the same rule, so they read "Atrasado" like rent; nothing is sent.
    let markedLate = 0;
    const lateNotifyAt = mexicoTimeMs(today, NOTIFY_HOUR);
    const lastDueStillInGrace = addDays(today, -GRACE_DAYS);
    const canPay = new Map<Id<"leases">, Doc<"leases"> | null>();
    for (const status of ["scheduled", "sent", "expired"] as const) {
      const overdue = await ctx.db
        .query("charges")
        .withIndex("by_status_due", (q) => q.eq("status", status).lt("dueDate", lastDueStillInGrace))
        .collect();
      for (const charge of overdue) {
        if (charge.graceEndDate >= today) continue;
        if (!canPay.has(charge.leaseId)) canPay.set(charge.leaseId, await payableLease(ctx, charge.leaseId));
        const lease = canPay.get(charge.leaseId);
        // A tenant who could not pay (lease over, or the landlord's account not ACTIVE) is never marked late.
        if (!lease || (lease.endDate && charge.dueDate > lease.endDate)) continue;
        await ctx.db.patch(charge._id, { status: "late" });
        await notifyLate(ctx, charge, lateNotifyAt);
        markedLate++;
      }
    }

    let attemptsExpired = 0;
    const pending = await ctx.db
      .query("payment_attempts")
      .withIndex("by_status_expires", (q) => q.eq("status", "pending").lt("expiresAt", now))
      .collect();
    const created = await ctx.db
      .query("payment_attempts")
      .withIndex("by_status_expires", (q) => q.eq("status", "created"))
      .collect();
    const stuck = created.filter((a) => a.createdAt < now - STUCK_CREATED_MS);
    for (const attempt of [...pending, ...stuck]) {
      await ctx.db.patch(attempt._id, { status: "expired" });
      await settleChargeAfterExpiry(ctx, attempt.chargeId);
      attemptsExpired++;
    }

    let invitesExpired = 0;
    const invites = await ctx.db.query("invites").collect();
    for (const invite of invites) {
      if (invite.status === "pending" && invite.expiresAt <= now) {
        await ctx.db.patch(invite._id, { status: "expired" });
        invitesExpired++;
      }
    }

    await setState(ctx, "lastMidnightRun", String(now));
    return { today, chargesCreated, leasesEnded, markedLate, attemptsExpired, invitesExpired };
  },
});

/**
 * 08:07: the due-day push and the end-of-grace reminder, each at most once per rent charge ("Otros
 * cobros" extras are only ever requested by a person). The claim
 * marker is written in the same transaction that inserts the attempt and schedules the send, so a
 * re-run or an overlapping run cannot send twice. A guard refusal is stored as a failed attempt.
 */
export const morningPushes = internalMutation({
  args: {},
  handler: async (ctx) => {
    const now = Date.now();
    const today = mexicoDate(now);
    const due = (
      await ctx.db
        .query("charges")
        .withIndex("by_due", (q) => q.eq("dueDate", today))
        .collect()
    ).filter(
      (c) =>
        isRent(c) && !c.demoLive && (c.status === "scheduled" || c.status === "expired") && c.autoDuePushAt === undefined,
    );
    const reminders = (
      await ctx.db
        .query("charges")
        .withIndex("by_due", (q) => q.eq("dueDate", addDays(today, -GRACE_DAYS)))
        .collect()
    ).filter((c) => isRent(c) && !c.demoLive && c.status !== "paid" && c.autoReminderPushAt === undefined);

    let sent = 0;
    let refused = 0;
    let skipped = 0;
    const candidates = [
      ...due.map((charge) => ({ charge, initiatedBy: "cron_due" as const })),
      ...reminders.map((charge) => ({ charge, initiatedBy: "cron_reminder" as const })),
    ];
    for (const { charge, initiatedBy } of candidates) {
      const claim = initiatedBy === "cron_due" ? { autoDuePushAt: now } : { autoReminderPushAt: now };
      const lease = await payableLease(ctx, charge.leaseId);
      // Not claimed: once the account is ACTIVE again a later run the same day may still send.
      if (!lease) {
        skipped++;
        continue;
      }
      if (await openAttempt(ctx, charge._id, "push", now)) {
        await ctx.db.patch(charge._id, claim);
        skipped++;
        continue;
      }
      const [account, tenant] = await Promise.all([ctx.db.get(lease.bankAccountId), ctx.db.get(charge.tenantId)]);
      await ctx.db.patch(charge._id, claim);
      const result = await requestPayment(
        ctx,
        { charge, lease, account: account!, kind: "push", phone: tenant?.phone, initiatedBy },
        "record",
      );
      if (result.refused) refused++;
      else sent++;
    }
    await setState(ctx, "lastMorningRun", String(now));
    return { today, dueCandidates: due.length, reminderCandidates: reminders.length, sent, refused, skipped };
  },
});

/**
 * 09:00: "Renta por vencer" to the tenant of every unpaid charge (rent and extras) due tomorrow.
 * The notifications log keeps a re-run from telling anyone twice.
 */
export const dueTomorrowReminders = internalMutation({
  args: {},
  handler: async (ctx) => {
    const today = mexicoDate(Date.now());
    const charges = await ctx.db
      .query("charges")
      .withIndex("by_due", (q) => q.eq("dueDate", addDays(today, 1)))
      .collect();
    const leases = new Map<Id<"leases">, Doc<"leases"> | null>();
    let queued = 0;
    for (const charge of charges) {
      if (charge.status === "paid") continue;
      if (!leases.has(charge.leaseId)) leases.set(charge.leaseId, await ctx.db.get(charge.leaseId));
      const lease = leases.get(charge.leaseId);
      if (lease && (await notifyDueTomorrow(ctx, charge, lease))) queued++;
    }
    return { today, candidates: charges.length, queued };
  },
});

export const expireAttempt = internalMutation({
  args: { attemptId: v.id("payment_attempts") },
  handler: async (ctx, { attemptId }) => {
    const attempt = await ctx.db.get(attemptId);
    if (!attempt || attempt.status !== "pending") return false;
    if (attempt.expiresAt !== undefined && attempt.expiresAt > Date.now()) return false;
    await ctx.db.patch(attemptId, { status: "expired" });
    await settleChargeAfterExpiry(ctx, attempt.chargeId);
    return true;
  },
});
