import type { Doc, Id } from "../_generated/dataModel";
import type { MutationCtx } from "../_generated/server";
import { getState, setState } from "./appState";
import { GRACE_DAYS, addDays, dueDateFor, periodOf } from "./time";

const MAX_NUM_REF = 9_999_999;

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

export function leaseCoversPeriod(lease: Doc<"leases">, period: string): boolean {
  if (lease.status !== "active") return false;
  if (period < periodOf(lease.startDate)) return false;
  if (lease.endDate && period > periodOf(lease.endDate)) return false;
  return true;
}

/** Inserts the lease's charge for `period` unless it already exists. Returns the new id or null. */
export async function ensureCharge(
  ctx: MutationCtx,
  lease: Doc<"leases">,
  period: string,
): Promise<Id<"charges"> | null> {
  const existing = await ctx.db
    .query("charges")
    .withIndex("by_lease_period", (q) => q.eq("leaseId", lease._id).eq("period", period))
    .first();
  if (existing) return null;
  const dueDate = dueDateFor(period, lease.dueDay);
  return await ctx.db.insert("charges", {
    leaseId: lease._id,
    landlordId: lease.landlordId,
    tenantId: lease.tenantId,
    period,
    dueDate,
    graceEndDate: addDays(dueDate, GRACE_DAYS),
    amountCentavos: lease.rentCentavos,
    numRef: await nextNumRef(ctx),
    status: "scheduled",
  });
}
