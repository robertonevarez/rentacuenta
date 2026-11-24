import { v } from "convex/values";
import type { Doc, Id } from "./_generated/dataModel";
import { mutation, query, type QueryCtx } from "./_generated/server";
import { canReceivePayments } from "./lib/accounts";
import { assertOwned, requireUser, requireUserForWrite } from "./lib/auth";
import { storedToday } from "./lib/appState";
import { extraLabelFor, isRent, nextNumRef } from "./lib/charges";
import { appError } from "./lib/errors";
import { leaseAllowsPayment } from "./lib/leases";
import { notifyNewCharge } from "./lib/notifications";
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
const PERIOD_PATTERN = /^\d{4}-\d{2}$/;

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
    const period = args.period && PERIOD_PATTERN.test(args.period) ? args.period : periodOf(today);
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
    // Historial's row on Cobros shows once there is a month before the current one to look back on.
    const earliest = await ctx.db
      .query("charges")
      .withIndex("by_landlord_period", (q) => q.eq("landlordId", user._id).lt("period", periodOf(today)))
      .first();
    return { today, period, rows, overdue, hasHistory: earliest !== null };
  },
});


/**
 * Historial, one month: every charge (rent and extras) whose period is `period`, in the shape of the
 * `listForLandlord` rows, earliest due first. Unlike Cobros it never adds earlier unpaid months, so
 * the month's rows add up to its line in `historyForLandlord`. Charges of ended leases and of
 * tenants that are gone are included; leases the landlord pays are not (they are on another
 * landlord's row).
 */
export const listForLandlordMonth = query({
  args: { sessionToken: v.string(), period: v.string() },
  handler: async (ctx, args) => {
    const user = await requireUser(ctx, args.sessionToken);
    if (!PERIOD_PATTERN.test(args.period)) throw appError("DATOS_INVALIDOS");
    const today = await storedToday(ctx);
    const charges = await ctx.db
      .query("charges")
      .withIndex("by_landlord_period", (q) => q.eq("landlordId", user._id).eq("period", args.period))
      .collect();
    const rows = (await Promise.all(charges.map((c) => projectRow(ctx, c)))).map((r) => r.row);
    rows.sort(byDueThenUnit);
    return { today, period: args.period, rows };
  },
});

type MonthSummary = {
  period: string;
  collectedCentavos: number;
  dueCentavos: number;
  chargeCount: number;
  paidCount: number;
  lateCount: number;
};

/**
 * Historial: what the landlord collected month by month, newest first, from the first charged month
 * through the current one. A charge belongs to the month it was due (its period), as in Cobros, so
 * each month matches what Cobros showed then. `collectedCentavos` counts charges paid with CoDi or
 * marked paid without it; `dueCentavos` is every charge of the month, rent and extras. `years` has
 * the same totals per calendar year, newest first. Months after the current one (an extra dated
 * ahead) are left out until they come.
 */
export const historyForLandlord = query({
  args: { sessionToken: v.string() },
  handler: async (ctx, args) => {
    const user = await requireUser(ctx, args.sessionToken);
    const today = await storedToday(ctx);
    const period = periodOf(today);
    const charges = await ctx.db
      .query("charges")
      .withIndex("by_landlord_period", (q) => q.eq("landlordId", user._id).lte("period", period))
      .order("desc")
      .collect();
    const months: MonthSummary[] = [];
    for (const charge of charges) {
      let month = months[months.length - 1];
      if (month?.period !== charge.period) {
        month = { period: charge.period, collectedCentavos: 0, dueCentavos: 0, chargeCount: 0, paidCount: 0, lateCount: 0 };
        months.push(month);
      }
      month.chargeCount += 1;
      month.dueCentavos += charge.amountCentavos;
      if (charge.status === "paid") {
        month.paidCount += 1;
        month.collectedCentavos += charge.amountCentavos;
      } else if (charge.status === "late") {
        month.lateCount += 1;
      }
    }
    const years: { year: string; collectedCentavos: number; dueCentavos: number }[] = [];
    for (const month of months) {
      const year = month.period.slice(0, 4);
      let total = years[years.length - 1];
      if (total?.year !== year) {
        total = { year, collectedCentavos: 0, dueCentavos: 0 };
        years.push(total);
      }
      total.collectedCentavos += month.collectedCentavos;
      total.dueCentavos += month.dueCentavos;
    }
    return { today, period, months, years };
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
    const chargeId = await ctx.db.insert("charges", {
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
    await notifyNewCharge(ctx, (await ctx.db.get(chargeId))!, user.name);
    return chargeId;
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
