import { v } from "convex/values";
import type { Id } from "./_generated/dataModel";
import { mutation, query, type QueryCtx } from "./_generated/server";
import { isRent } from "./lib/charges";
import { appError } from "./lib/errors";
import { leaseAllowsPayment } from "./lib/leases";
import { firstName } from "./lib/names";
import { chargeContext, isOpenAttempt, openAttempt, periodLabel, requestPayment } from "./lib/payments";
import { badgeFor } from "./lib/status";

/**
 * The tenant web page `/t/[token]`. The landlord holds this link, so it never carries the score,
 * phones, the CLABE or the landlord's full name; and it only ever shows the one lease of the link.
 */

const UNAVAILABLE = { status: "unavailable" as const };
const HISTORY_LENGTH = 12;

/** The link's tenant row and lease when the token is known and not revoked. */
async function resolveLink(ctx: QueryCtx, token: string) {
  if (!token) return null;
  const link = await ctx.db
    .query("tenant_links")
    .withIndex("by_token", (q) => q.eq("token", token))
    .unique();
  if (!link || link.revokedAt !== undefined) return null;
  const [lease, tenant] = await Promise.all([ctx.db.get(link.leaseId), ctx.db.get(link.tenantId)]);
  if (!lease || !tenant || lease.tenantId !== tenant._id) return null;
  return { link, lease, tenant };
}

async function latestAttemptView(ctx: QueryCtx, chargeId: Id<"charges">, now: number) {
  const attempt = await ctx.db
    .query("payment_attempts")
    .withIndex("by_charge", (q) => q.eq("chargeId", chargeId))
    .order("desc")
    .first();
  if (!attempt) return null;
  const open = isOpenAttempt(attempt, now);
  return {
    _id: attempt._id,
    kind: attempt.kind,
    status: attempt.status,
    expiresAt: open ? attempt.expiresAt : undefined,
    qrString: open && attempt.kind === "qr" ? attempt.qrString : undefined,
  };
}

/**
 * Tenant first name, unit, landlord first name, the charge to pay now and the last 12 months, or
 * `{ status: "unavailable" }` for an unknown or revoked token. The current charge is the oldest
 * unpaid rent the tenant can still pay; when every month is paid, the newest one. `extras` are the
 * unpaid "Otros cobros" the tenant can pay, oldest due first; paid extras join the history.
 */
export const get = query({
  args: { token: v.string() },
  handler: async (ctx, { token }) => {
    const found = await resolveLink(ctx, token);
    if (!found) return UNAVAILABLE;
    const { lease, tenant } = found;
    const [unit, landlord, charges] = await Promise.all([
      ctx.db.get(lease.unitId),
      ctx.db.get(lease.landlordId),
      ctx.db
        .query("charges")
        .withIndex("by_lease_period", (q) => q.eq("leaseId", lease._id))
        .order("desc")
        .collect(),
    ]);
    const rent = charges.filter(isRent);
    const extras = charges.filter((c) => !isRent(c));
    const unpaid = rent.filter((c) => c.status !== "paid" && leaseAllowsPayment(lease, c));
    const current = unpaid.at(-1) ?? rent[0] ?? null;
    const unpaidExtras = extras
      .filter((c) => c.status !== "paid" && leaseAllowsPayment(lease, c))
      .sort((a, b) => a.dueDate.localeCompare(b.dueDate) || a._creationTime - b._creationTime);
    const history = [...rent.slice(0, HISTORY_LENGTH), ...extras.filter((c) => c.status === "paid")].sort(
      (a, b) => b.dueDate.localeCompare(a.dueDate) || b._creationTime - a._creationTime,
    );
    const now = Date.now();
    return {
      status: "ok" as const,
      tenantFirstName: firstName(tenant.name),
      unitLabel: unit?.label ?? "",
      landlordFirstName: firstName(landlord?.name),
      leaseStatus: lease.status,
      rentCentavos: lease.rentCentavos,
      dueDay: lease.dueDay,
      currentCharge: current
        ? {
            _id: current._id,
            period: current.period,
            periodLabel: periodLabel(current.period),
            amountCentavos: current.amountCentavos,
            dueDate: current.dueDate,
            status: current.status,
            paidVia: current.paidVia,
            paidDate: current.paidDate,
            badge: badgeFor(current),
            payable: current.status !== "paid" && leaseAllowsPayment(lease, current),
            latestAttempt: await latestAttemptView(ctx, current._id, now),
          }
        : null,
      unpaidCount: unpaid.length,
      extras: await Promise.all(
        unpaidExtras.map(async (c) => ({
          _id: c._id,
          label: c.label ?? "",
          period: c.period,
          amountCentavos: c.amountCentavos,
          dueDate: c.dueDate,
          status: c.status,
          badge: badgeFor(c),
          latestAttempt: await latestAttemptView(ctx, c._id, now),
        })),
      ),
      history: history.map((c) => ({
        _id: c._id,
        kind: c.kind ?? ("rent" as const),
        label: c.label,
        period: c.period,
        periodLabel: periodLabel(c.period),
        dueDate: c.dueDate,
        amountCentavos: c.amountCentavos,
        status: c.status,
        paidVia: c.paidVia,
        paidDate: c.paidDate,
        badge: badgeFor(c),
      })),
    };
  },
});

/** The link's lease and the charge, checked for paying from the web; NO_ENCONTRADO otherwise. */
async function payableCharge(ctx: QueryCtx, token: string, chargeId: Id<"charges">) {
  const found = await resolveLink(ctx, token);
  const charge = found ? await ctx.db.get(chargeId) : null;
  if (!found || !charge || charge.leaseId !== found.lease._id) throw appError("NO_ENCONTRADO");
  const { lease, account } = await chargeContext(ctx, charge);
  if (!leaseAllowsPayment(lease, charge)) throw appError("RENTA_TERMINADA");
  if (charge.status === "paid") throw appError("YA_PAGADO");
  return { tenant: found.tenant, charge, lease, account };
}

/** "Enviar a mi celular" on the web page: a push to the tenant row's celular. */
export const pagarPush = mutation({
  args: { token: v.string(), chargeId: v.id("charges") },
  handler: async (ctx, args): Promise<{ attemptId: Id<"payment_attempts"> }> => {
    const { tenant, charge, lease, account } = await payableCharge(ctx, args.token, args.chargeId);
    const { attemptId } = await requestPayment(
      ctx,
      { charge, lease, account, kind: "push", phone: tenant.phone, initiatedBy: "tenant_web" },
      "throw",
    );
    return { attemptId };
  },
});

/**
 * "Pagar con código QR" on the web page, to scan with the bank app on the phone (decided
 * 2026-11-20). An open QR for the charge is returned instead of creating another.
 */
export const pagarQr = mutation({
  args: { token: v.string(), chargeId: v.id("charges") },
  handler: async (ctx, args): Promise<{ attemptId: Id<"payment_attempts"> }> => {
    const { charge, lease, account } = await payableCharge(ctx, args.token, args.chargeId);
    const open = await openAttempt(ctx, charge._id, "qr", Date.now());
    if (open) return { attemptId: open._id };
    const { attemptId } = await requestPayment(ctx, { charge, lease, account, kind: "qr", initiatedBy: "tenant_web" }, "throw");
    return { attemptId };
  },
});

/** One request of the link's lease, live (QR, countdown, paid). Null for anything else. */
export const attempt = query({
  args: { token: v.string(), attemptId: v.id("payment_attempts") },
  handler: async (ctx, args) => {
    const found = await resolveLink(ctx, args.token);
    const attempt = found ? await ctx.db.get(args.attemptId) : null;
    const charge = attempt ? await ctx.db.get(attempt.chargeId) : null;
    if (!found || !attempt || !charge || charge.leaseId !== found.lease._id) return null;
    return {
      _id: attempt._id,
      kind: attempt.kind,
      status: attempt.status,
      qrString: attempt.qrString,
      expiresAt: attempt.expiresAt,
      failureCode: attempt.failureCode,
      amountCentavos: attempt.amountCentavos,
      chargeId: charge._id,
      chargeStatus: charge.status,
      paidAt: attempt.paidAt ?? charge.paidAt,
    };
  },
});
