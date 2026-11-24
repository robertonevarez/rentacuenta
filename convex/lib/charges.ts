import type { Doc, Id } from "../_generated/dataModel";
import type { MutationCtx } from "../_generated/server";
import { getState, setState } from "./appState";
import { GRACE_DAYS, addDays, dueDateFor, nextPeriod, periodOf } from "./time";

const MAX_NUM_REF = 9_999_999;

/** Monthly rent, as opposed to an "Otros cobros" extra. Charges stored before extras have no kind. */
export function isRent(charge: Pick<Doc<"charges">, "kind">): boolean {
  return charge.kind !== "extra";
}

export type ExtraCategory = NonNullable<Doc<"charges">["category"]>;

const CATEGORY_LABELS: Record<Exclude<ExtraCategory, "other">, string> = {
  deposit: "Depósito",
  maintenance: "Mantenimiento",
  water: "Agua",
  electricity: "Luz",
  gas: "Gas",
};

/** Keeps "Agua nov 2026 Depto 3"-style CoDi concepts within 40 characters for most unit labels. */
export const MAX_EXTRA_LABEL_LENGTH = 24;

/** The stored label of an extra: the category's name, or the trimmed "Otro" text. Null when invalid. */
export function extraLabelFor(category: ExtraCategory, label: string | undefined): string | null {
  if (category !== "other") return CATEGORY_LABELS[category];
  const trimmed = (label ?? "").replace(/\s+/g, " ").trim();
  if (trimmed.length === 0 || trimmed.length > MAX_EXTRA_LABEL_LENGTH) return null;
  return trimmed;
}

/** What a receipt says the money was for: null for rent (the month says it), else the extra's name. */
export function receiptConceptFor(charge: Pick<Doc<"charges">, "kind" | "category" | "label">): string | null {
  if (isRent(charge)) return null;
  if (charge.category === "deposit") return "Depósito en garantía";
  return charge.label ?? "Otro cobro";
}

/** The lease's monthly rent charge for `period`, ignoring extras due that month. */
export async function rentChargeFor(
  ctx: MutationCtx,
  leaseId: Id<"leases">,
  period: string,
): Promise<Doc<"charges"> | null> {
  const charges = await ctx.db
    .query("charges")
    .withIndex("by_lease_period", (q) => q.eq("leaseId", leaseId).eq("period", period))
    .collect();
  return charges.find(isRent) ?? null;
}

export async function nextNumRef(ctx: MutationCtx): Promise<string> {
  let seq = Number((await getState(ctx, "numRefSeq")) ?? "0");
  for (let i = 0; i < 1000; i++) {
    seq = (seq % MAX_NUM_REF) + 1;
    const candidate = String(seq);
    const inUse = await ctx.db
      .query("charges")
      .withIndex("by_num_ref", (q) => q.eq("numRef", candidate))
      .first();
    if (!inUse) {
      await setState(ctx, "numRefSeq", candidate);
      return candidate;
    }
  }
  throw new Error("No free numRef found");
}

/**
 * The only start date a new lease may have: today, unless this month's pay day has already
 * passed, then the 1st of next month, so a new lease never opens with an overdue charge.
 */
export function leaseStartDateFor(today: string, dueDay: number): string {
  const period = periodOf(today);
  if (dueDateFor(period, dueDay) >= today) return today;
  return `${nextPeriod(period)}-01`;
}

type LeaseTerms = Pick<Doc<"leases">, "startDate" | "endDate" | "dueDay">;

export function dueDateInLease(lease: LeaseTerms, dueDate: string): boolean {
  if (dueDate < lease.startDate) return false;
  if (lease.endDate && dueDate > lease.endDate) return false;
  return true;
}

export function leaseCoversPeriod(lease: Doc<"leases">, period: string): boolean {
  if (lease.status !== "active") return false;
  return dueDateInLease(lease, dueDateFor(period, lease.dueDay));
}

function chargeTerms(lease: Doc<"leases">, period: string) {
  const dueDate = dueDateFor(period, lease.dueDay);
  return { dueDate, graceEndDate: addDays(dueDate, GRACE_DAYS), amountCentavos: lease.rentCentavos };
}

/** Inserts the lease's rent charge for `period` unless it already exists. Returns the new id or null. */
export async function ensureCharge(
  ctx: MutationCtx,
  lease: Doc<"leases">,
  period: string,
): Promise<Id<"charges"> | null> {
  if (!dueDateInLease(lease, dueDateFor(period, lease.dueDay))) return null;
  if (await rentChargeFor(ctx, lease._id, period)) return null;
  return await ctx.db.insert("charges", {
    leaseId: lease._id,
    landlordId: lease.landlordId,
    tenantId: lease.tenantId,
    period,
    ...chargeTerms(lease, period),
    numRef: await nextNumRef(ctx),
    status: "scheduled",
  });
}

/** Unpaid, never requested or with every request over: safe to re-derive. */
export async function isChargeEditable(ctx: MutationCtx, charge: Doc<"charges">): Promise<boolean> {
  if (charge.status !== "scheduled" && charge.status !== "expired") return false;
  const attempts = await ctx.db
    .query("payment_attempts")
    .withIndex("by_charge", (q) => q.eq("chargeId", charge._id))
    .collect();
  return !attempts.some((a) => a.status === "created" || a.status === "pending");
}

/** Editable, and no money or declaration ever pointed at it, so deleting loses no history. */
async function removeChargeIfUntouched(ctx: MutationCtx, charge: Doc<"charges">): Promise<boolean> {
  if (!(await isChargeEditable(ctx, charge))) return false;
  const [payment, declared] = await Promise.all([
    ctx.db
      .query("payments")
      .withIndex("by_charge", (q) => q.eq("chargeId", charge._id))
      .first(),
    ctx.db
      .query("declared_payments")
      .withIndex("by_charge", (q) => q.eq("chargeId", charge._id))
      .first(),
  ]);
  if (payment || declared) return false;
  const attempts = await ctx.db
    .query("payment_attempts")
    .withIndex("by_charge", (q) => q.eq("chargeId", charge._id))
    .collect();
  for (const attempt of attempts) await ctx.db.delete(attempt._id);
  await ctx.db.delete(charge._id);
  return true;
}

/** Deletes the lease's untouched charges due after its end date. */
export async function removeChargesAfterEnd(ctx: MutationCtx, lease: Doc<"leases">): Promise<number> {
  const endDate = lease.endDate;
  if (!endDate) return 0;
  const charges = await ctx.db
    .query("charges")
    .withIndex("by_lease_period", (q) => q.eq("leaseId", lease._id).gte("period", periodOf(endDate)))
    .collect();
  let removed = 0;
  for (const charge of charges) {
    if (charge.dueDate > endDate && (await removeChargeIfUntouched(ctx, charge))) removed++;
  }
  return removed;
}

/**
 * Brings the current period's charge in line with the lease's terms after they change: re-derives
 * amount and dates while the charge is still editable, drops it when the lease no longer covers the
 * period, and creates it when the lease now does.
 */
export async function syncCurrentCharge(ctx: MutationCtx, lease: Doc<"leases">, today: string): Promise<void> {
  const period = periodOf(today);
  const charge = await rentChargeFor(ctx, lease._id, period);
  if (!charge) {
    if (leaseCoversPeriod(lease, period)) await ensureCharge(ctx, lease, period);
    return;
  }
  if (!leaseCoversPeriod(lease, period)) {
    await removeChargeIfUntouched(ctx, charge);
    return;
  }
  if (await isChargeEditable(ctx, charge)) await ctx.db.patch(charge._id, chargeTerms(lease, period));
}
