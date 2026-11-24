import { internal } from "../_generated/api";
import type { Doc, Id } from "../_generated/dataModel";
import type { MutationCtx, QueryCtx } from "../_generated/server";
import { assertSendable, type GuardCode, type GuardInput } from "../pey/guards";
import { accountStatus } from "./accounts";
import { oneCentavoOnly, pushExpirationSeconds } from "./env";
import { appError, type ErrorCode } from "./errors";

export const QR_EXPIRATION_SECONDS = 600;

const SHORT_MONTHS = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"];
const MONTHS = [
  "enero",
  "febrero",
  "marzo",
  "abril",
  "mayo",
  "junio",
  "julio",
  "agosto",
  "septiembre",
  "octubre",
  "noviembre",
  "diciembre",
];
const MAX_CONCEPT_LENGTH = 40;

/**
 * CoDi concept shown in the payer's bank app, e.g. "Renta nov 2026 Depto 3", or for an extra its
 * label instead of "Renta" ("Agua nov 2026 Depto 3").
 */
export function conceptFor(period: string, unitLabel: string, label = "Renta"): string {
  const month = SHORT_MONTHS[Number(period.slice(5, 7)) - 1] ?? "";
  const concept = `${label} ${month} ${period.slice(0, 4)} ${unitLabel.trim()}`.replace(/\s+/g, " ").trim();
  return concept.slice(0, MAX_CONCEPT_LENGTH).trim();
}

/** `conceptFor` of a stored charge, rent or extra. */
export function conceptForCharge(charge: Pick<Doc<"charges">, "period" | "kind" | "label">, unitLabel: string): string {
  return conceptFor(charge.period, unitLabel, charge.kind === "extra" ? (charge.label ?? "Cobro") : "Renta");
}

/** "2026-11" -> "noviembre". */
export function monthName(period: string): string {
  return MONTHS[Number(period.slice(5, 7)) - 1] ?? "";
}

/** "2026-11" -> "noviembre 2026". */
export function periodLabel(period: string): string {
  return `${MONTHS[Number(period.slice(5, 7)) - 1] ?? ""} ${period.slice(0, 4)}`.trim();
}

/** Still in flight: created (the Pey action has not reported back) or pending and not yet expired. */
export function isOpenAttempt(attempt: Doc<"payment_attempts">, now: number): boolean {
  if (attempt.status === "created") return true;
  return attempt.status === "pending" && (attempt.expiresAt === undefined || attempt.expiresAt > now);
}

/** The newest open attempt of `kind` for the charge, ignoring `excludeId`. */
export async function openAttempt(
  ctx: QueryCtx,
  chargeId: Id<"charges">,
  kind: "push" | "qr",
  now: number,
  excludeId?: Id<"payment_attempts">,
): Promise<Doc<"payment_attempts"> | null> {
  const attempts = await ctx.db
    .query("payment_attempts")
    .withIndex("by_charge", (q) => q.eq("chargeId", chargeId))
    .order("desc")
    .collect();
  return attempts.find((a) => a._id !== excludeId && a.kind === kind && isOpenAttempt(a, now)) ?? null;
}

/** What charge lists show about the newest request, so the app can tell "Solicitud enviada". */
export async function latestAttemptOf(ctx: QueryCtx, chargeId: Id<"charges">) {
  const attempt = await ctx.db
    .query("payment_attempts")
    .withIndex("by_charge", (q) => q.eq("chargeId", chargeId))
    .order("desc")
    .first();
  return attempt
    ? { _id: attempt._id, kind: attempt.kind, status: attempt.status, expiresAt: attempt.expiresAt }
    : null;
}

export async function allowListPhones(ctx: QueryCtx): Promise<string[]> {
  return (await ctx.db.query("allowed_phones").collect()).map((r) => r.phone);
}

export function guardInputFor(input: {
  kind: "push" | "qr";
  amountCentavos: number;
  phone?: string;
  charge: Doc<"charges">;
  lease: Doc<"leases">;
  account: Doc<"bank_accounts">;
  hasPendingAttemptOfKind: boolean;
  allowList: readonly string[];
}): GuardInput {
  const { account } = input;
  return {
    kind: input.kind,
    live: account.mode === "live",
    amountCentavos: input.amountCentavos,
    phone: input.phone,
    bankAccount: {
      landlordId: account.landlordId,
      status: accountStatus(account),
      clabe: account.clabe,
      isPeyTestAccount: account.isPeyTestAccount,
    },
    lease: { landlordId: input.lease.landlordId },
    charge: { status: input.charge.status },
    hasPendingAttemptOfKind: input.hasPendingAttemptOfKind,
    oneCentavoOnly: oneCentavoOnly(),
    allowList: input.allowList,
  };
}

const GUARD_ERRORS: Record<GuardCode, ErrorCode> = {
  GUARD_AMOUNT_INVALID: "MONTO_NO_PERMITIDO",
  GUARD_OVER_CAP: "MONTO_NO_PERMITIDO",
  GUARD_TEST_CLABE_AMOUNT: "MONTO_NO_PERMITIDO",
  GUARD_ONE_CENTAVO_ONLY: "MONTO_NO_PERMITIDO",
  GUARD_PHONE_NOT_ALLOWED: "CELULAR_NO_PERMITIDO",
  GUARD_ACCOUNT_NOT_ACTIVE: "CUENTA_NO_VALIDA",
  GUARD_ACCOUNT_NOT_OWNED: "CUENTA_NO_VALIDA",
  GUARD_CHARGE_PAID: "YA_PAGADO",
  GUARD_PENDING_EXISTS: "SOLICITUD_PENDIENTE",
};

/** The charge's lease and bank account, or NO_ENCONTRADO when either is gone. */
export async function chargeContext(ctx: QueryCtx, charge: Doc<"charges">) {
  const lease = await ctx.db.get(charge.leaseId);
  const account = lease ? await ctx.db.get(lease.bankAccountId) : null;
  if (!lease || !account) throw appError("NO_ENCONTRADO");
  return { lease, account };
}

/**
 * The charge's tenant row when `user` is its landlord or the user linked to its tenant; anyone else
 * gets NO_ENCONTRADO.
 */
export async function assertCanSeeCharge(ctx: QueryCtx, charge: Doc<"charges"> | null, user: Doc<"users">) {
  const tenant = charge ? await ctx.db.get(charge.tenantId) : null;
  if (!charge || (charge.landlordId !== user._id && tenant?.userId !== user._id)) throw appError("NO_ENCONTRADO");
  return { charge, tenant };
}

type PaymentRequest = {
  charge: Doc<"charges">;
  lease: Doc<"leases">;
  account: Doc<"bank_accounts">;
  kind: "push" | "qr";
  phone?: string;
  initiatedBy: Doc<"payment_attempts">["initiatedBy"];
  initiatedByUserId?: Id<"users">;
};

/**
 * Runs the guards, inserts a `created` attempt and schedules the Pey action. A refusal throws the
 * matching app error ("throw", for people) or is stored as a failed attempt and nothing is sent
 * ("record", for the 08:07 job).
 */
export async function requestPayment(
  ctx: MutationCtx,
  request: PaymentRequest,
  onRefusal: "throw" | "record",
): Promise<{ attemptId: Id<"payment_attempts">; refused?: GuardCode }> {
  const { charge, kind } = request;
  const now = Date.now();
  const pending = await openAttempt(ctx, charge._id, kind, now);
  const result = assertSendable(
    guardInputFor({
      ...request,
      amountCentavos: charge.amountCentavos,
      hasPendingAttemptOfKind: pending !== null,
      allowList: await allowListPhones(ctx),
    }),
  );
  if (!result.ok && onRefusal === "throw") throw appError(GUARD_ERRORS[result.code]);
  const attemptId = await ctx.db.insert("payment_attempts", {
    chargeId: charge._id,
    kind,
    initiatedBy: request.initiatedBy,
    initiatedByUserId: request.initiatedByUserId,
    phone: kind === "push" ? request.phone : undefined,
    amountCentavos: charge.amountCentavos,
    numRef: charge.numRef,
    status: result.ok ? "created" : "failed",
    expirationSeconds: kind === "push" ? pushExpirationSeconds() : QR_EXPIRATION_SECONDS,
    mode: request.account.mode,
    createdAt: now,
    ...(result.ok ? {} : { failureCode: result.code }),
  });
  if (!result.ok) return { attemptId, refused: result.code };
  await ctx.scheduler.runAfter(
    0,
    kind === "push" ? internal.pey.actions.sendPush : internal.pey.actions.createQr,
    { attemptId },
  );
  return { attemptId };
}
