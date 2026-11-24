import { v } from "convex/values";
import { query } from "./_generated/server";
import { requireUser } from "./lib/auth";
import { appError } from "./lib/errors";
import { assertCanSeeCharge } from "./lib/payments";

/**
 * One payment request, live: the "Cobrar ahora" sheet and "Pagar" watch it for the QR, the countdown
 * and the moment the charge turns paid. For the charge's landlord or linked tenant only. Never
 * carries the CLABE, phones or Pey's raw error text.
 */
export const get = query({
  args: { sessionToken: v.string(), attemptId: v.id("payment_attempts") },
  handler: async (ctx, args) => {
    const user = await requireUser(ctx, args.sessionToken);
    const attempt = await ctx.db.get(args.attemptId);
    if (!attempt) throw appError("NO_ENCONTRADO");
    const { charge, tenant } = await assertCanSeeCharge(ctx, await ctx.db.get(attempt.chargeId), user);
    const lease = await ctx.db.get(charge.leaseId);
    const unit = lease ? await ctx.db.get(lease.unitId) : null;
    return {
      _id: attempt._id,
      kind: attempt.kind,
      status: attempt.status,
      qrString: attempt.qrString,
      expiresAt: attempt.expiresAt,
      failureCode: attempt.failureCode,
      amountCentavos: attempt.amountCentavos,
      chargeId: charge._id,
      chargeStatus: charge.status,
      paidAt: attempt.paidAt ?? charge.paidAt,
      tenantName: tenant?.name ?? "",
      unitLabel: unit?.label ?? "",
      chargeKind: charge.kind ?? ("rent" as const),
      chargeLabel: charge.label,
      chargePeriod: charge.period,
    };
  },
});
