import { v } from "convex/values";
import { query } from "./_generated/server";
import { requireUser } from "./lib/auth";
import { receiptConceptFor } from "./lib/charges";
import { appError } from "./lib/errors";
import { assertCanSeeCharge, periodLabel } from "./lib/payments";

/**
 * What the device needs to draw a PDF receipt for a paid charge, for its landlord or linked tenant.
 * `concept` is null for rent (the month says what it was for) and the extra's name otherwise
 * ("Depósito en garantía", "Agua"). No CLABE and no phones.
 */
export const get = query({
  args: { sessionToken: v.string(), chargeId: v.id("charges") },
  handler: async (ctx, args) => {
    const user = await requireUser(ctx, args.sessionToken);
    const { charge, tenant } = await assertCanSeeCharge(ctx, await ctx.db.get(args.chargeId), user);
    if (charge.status !== "paid" || !charge.paidVia) throw appError("NO_ENCONTRADO");
    const [lease, landlord, payment] = await Promise.all([
      ctx.db.get(charge.leaseId),
      ctx.db.get(charge.landlordId),
      charge.paidPaymentId ? ctx.db.get(charge.paidPaymentId) : null,
    ]);
    const [unit, attempt] = await Promise.all([
      lease ? ctx.db.get(lease.unitId) : null,
      payment?.attemptId ? ctx.db.get(payment.attemptId) : null,
    ]);
    return {
      folio: `RC-${charge.numRef}`,
      landlordName: landlord?.name ?? "",
      tenantName: tenant?.name ?? "",
      unitLabel: unit?.label ?? "",
      kind: charge.kind ?? ("rent" as const),
      concept: receiptConceptFor(charge),
      period: charge.period,
      periodLabel: periodLabel(charge.period),
      amountCentavos: charge.amountCentavos,
      paidAt: charge.paidAt,
      paidDate: charge.paidDate ?? "",
      paidVia: charge.paidVia,
      dueDate: charge.dueDate,
      daysLate: charge.daysLate ?? 0,
      trackingKey: charge.paidVia === "codi" ? payment?.trackingKey : undefined,
      codiFolio: charge.paidVia === "codi" ? attempt?.peyCodiId : undefined,
    };
  },
});
