import { v } from "convex/values";
import { internal } from "../_generated/api";
import { internalMutation, internalQuery } from "../_generated/server";
import { appEnv } from "../lib/env";
import { allowListPhones, openAttempt } from "../lib/payments";

/** Everything the send action needs, read in one transaction. */
export const loadForSend = internalQuery({
  args: { attemptId: v.id("payment_attempts") },
  handler: async (ctx, { attemptId }) => {
    const attempt = await ctx.db.get(attemptId);
    const charge = attempt ? await ctx.db.get(attempt.chargeId) : null;
    const lease = charge ? await ctx.db.get(charge.leaseId) : null;
    const [account, unit] = lease
      ? await Promise.all([ctx.db.get(lease.bankAccountId), ctx.db.get(lease.unitId)])
      : [null, null];
    if (!attempt || !charge || !lease || !account) return null;
    const other = await openAttempt(ctx, charge._id, attempt.kind, Date.now(), attempt._id);
    return {
      attempt,
      charge,
      lease,
      account,
      unitLabel: unit?.label ?? "",
      hasPendingAttemptOfKind: other !== null,
      allowList: await allowListPhones(ctx),
      env: appEnv(),
    };
  },
});

/** Pey accepted the request. Only a `created` attempt moves; anything else was settled meanwhile. */
export const markPending = internalMutation({
  args: {
    attemptId: v.id("payment_attempts"),
    peyTransactionId: v.optional(v.string()),
    peyCodiId: v.optional(v.string()),
    peyQrId: v.optional(v.string()),
    qrString: v.optional(v.string()),
  },
  handler: async (ctx, { attemptId, ...ids }) => {
    const attempt = await ctx.db.get(attemptId);
    if (!attempt || attempt.status !== "created") return false;
    const now = Date.now();
    const expiresAt = now + attempt.expirationSeconds * 1000;
    await ctx.db.patch(attemptId, { ...ids, status: "pending", sentAt: now, expiresAt });
    const charge = await ctx.db.get(attempt.chargeId);
    // A late charge stays late; the attempt itself shows that a request is out.
    if (charge && (charge.status === "scheduled" || charge.status === "expired")) {
      await ctx.db.patch(charge._id, { status: "sent" });
    }
    await ctx.scheduler.runAt(expiresAt + 60_000, internal.jobs.expireAttempt, { attemptId });
    return true;
  },
});

export const markFailed = internalMutation({
  args: {
    attemptId: v.id("payment_attempts"),
    failureCode: v.string(),
    failureMessage: v.optional(v.string()),
    peyRequestId: v.optional(v.string()),
  },
  handler: async (ctx, { attemptId, ...failure }) => {
    const attempt = await ctx.db.get(attemptId);
    if (!attempt || attempt.status !== "created") return false;
    await ctx.db.patch(attemptId, { ...failure, status: "failed" });
    return true;
  },
});
