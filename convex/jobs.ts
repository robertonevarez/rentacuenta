import { v } from "convex/values";
import type { Doc, Id } from "./_generated/dataModel";
import { internalMutation, type MutationCtx } from "./_generated/server";
import { setState } from "./lib/appState";
import { ensureCharge, leaseCoversPeriod } from "./lib/charges";
import { revokeLeaseLinks } from "./lib/links";
import { GRACE_DAYS, addDays, mexicoDate, periodOf } from "./lib/time";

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
  return account?.status === "ACTIVE" ? lease : null;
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

    let markedLate = 0;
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

/** Placeholder until automatic pushes ship: records the run and counts candidates, sends nothing. */
export const morningPushes = internalMutation({
  args: {},
  handler: async (ctx) => {
    const now = Date.now();
    const today = mexicoDate(now);
    const due = await ctx.db
      .query("charges")
      .withIndex("by_due", (q) => q.eq("dueDate", today))
      .collect();
    const reminders = await ctx.db
      .query("charges")
      .withIndex("by_due", (q) => q.eq("dueDate", addDays(today, -GRACE_DAYS)))
      .collect();
    await setState(ctx, "lastMorningRun", String(now));
    return {
      today,
      dueCandidates: due.filter((c) => c.status === "scheduled" || c.status === "expired").length,
      reminderCandidates: reminders.filter((c) => c.status !== "paid").length,
      sent: 0,
    };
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
