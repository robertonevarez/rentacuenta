import { v } from "convex/values";
import { query } from "./_generated/server";
import { assertOwned, requireUser } from "./lib/auth";
import { storedToday } from "./lib/appState";
import { badgeFor } from "./lib/status";
import { periodOf } from "./lib/time";

/** Landlord home ("Cobros"). Never includes score data. */
export const listForLandlord = query({
  args: { sessionToken: v.string(), period: v.optional(v.string()) },
  handler: async (ctx, args) => {
    const user = await requireUser(ctx, args.sessionToken);
    const today = await storedToday(ctx);
    const period = args.period && /^\d{4}-\d{2}$/.test(args.period) ? args.period : periodOf(today);
    const charges = await ctx.db
      .query("charges")
      .withIndex("by_landlord_period", (q) => q.eq("landlordId", user._id).eq("period", period))
      .collect();
    const rows = await Promise.all(
      charges.map(async (charge) => {
        const lease = await ctx.db.get(charge.leaseId);
        const [unit, tenant, latestAttempt] = await Promise.all([
          lease ? ctx.db.get(lease.unitId) : null,
          ctx.db.get(charge.tenantId),
          ctx.db
            .query("payment_attempts")
            .withIndex("by_charge", (q) => q.eq("chargeId", charge._id))
            .order("desc")
            .first(),
        ]);
        return {
          _id: charge._id,
          leaseId: charge.leaseId,
          unitLabel: unit?.label ?? "",
          tenantName: tenant?.name ?? "",
          period: charge.period,
          dueDate: charge.dueDate,
          amountCentavos: charge.amountCentavos,
          status: charge.status,
          paidVia: charge.paidVia,
          paidDate: charge.paidDate,
          badge: badgeFor(charge),
          latestAttempt: latestAttempt
            ? { _id: latestAttempt._id, kind: latestAttempt.kind, status: latestAttempt.status }
            : null,
        };
      }),
    );
    rows.sort((a, b) => a.dueDate.localeCompare(b.dueDate) || a.unitLabel.localeCompare(b.unitLabel, "es"));
    return { today, period, rows };
  },
});

/** Rental detail: the lease's last 12 charges, newest first. */
export const listForLease = query({
  args: { sessionToken: v.string(), leaseId: v.id("leases") },
  handler: async (ctx, args) => {
    const user = await requireUser(ctx, args.sessionToken);
    assertOwned(await ctx.db.get(args.leaseId), user);
    const charges = await ctx.db
      .query("charges")
      .withIndex("by_lease_period", (q) => q.eq("leaseId", args.leaseId))
      .order("desc")
      .take(12);
    return charges.map((charge) => ({
      _id: charge._id,
      period: charge.period,
      dueDate: charge.dueDate,
      amountCentavos: charge.amountCentavos,
      status: charge.status,
      paidVia: charge.paidVia,
      paidDate: charge.paidDate,
      badge: badgeFor(charge),
    }));
  },
});
