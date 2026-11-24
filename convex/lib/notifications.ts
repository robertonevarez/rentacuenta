import { internal } from "../_generated/api";
import type { Doc, Id } from "../_generated/dataModel";
import type { MutationCtx } from "../_generated/server";
import { isRent } from "./charges";
import { leaseAllowsPayment } from "./leases";
import { monthName } from "./payments";

export type NotificationKind = "payment_received" | "due_tomorrow" | "late" | "new_charge" | "test";
export type NotificationRole = "landlord" | "tenant";
export type Copy = { title: string; body: string };

type ChargeFacts = Pick<Doc<"charges">, "kind" | "label" | "period" | "amountCentavos">;

/** 850_000 -> "$8,500", 35_050 -> "$350.50": the app's `Money.short`. */
export function pesosShort(centavos: number): string {
  const whole = Math.floor(centavos / 100);
  const cents = centavos % 100;
  const grouped = String(whole).replace(/\B(?=(\d{3})+(?!\d))/g, ",");
  return cents === 0 ? `$${grouped}` : `$${grouped}.${String(cents).padStart(2, "0")}`;
}

function extraName(charge: ChargeFacts): string {
  return charge.label ?? "Otro cobro";
}

export function paymentReceivedCopy(tenantName: string, charge: ChargeFacts): Copy {
  const amount = pesosShort(charge.amountCentavos);
  const what = isRent(charge) ? `de la renta de ${monthName(charge.period)}` : `de ${extraName(charge)}`;
  return { title: "Pago recibido", body: `${tenantName} pagó ${amount} ${what}.` };
}

export function dueTomorrowCopy(charge: ChargeFacts): Copy {
  const amount = pesosShort(charge.amountCentavos);
  return isRent(charge)
    ? { title: "Renta por vencer", body: `Tu renta de ${amount} vence mañana.` }
    : { title: "Cobro por vencer", body: `Tu cobro de ${extraName(charge)} de ${amount} vence mañana.` };
}

export function lateCopy(role: NotificationRole, tenantName: string, charge: ChargeFacts): Copy {
  if (isRent(charge)) {
    const month = monthName(charge.period);
    return role === "tenant"
      ? { title: "Renta atrasada", body: `Tu renta de ${month} está atrasada. Puedes pagarla con CoDi desde la app.` }
      : { title: "Renta atrasada", body: `La renta de ${month} de ${tenantName} está atrasada.` };
  }
  const name = extraName(charge);
  return role === "tenant"
    ? { title: "Cobro atrasado", body: `Tu cobro de ${name} está atrasado. Puedes pagarlo con CoDi desde la app.` }
    : { title: "Cobro atrasado", body: `El cobro de ${name} de ${tenantName} está atrasado.` };
}

export function newChargeCopy(landlordName: string, charge: ChargeFacts): Copy {
  return {
    title: "Nuevo cobro",
    body: `${landlordName} te agregó un cobro de ${extraName(charge)} por ${pesosShort(charge.amountCentavos)}.`,
  };
}

const FALLBACK_TENANT_NAME = "Tu inquilino";

/**
 * Records one notification and schedules its delivery (never sent inside the mutation). Returns
 * null, recording nothing, when the person has no device registered or was already told about
 * this charge: each (kind, charge, person) is notified at most once.
 */
export async function queueNotification(
  ctx: MutationCtx,
  args: {
    kind: NotificationKind;
    userId: Id<"users">;
    role?: NotificationRole;
    chargeId?: Id<"charges">;
    copy: Copy;
    deliverAt?: number;
  },
): Promise<Id<"notifications"> | null> {
  const device = await ctx.db
    .query("push_tokens")
    .withIndex("by_user", (q) => q.eq("userId", args.userId))
    .first();
  if (!device) return null;
  if (args.chargeId) {
    const seen = await ctx.db
      .query("notifications")
      .withIndex("by_kind_charge_user", (q) =>
        q.eq("kind", args.kind).eq("chargeId", args.chargeId).eq("userId", args.userId),
      )
      .first();
    if (seen) return null;
  }
  const now = Date.now();
  const deliverAt = args.deliverAt !== undefined && args.deliverAt > now ? args.deliverAt : undefined;
  const notificationId = await ctx.db.insert("notifications", {
    kind: args.kind,
    userId: args.userId,
    role: args.role,
    chargeId: args.chargeId,
    title: args.copy.title,
    body: args.copy.body,
    status: "queued",
    createdAt: now,
    deliverAt,
  });
  if (deliverAt !== undefined) {
    await ctx.scheduler.runAt(deliverAt, internal.push.deliver, { notificationId });
  } else {
    await ctx.scheduler.runAfter(0, internal.push.deliver, { notificationId });
  }
  return notificationId;
}

/** The tenant's account when the tenant row is still linked to one. */
async function tenantUserOf(ctx: MutationCtx, charge: Doc<"charges">) {
  const tenant = await ctx.db.get(charge.tenantId);
  return { tenant, userId: tenant?.userId };
}

/** "Pago recibido" to the landlord, for a payment that reached the charge through CoDi. */
export async function notifyPaymentReceived(ctx: MutationCtx, charge: Doc<"charges">) {
  const { tenant } = await tenantUserOf(ctx, charge);
  return await queueNotification(ctx, {
    kind: "payment_received",
    userId: charge.landlordId,
    role: "landlord",
    chargeId: charge._id,
    copy: paymentReceivedCopy(tenant?.name ?? FALLBACK_TENANT_NAME, charge),
  });
}

/** "Renta por vencer" to the tenant the day before the due date, while the tenant can still pay it. */
export async function notifyDueTomorrow(ctx: MutationCtx, charge: Doc<"charges">, lease: Doc<"leases">) {
  if (charge.status === "paid" || lease.status !== "active" || !leaseAllowsPayment(lease, charge)) return null;
  if (lease.endDate !== undefined && charge.dueDate > lease.endDate) return null;
  const { userId } = await tenantUserOf(ctx, charge);
  if (!userId) return null;
  return await queueNotification(ctx, {
    kind: "due_tomorrow",
    userId,
    role: "tenant",
    chargeId: charge._id,
    copy: dueTomorrowCopy(charge),
  });
}

/**
 * "Renta atrasada" to the tenant and the landlord, the day the midnight job marks the charge late.
 * Delivered at `deliverAt` (09:00) rather than at midnight; a charge paid by then is skipped.
 */
export async function notifyLate(ctx: MutationCtx, charge: Doc<"charges">, deliverAt: number) {
  const { tenant, userId } = await tenantUserOf(ctx, charge);
  const tenantName = tenant?.name ?? FALLBACK_TENANT_NAME;
  if (userId) {
    await queueNotification(ctx, {
      kind: "late",
      userId,
      role: "tenant",
      chargeId: charge._id,
      copy: lateCopy("tenant", tenantName, charge),
      deliverAt,
    });
  }
  await queueNotification(ctx, {
    kind: "late",
    userId: charge.landlordId,
    role: "landlord",
    chargeId: charge._id,
    copy: lateCopy("landlord", tenantName, charge),
    deliverAt,
  });
}

/** "Nuevo cobro" to the tenant when the landlord adds an extra. */
export async function notifyNewCharge(ctx: MutationCtx, charge: Doc<"charges">, landlordName: string) {
  const { userId } = await tenantUserOf(ctx, charge);
  if (!userId) return null;
  return await queueNotification(ctx, {
    kind: "new_charge",
    userId,
    role: "tenant",
    chargeId: charge._id,
    copy: newChargeCopy(landlordName, charge),
  });
}
