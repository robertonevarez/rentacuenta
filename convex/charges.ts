import { v } from "convex/values";
import type { Doc, Id } from "./_generated/dataModel";
import { mutation, query, type QueryCtx } from "./_generated/server";
import { canReceivePayments } from "./lib/accounts";
import { assertOwned, requireUser, requireUserForWrite } from "./lib/auth";
import { storedToday } from "./lib/appState";
import { extraLabelFor, isRent, nextNumRef } from "./lib/charges";
import { appError } from "./lib/errors";
import { leaseAllowsPayment } from "./lib/leases";
import { isOpenAttempt, latestAttemptOf } from "./lib/payments";
import { badgeFor } from "./lib/status";
import { GRACE_DAYS, addDays, isValidDate, periodOf } from "./lib/time";
import { isValidCentavos } from "./lib/validation";
import { extraCategory } from "./schema";

/** Same ceiling as the rent the app accepts: one million pesos. */
const MAX_EXTRA_CENTAVOS = 100_000_000;
const RENT_HISTORY_LENGTH = 12;

/** Rent or extra, and the extra's category and label, for every charge projection. */
function kindFields(charge: Doc<"charges">) {
  return {
    kind: charge.kind ?? ("rent" as const),
    category: charge.category,
    label: charge.label,
  };
}

/** Extras first-due-last: newest due date first, then newest created. */
const byDueDesc = (a: Doc<"charges">, b: Doc<"charges">) =>
  b.dueDate.localeCompare(a.dueDate) || b._creationTime - a._creationTime;

/** A lease's last 12 rent charges (newest first) followed by every extra (newest first). */
async function leaseCharges(ctx: QueryCtx, leaseId: Id<"leases">) {
  const all = await ctx.db
    .query("charges")
    .withIndex("by_lease_period", (q) => q.eq("leaseId", leaseId))
    .order("desc")
    .collect();
  const rent = all.filter(isRent).slice(0, RENT_HISTORY_LENGTH);
  const extras = all.filter((c) => !isRent(c)).sort(byDueDesc);
  return [...rent, ...extras];
}

async function projectHistory(ctx: QueryCtx, charge: Doc<"charges">) {
  return {
    _id: charge._id,
    ...kindFields(charge),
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
      ...kindFields(charge),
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

/**
 * Rental detail: the lease's last 12 rent charges, newest first, then every "Otros cobros" extra,
 * newest due first. `kind` tells them apart.
 */
export const listForLease = query({
  args: { sessionToken: v.string(), leaseId: v.id("leases") },
  handler: async (ctx, args) => {
    const user = await requireUser(ctx, args.sessionToken);
    assertOwned(await ctx.db.get(args.leaseId), user);
    const charges = await leaseCharges(ctx, args.leaseId);
    return await Promise.all(charges.map((c) => projectHistory(ctx, c)));
  },
});

/**
 * Rentals the signed-in person pays or paid: every lease on a tenant row linked to their account,
 * active ones first, ended ones kept for their history and for the charges still payable (due on
 * or before the end date). The last 12 rent charges each, newest first, then every extra, newest
 * due first. Never includes the landlord's phone or CLABE.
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
          leaseCharges(ctx, lease._id),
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

/**
 * "Nuevo cobro" ("Otros cobros"): a one-off charge on the landlord's active lease, e.g. the deposit
 * or a water bill. It has its own numRef and CoDi requests, reads Pendiente/Atrasado/Pagado like
 * rent, never counts toward the score and never gets the automatic pushes.
 */
export const createExtra = mutation({
  args: {
    sessionToken: v.string(),
    leaseId: v.id("leases"),
    category: extraCategory,
    label: v.optional(v.string()),
    amountCentavos: v.number(),
    dueDate: v.string(),
  },
  handler: async (ctx, args): Promise<Id<"charges">> => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const lease = assertOwned(await ctx.db.get(args.leaseId), user);
    if (lease.status !== "active") throw appError("RENTA_TERMINADA");
    const label = extraLabelFor(args.category, args.label);
    if (label === null) throw appError("DATOS_INVALIDOS");
    if (!isValidCentavos(args.amountCentavos) || args.amountCentavos > MAX_EXTRA_CENTAVOS) {
      throw appError("DATOS_INVALIDOS");
    }
    const today = await storedToday(ctx);
    const { dueDate } = args;
    if (!isValidDate(dueDate) || dueDate < addDays(today, -366) || dueDate > addDays(today, 366)) {
      throw appError("DATOS_INVALIDOS");
    }
    if (lease.endDate !== undefined && dueDate > lease.endDate) throw appError("DATOS_INVALIDOS");
    const graceEndDate = addDays(dueDate, GRACE_DAYS);
    const account = await ctx.db.get(lease.bankAccountId);
    // Same rule as the midnight job, so a back-dated extra does not read "Pendiente" until tomorrow.
    const status = graceEndDate < today && canReceivePayments(account) ? "late" : "scheduled";
    return await ctx.db.insert("charges", {
      leaseId: lease._id,
      landlordId: lease.landlordId,
      tenantId: lease.tenantId,
      kind: "extra",
      category: args.category,
      label,
      period: periodOf(dueDate),
      dueDate,
      graceEndDate,
      amountCentavos: args.amountCentavos,
      numRef: await nextNumRef(ctx),
      status,
    });
  },
});

/**
 * "Eliminar cobro": deletes an unpaid extra with no request in flight, with its closed requests and
 * undone declarations. Rent charges and anything money already reached are refused.
 */
export const deleteExtra = mutation({
  args: { sessionToken: v.string(), chargeId: v.id("charges") },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const charge = assertOwned(await ctx.db.get(args.chargeId), user);
    if (isRent(charge)) throw appError("DATOS_INVALIDOS");
    if (charge.status === "paid") throw appError("YA_PAGADO");
    const [attempts, payment, declarations] = await Promise.all([
      ctx.db
        .query("payment_attempts")
        .withIndex("by_charge", (q) => q.eq("chargeId", charge._id))
        .collect(),
      ctx.db
        .query("payments")
        .withIndex("by_charge", (q) => q.eq("chargeId", charge._id))
        .first(),
      ctx.db
        .query("declared_payments")
        .withIndex("by_charge", (q) => q.eq("chargeId", charge._id))
        .collect(),
    ]);
    const now = Date.now();
    if (attempts.some((a) => isOpenAttempt(a, now))) throw appError("SOLICITUD_PENDIENTE");
    if (payment) throw appError("YA_PAGADO");
    for (const attempt of attempts) await ctx.db.delete(attempt._id);
    for (const declaration of declarations) await ctx.db.delete(declaration._id);
    await ctx.db.delete(charge._id);
    return null;
  },
});
