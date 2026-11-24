import type { Doc, Id } from "../_generated/dataModel";
import type { QueryCtx } from "../_generated/server";
import { dueDateInLease, isRent } from "./charges";
import { leaseAllowsPayment } from "./leases";
import { computeScore, scoreHistory, scoreOutlook, type ScoreCharge, type ScoreOutlook } from "./score";
import { GRACE_DAYS, addDays, addMonths, dueDateFor, periodOf } from "./time";

/**
 * Score inputs of one tenant user: every tenant row linked to the user, across landlords, with their
 * leases (active and ended) and every rent charge of those rows. "Otros cobros" extras never count.
 */
async function tenantRentals(ctx: QueryCtx, userId: Id<"users">) {
  const tenantRows = await ctx.db
    .query("tenants")
    .withIndex("by_user", (q) => q.eq("userId", userId))
    .collect();
  const leases: Doc<"leases">[] = [];
  const charges: Doc<"charges">[] = [];
  for (const tenant of tenantRows) {
    leases.push(
      ...(await ctx.db
        .query("leases")
        .withIndex("by_tenant", (q) => q.eq("tenantId", tenant._id))
        .collect()),
    );
    charges.push(
      ...(
        await ctx.db
          .query("charges")
          .withIndex("by_tenant", (q) => q.eq("tenantId", tenant._id))
          .collect()
      ).filter(isRent),
    );
  }
  return { hasRentals: tenantRows.length > 0, leases, charges };
}

/**
 * The score of one tenant user: every charge of every tenant row linked to the user, across
 * landlords and including ended leases. Only score.mine and reports.* may import this module.
 */
export async function scoreForUser(ctx: QueryCtx, userId: Id<"users">, today: string) {
  const { hasRentals, charges } = await tenantRentals(ctx, userId);
  return { hasRentals, ...computeScore(charges, today) };
}

export type NextCharge<C extends ScoreCharge> = {
  /** The month the next step is about, as a charge (real or the lease's next one, not created yet). */
  charge: ScoreCharge;
  /** The existing charge it stands for, so the outlook replaces it instead of counting it twice. */
  replaces: C | null;
};

type LeaseTerms = Pick<Doc<"leases">, "status" | "startDate" | "endDate" | "dueDay" | "rentCentavos">;

/**
 * The month the tenant should pay next, across every rental: the soonest-due charge that does not
 * count yet (unpaid, grace not over) and can still be paid; for an active lease with none, its next
 * month, which the midnight job has not created yet. Null when no month is coming.
 */
export function nextChargeFor<C extends ScoreCharge>(
  rentals: ReadonlyArray<{ lease: LeaseTerms; charges: readonly C[] }>,
  today: string,
): NextCharge<C> | null {
  const candidates: NextCharge<C>[] = [];
  for (const { lease, charges } of rentals) {
    const open = charges
      .filter((c) => c.status !== "paid" && today <= c.graceEndDate && leaseAllowsPayment(lease, c))
      .sort((a, b) => a.dueDate.localeCompare(b.dueDate));
    if (open.length > 0) {
      candidates.push({ charge: open[0], replaces: open[0] });
      continue;
    }
    if (lease.status !== "active") continue;
    const newest = charges.reduce<string | null>((max, c) => (max === null || c.period > max ? c.period : max), null);
    let period = newest ? addMonths(newest, 1) : periodOf(lease.startDate > today ? lease.startDate : today);
    if (dueDateFor(period, lease.dueDay) < lease.startDate) period = addMonths(period, 1);
    const dueDate = dueDateFor(period, lease.dueDay);
    const graceEndDate = addDays(dueDate, GRACE_DAYS);
    if (!dueDateInLease(lease, dueDate) || graceEndDate < today) continue;
    candidates.push({
      charge: { period, dueDate, graceEndDate, amountCentavos: lease.rentCentavos, status: "scheduled" },
      replaces: null,
    });
  }
  candidates.sort((a, b) => a.charge.dueDate.localeCompare(b.charge.dueDate) || a.charge.period.localeCompare(b.charge.period));
  return candidates[0] ?? null;
}

export type ScoreNextStep = Pick<ScoreCharge, "period" | "dueDate" | "graceEndDate" | "amountCentavos"> & ScoreOutlook;

/**
 * `scoreForUser` plus what "Puntaje" shows around it: the score after each counted month and the
 * next step (the next month to pay and what paying it on time or late does to the score). Every
 * number comes from `computeScore`, so nothing here repeats the formula.
 */
export async function scoreDetailsForUser(ctx: QueryCtx, userId: Id<"users">, today: string) {
  const { hasRentals, leases, charges } = await tenantRentals(ctx, userId);
  const rentals = leases.map((lease) => ({ lease, charges: charges.filter((c) => c.leaseId === lease._id) }));
  const next = nextChargeFor(rentals, today);
  const nextStep: ScoreNextStep | null = next
    ? {
        period: next.charge.period,
        dueDate: next.charge.dueDate,
        graceEndDate: next.charge.graceEndDate,
        amountCentavos: next.charge.amountCentavos,
        ...scoreOutlook(
          charges.filter((c) => c !== next.replaces),
          next.charge,
          today,
        ),
      }
    : null;
  return { hasRentals, ...computeScore(charges, today), history: scoreHistory(charges, today), nextStep };
}
