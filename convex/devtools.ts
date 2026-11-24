import { v } from "convex/values";
import { internal } from "./_generated/api";
import type { Doc } from "./_generated/dataModel";
import { internalMutation, mutation, type MutationCtx } from "./_generated/server";
import { requireUserForWrite } from "./lib/auth";
import { appEnv, peyMode } from "./lib/env";
import { appError } from "./lib/errors";
import { conceptForCharge } from "./lib/payments";
import { paymentPayload } from "./pey/fake";

/** Schedules the signed webhook Pey would send when the payer approves the attempt. */
async function schedulePaymentWebhook(ctx: MutationCtx, attempt: Doc<"payment_attempts">, charge: Doc<"charges">) {
  const lease = await ctx.db.get(charge.leaseId);
  const [account, unit] = lease
    ? await Promise.all([ctx.db.get(lease.bankAccountId), ctx.db.get(lease.unitId)])
    : [null, null];
  const body = JSON.stringify(
    paymentPayload({
      kind: attempt.kind,
      amountCentavos: attempt.amountCentavos,
      numRef: attempt.numRef,
      concept: conceptForCharge(charge, unit?.label ?? ""),
      peyTransactionId: attempt.peyTransactionId,
      peyQrId: attempt.peyQrId,
      bankAccountId: account?.peyBankAccountId,
      datePaidMs: Date.now(),
      externalMetadata: { chargeId: charge._id, attemptId: attempt._id, env: appEnv() },
    }),
  );
  await ctx.scheduler.runAfter(0, internal.pey.fake.deliverWebhook, { body });
}

/** Fake mode only: Pey "pays" a pending attempt by sending a signed webhook to this deployment. */
export const simulatePayment = mutation({
  args: { sessionToken: v.string(), attemptId: v.id("payment_attempts") },
  handler: async (ctx, args) => {
    if (peyMode() !== "fake") throw appError("SOLO_MODO_FAKE");
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const attempt = await ctx.db.get(args.attemptId);
    const charge = attempt ? await ctx.db.get(attempt.chargeId) : null;
    if (!attempt || !charge) throw appError("NO_ENCONTRADO");
    const tenant = await ctx.db.get(charge.tenantId);
    if (charge.landlordId !== user._id && tenant?.userId !== user._id) throw appError("NO_ENCONTRADO");
    if (attempt.status !== "pending") throw appError("DATOS_INVALIDOS");
    await schedulePaymentWebhook(ctx, attempt, charge);
    return null;
  },
});

/** `FAKE_PEY_AUTOPAY_SECONDS`: pays a fake attempt that is still pending when its timer fires. */
export const autopay = internalMutation({
  args: { attemptId: v.id("payment_attempts") },
  handler: async (ctx, { attemptId }) => {
    if (peyMode() !== "fake") return false;
    const attempt = await ctx.db.get(attemptId);
    const charge = attempt ? await ctx.db.get(attempt.chargeId) : null;
    if (!attempt || !charge || attempt.status !== "pending" || attempt.mode !== "fake") return false;
    if (charge.status === "paid") return false;
    await schedulePaymentWebhook(ctx, attempt, charge);
    return true;
  },
});
