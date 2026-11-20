import { v } from "convex/values";
import type { Id } from "./_generated/dataModel";
import { mutation } from "./_generated/server";
import { requireUserForWrite } from "./lib/auth";
import { appError } from "./lib/errors";
import { chargeContext, openAttempt, requestPayment } from "./lib/payments";

/**
 * Landlord "Cobrar ahora": a push to the tenant's celular, or a QR shown on the landlord's phone for
 * the tenant to scan in person. An open QR for the charge is returned instead of creating another.
 */
export const cobrarAhora = mutation({
  args: {
    sessionToken: v.string(),
    chargeId: v.id("charges"),
    kind: v.union(v.literal("push"), v.literal("qr")),
  },
  handler: async (ctx, args): Promise<{ attemptId: Id<"payment_attempts"> }> => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const charge = await ctx.db.get(args.chargeId);
    if (!charge || charge.landlordId !== user._id) throw appError("NO_ENCONTRADO");
    const { lease, account } = await chargeContext(ctx, charge);
    if (lease.status !== "active") throw appError("RENTA_TERMINADA");
    if (charge.status === "paid") throw appError("YA_PAGADO");
    const common = { charge, lease, account, initiatedBy: "landlord" as const, initiatedByUserId: user._id };
    if (args.kind === "qr") {
      const open = await openAttempt(ctx, charge._id, "qr", Date.now());
      if (open) return { attemptId: open._id };
      const { attemptId } = await requestPayment(ctx, { ...common, kind: "qr" }, "throw");
      return { attemptId };
    }
    const tenant = await ctx.db.get(charge.tenantId);
    const { attemptId } = await requestPayment(ctx, { ...common, kind: "push", phone: tenant?.phone }, "throw");
    return { attemptId };
  },
});

/**
 * Tenant "Pagar" in the app: a push to the caller's own celular only (a QR on the payer's own screen
 * cannot be scanned by their bank app). Charges due on or before an ended lease's end date can still
 * be paid.
 */
export const pagarPush = mutation({
  args: { sessionToken: v.string(), chargeId: v.id("charges") },
  handler: async (ctx, args): Promise<{ attemptId: Id<"payment_attempts"> }> => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const charge = await ctx.db.get(args.chargeId);
    const tenant = charge ? await ctx.db.get(charge.tenantId) : null;
    if (!charge || !tenant || tenant.userId !== user._id) throw appError("NO_ENCONTRADO");
    const { lease, account } = await chargeContext(ctx, charge);
    const coveredByEndedLease = lease.endDate !== undefined && charge.dueDate <= lease.endDate;
    if (lease.status !== "active" && !coveredByEndedLease) throw appError("RENTA_TERMINADA");
    if (charge.status === "paid") throw appError("YA_PAGADO");
    const { attemptId } = await requestPayment(
      ctx,
      {
        charge,
        lease,
        account,
        kind: "push",
        phone: user.phone,
        initiatedBy: "tenant_app",
        initiatedByUserId: user._id,
      },
      "throw",
    );
    return { attemptId };
  },
});
