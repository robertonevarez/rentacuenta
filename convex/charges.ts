import { v } from "convex/values";
import type { Doc } from "./_generated/dataModel";
import { query, type QueryCtx } from "./_generated/server";
import { assertOwned, requireUser } from "./lib/auth";
import { storedToday } from "./lib/appState";
import { leaseAllowsPayment } from "./lib/leases";
import { latestAttemptOf } from "./lib/payments";
import { badgeFor } from "./lib/status";
import { periodOf } from "./lib/time";

async function projectHistory(ctx: QueryCtx, charge: Doc<"charges">) {
  return {
    _id: charge._id,
    period: charge.period,
    dueDate: charge.dueDate,
    amountCentavos: charge.amountCentavos,
    status: charge.status,
    paidVia: charge.paidVia,
    paidDate: charge.paidDate,
    badge: badgeFor(charge),
    latestAttempt: await latestAttemptOf(ctx, charge._id),
  };
}

async function projectRow(ctx: QueryCtx, charge: Doc<"charges">) {
  const lease = await ctx.db.get(charge.leaseId);
  const [unit, tenant, latestAttempt] = await Promise.all([
    lease ? ctx.db.get(lease.unitId) : null,
    ctx.db.get(charge.tenantId),
    latestAttemptOf(ctx, charge._id),
  ]);
  return {
    row: {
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
      latestAttempt,
      leaseEnded: lease?.status === "ended",
    },
    leaseActive: lease?.status === "active",
    tenantCanPay: lease !== null && leaseAllowsPayment(lease, charge),
  };
}

type Row = Awaited<ReturnType<typeof projectRow>>["row"];

const byDueThenUnit = (a: Row, b: Row) =>
  a.dueDate.localeCompare(b.dueDate) || a.unitLabel.localeCompare(b.unitLabel, "es");

const UNPAID_STATUSES = ["scheduled", "sent", "expired", "late"] as const;

/**
 * Landlord home ("Cobros"). `rows` is the shown month only (its totals are computed from them);
 * `overdue` is every unpaid charge from an earlier month the tenant can still pay (`leaseAllowsPayment`:
 * the lease is active, or ended with the charge due by its end date), oldest first. `leaseEnded` on a
 * row lets the app say the rental ended. Never includes score data.
 */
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
    const rows = (await Promise.all(charges.map((c) => projectRow(ctx, c)))).map((r) => r.row);
    rows.sort(byDueThenUnit);

    const earlier = [];
    for (const status of UNPAID_STATUSES) {
      earlier.push(
        ...(await ctx.db
          .query("charges")
          .withIndex("by_landlord_status_period", (q) =>
            q.eq("landlordId", user._id).eq("status", status).lt("period", period),
          )
          .collect()),
      );
    }
    const overdue = (await Promise.all(earlier.map((c) => projectRow(ctx, c))))
      .filter((r) => r.tenantCanPay)
      .map((r) => r.row);
    overdue.sort(byDueThenUnit);
    return { today, period, rows, overdue };
  },
});
/**
 * Charge detail for its landlord: the Cobros row plus the active declaration, if any ("Pagado · sin
 * CoDi"), so the app can show the method and offer "Deshacer".
 */
export const getForLandlord = query({
  args: { sessionToken: v.string(), chargeId: v.id("charges") },
  handler: async (ctx, args) => {
    const user = await requireUser(ctx, args.sessionToken);
    const charge = assertOwned(await ctx.db.get(args.chargeId), user);
    const { row, leaseActive } = await projectRow(ctx, charge);
    const declarations = await ctx.db
      .query("declared_payments")
      .withIndex("by_charge", (q) => q.eq("chargeId", charge._id))
      .collect();
    const active = charge.paidVia === "declared" ? declarations.find((d) => d.undoneAt === undefined) : undefined;
    return {
      ...row,
      leaseActive,
      graceEndDate: charge.graceEndDate,
      daysLate: charge.daysLate,
      declared: active
        ? { paidDate: active.paidDate, method: active.method, note: active.note, declaredAt: active.declaredAt }
        : null,
    };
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
    return await Promise.all(charges.map((c) => projectHistory(ctx, c)));
  },
});

/**
 * Rentals the signed-in person pays or paid: every lease on a tenant row linked to their account,
 * active ones first, ended ones kept for their history and for the charges still payable (due on
 * or before the end date). The last 12 charges each, newest first. Never includes the landlord's
 * phone or CLABE.
 */
export const listForTenant = query({
  args: { sessionToken: v.string() },
  handler: async (ctx, { sessionToken }) => {
    const user = await requireUser(ctx, sessionToken);
    const tenantRows = await ctx.db
      .query("tenants")
      .withIndex("by_user", (q) => q.eq("userId", user._id))
      .collect();
    const rentals = [];
    for (const tenant of tenantRows) {
      const leases = await ctx.db
        .query("leases")
        .withIndex("by_tenant", (q) => q.eq("tenantId", tenant._id))
        .collect();
      for (const lease of leases) {
        const [unit, landlord, charges] = await Promise.all([
          ctx.db.get(lease.unitId),
          ctx.db.get(lease.landlordId),
          ctx.db
            .query("charges")
            .withIndex("by_lease_period", (q) => q.eq("leaseId", lease._id))
            .order("desc")
            .take(12),
        ]);
        rentals.push({
          leaseId: lease._id,
          unitLabel: unit?.label ?? "",
          landlordName: landlord?.name ?? "",
          rentCentavos: lease.rentCentavos,
          dueDay: lease.dueDay,
          startDate: lease.startDate,
          endDate: lease.endDate,
          status: lease.status,
          charges: await Promise.all(
            charges.map(async (c) => ({ ...(await projectHistory(ctx, c)), payable: c.status !== "paid" && leaseAllowsPayment(lease, c) })),
          ),
        });
      }
    }
    rentals.sort(
      (a, b) =>
        Number(a.status !== "active") - Number(b.status !== "active") ||
        a.unitLabel.localeCompare(b.unitLabel, "es"),
    );
    return rentals;
  },
});
