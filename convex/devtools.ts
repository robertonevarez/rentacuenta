import { v } from "convex/values";
import { internal } from "./_generated/api";
import { mutation } from "./_generated/server";
import { requireUserForWrite } from "./lib/auth";
import { appEnv, peyMode } from "./lib/env";
import { appError } from "./lib/errors";
import { paymentPayload } from "./pey/fake";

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
    const lease = await ctx.db.get(charge.leaseId);
    const account = lease ? await ctx.db.get(lease.bankAccountId) : null;
    const body = JSON.stringify(
      paymentPayload({
        kind: attempt.kind,
        amountCentavos: attempt.amountCentavos,
        numRef: attempt.numRef,
        concept: `Renta ${charge.period}`,
        peyTransactionId: attempt.peyTransactionId,
        peyQrId: attempt.peyQrId,
        bankAccountId: account?.peyBankAccountId,
        datePaidMs: Date.now(),
        externalMetadata: { chargeId: charge._id, attemptId: attempt._id, env: appEnv() },
      }),
    );
    await ctx.scheduler.runAfter(0, internal.pey.fake.deliverWebhook, { body });
    return null;
  },
});
