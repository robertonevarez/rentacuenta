import { v } from "convex/values";
import type { Doc, Id } from "./_generated/dataModel";
import { mutation, type MutationCtx } from "./_generated/server";
import { canReceivePayments } from "./lib/accounts";
import { storedToday } from "./lib/appState";
import { requireUserForWrite } from "./lib/auth";
import { appError } from "./lib/errors";
import { isOpenAttempt } from "./lib/payments";
import { daysBetween, isValidDate } from "./lib/time";

const MAX_NOTE_LENGTH = 200;

async function ownedCharge(ctx: MutationCtx, user: Doc<"users">, chargeId: Id<"charges">) {
  const charge = await ctx.db.get(chargeId);
  if (!charge || charge.landlordId !== user._id) throw appError("NO_ENCONTRADO");
  return charge;
}

async function chargeAttempts(ctx: MutationCtx, chargeId: Id<"charges">) {
  return await ctx.db
    .query("payment_attempts")
    .withIndex("by_charge", (q) => q.eq("chargeId", chargeId))
    .collect();
}

/**
 * The status an unpaid charge would have now, by the same rules as the midnight job: late once
 * grace is over (unless the tenant could not pay: lease ended, due after its end, or the account not
 * ACTIVE), expired when a request was already sent and is over, otherwise scheduled.
 */
async function computedUnpaidStatus(
  ctx: MutationCtx,
  charge: Doc<"charges">,
  attempts: Doc<"payment_attempts">[],
  today: string,
): Promise<Doc<"charges">["status"]> {
  const lease = await ctx.db.get(charge.leaseId);
  const account = lease ? await ctx.db.get(lease.bankAccountId) : null;
  const couldPay =
    lease?.status === "active" &&
    canReceivePayments(account) &&
    (lease.endDate === undefined || charge.dueDate <= lease.endDate);
  if (charge.graceEndDate < today && couldPay) return "late";
  return attempts.some((a) => a.status === "pending" || a.status === "expired") ? "expired" : "scheduled";
}

/**
 * Landlord "Marcar como pagado" for rent received outside CoDi (cash, a transfer). The charge shows
 * "Pagado · sin CoDi" and never counts toward the score or appears on the lender report.
 */
export const declare = mutation({
  args: {
    sessionToken: v.string(),
    chargeId: v.id("charges"),
    paidDate: v.string(),
    method: v.union(v.literal("efectivo"), v.literal("transferencia"), v.literal("otro")),
    note: v.optional(v.string()),
  },
  handler: async (ctx, args): Promise<{ declaredPaymentId: Id<"declared_payments"> }> => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const charge = await ownedCharge(ctx, user, args.chargeId);
    const today = await storedToday(ctx);
    if (!isValidDate(args.paidDate) || args.paidDate > today) throw appError("DATOS_INVALIDOS");
    const note = args.note?.trim() || undefined;
    if (note && note.length > MAX_NOTE_LENGTH) throw appError("DATOS_INVALIDOS");
    if (charge.status === "paid") throw appError("YA_PAGADO");
    const now = Date.now();
    // A request still open could be paid through CoDi a moment later; the tenant's real payment wins.
    if ((await chargeAttempts(ctx, charge._id)).some((a) => isOpenAttempt(a, now))) {
      throw appError("SOLICITUD_PENDIENTE");
    }
    const declaredPaymentId = await ctx.db.insert("declared_payments", {
      chargeId: charge._id,
      leaseId: charge.leaseId,
      landlordId: user._id,
      paidDate: args.paidDate,
      amountCentavos: charge.amountCentavos,
      method: args.method,
      note,
      declaredAt: now,
    });
    await ctx.db.patch(charge._id, {
      status: "paid",
      paidVia: "declared",
      paidDate: args.paidDate,
      daysLate: Math.max(0, daysBetween(charge.dueDate, args.paidDate)),
    });
    return { declaredPaymentId };
  },
});

/** Undoes the latest declaration and puts the charge back in the status its dates give it. */
export const undo = mutation({
  args: { sessionToken: v.string(), chargeId: v.id("charges") },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const charge = await ownedCharge(ctx, user, args.chargeId);
    if (charge.status !== "paid" || charge.paidVia !== "declared") throw appError("NO_DECLARADO");
    const now = Date.now();
    const declarations = await ctx.db
      .query("declared_payments")
      .withIndex("by_charge", (q) => q.eq("chargeId", charge._id))
      .collect();
    for (const row of declarations) {
      if (row.undoneAt === undefined) await ctx.db.patch(row._id, { undoneAt: now });
    }
    const status = await computedUnpaidStatus(ctx, charge, await chargeAttempts(ctx, charge._id), await storedToday(ctx));
    await ctx.db.patch(charge._id, {
      status,
      paidVia: undefined,
      paidDate: undefined,
      daysLate: undefined,
      paidAt: undefined,
    });
    return { status };
  },
});
