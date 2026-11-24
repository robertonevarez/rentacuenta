import { v } from "convex/values";
import type { Doc, Id } from "../_generated/dataModel";
import { internalMutation, type MutationCtx } from "../_generated/server";
import { appEnv } from "../lib/env";
import { notifyPaymentReceived } from "../lib/notifications";
import { daysBetween, mexicoDate } from "../lib/time";
import { webhookOutcome } from "../schema";
import type { Infer } from "convex/values";

type Outcome = Infer<typeof webhookOutcome>;
type Payload = Record<string, unknown>;

function str(value: unknown): string | undefined {
  return typeof value === "string" && value.length > 0 ? value : undefined;
}

function externalMetadata(payload: Payload): Record<string, unknown> {
  const metadata = payload.metadata;
  if (metadata && typeof metadata === "object") {
    const ext = (metadata as Payload).externalMetadata;
    if (ext && typeof ext === "object") return ext as Record<string, unknown>;
  }
  return {};
}

async function chargeAccountPeyId(ctx: MutationCtx, charge: Doc<"charges">) {
  const lease = await ctx.db.get(charge.leaseId);
  const account = lease ? await ctx.db.get(lease.bankAccountId) : null;
  return account?.peyBankAccountId;
}

async function matchByNumRef(ctx: MutationCtx, numRef: string, bankAccountPeyId?: string) {
  const candidates = await ctx.db
    .query("charges")
    .withIndex("by_num_ref", (q) => q.eq("numRef", numRef))
    .collect();
  const filtered: Doc<"charges">[] = [];
  for (const charge of candidates) {
    if (!bankAccountPeyId || (await chargeAccountPeyId(ctx, charge)) === bankAccountPeyId) {
      filtered.push(charge);
    }
  }
  filtered.sort((a, b) => {
    const unpaid = Number(a.status === "paid") - Number(b.status === "paid");
    return unpaid !== 0 ? unpaid : b.dueDate.localeCompare(a.dueDate);
  });
  return filtered[0] ?? null;
}

async function handlePayment(
  ctx: MutationCtx,
  payload: Payload,
  type: "codi.pn.payment_received" | "codi.qr.payment_received",
  record: (outcome: Outcome, extra?: { peyTransactionId?: string }) => Promise<Id<"webhook_events">>,
): Promise<Outcome> {
  const transactionId = str(payload.transactionId);
  if (!transactionId) {
    await record("error");
    return "error";
  }
  const existing = await ctx.db
    .query("payments")
    .withIndex("by_pey_tx", (q) => q.eq("peyTransactionId", transactionId))
    .first();
  if (existing) {
    await record("duplicate_event", { peyTransactionId: transactionId });
    return "duplicate_event";
  }
  const ext = externalMetadata(payload);
  const eventEnv = str(ext.env);
  if (eventEnv && eventEnv !== appEnv()) {
    await record("other_env", { peyTransactionId: transactionId });
    return "other_env";
  }
  const amountCentavos = Math.round(Number(payload.amount) * 100);
  if (!Number.isFinite(amountCentavos) || amountCentavos <= 0) {
    await record("error", { peyTransactionId: transactionId });
    return "error";
  }

  const bankAccountPeyId = str(payload.bankAccountId);
  let attempt: Doc<"payment_attempts"> | null;
  if (type === "codi.pn.payment_received") {
    attempt = await ctx.db
      .query("payment_attempts")
      .withIndex("by_pey_tx", (q) => q.eq("peyTransactionId", transactionId))
      .first();
  } else {
    const qrId = str(payload.codiQrId);
    attempt = qrId
      ? await ctx.db
          .query("payment_attempts")
          .withIndex("by_pey_qr", (q) => q.eq("peyQrId", qrId))
          .first()
      : null;
  }

  let matchedBy: "pey_id" | "num_ref" | "none" = "none";
  let charge: Doc<"charges"> | null = null;
  if (attempt) {
    charge = await ctx.db.get(attempt.chargeId);
    if (charge) matchedBy = "pey_id";
  }
  const numRef = str(payload.numRef);
  if (!charge && numRef) {
    charge = await matchByNumRef(ctx, numRef, bankAccountPeyId);
    if (charge) matchedBy = "num_ref";
  }

  const metaAttemptId = str(ext.attemptId);
  if (charge && metaAttemptId) {
    const normalized = ctx.db.normalizeId("payment_attempts", metaAttemptId);
    if (attempt && normalized !== attempt._id) {
      console.warn(`webhook attemptId mismatch: ${metaAttemptId} vs ${attempt._id}`);
    } else if (!attempt && normalized) {
      const fromMeta = await ctx.db.get(normalized);
      if (fromMeta && fromMeta.chargeId === charge._id) attempt = fromMeta;
    }
  }

  const datePaidSeconds = Number(payload.datePaid);
  const datePaid = Number.isFinite(datePaidSeconds) && datePaidSeconds > 0 ? datePaidSeconds * 1000 : Date.now();
  const isDuplicate = charge?.status === "paid";
  const amountMismatch = Boolean(charge && !isDuplicate && amountCentavos < charge.amountCentavos);
  const outcome: Outcome = !charge ? "unmatched" : isDuplicate ? "duplicate_payment" : "matched";

  const eventId = await record(outcome, { peyTransactionId: transactionId });
  const metadata = payload.metadata as Payload | undefined;
  const paymentId = await ctx.db.insert("payments", {
    peyTransactionId: transactionId,
    chargeId: charge?._id,
    attemptId: attempt?._id,
    type,
    amountCentavos,
    datePaid,
    matchedBy,
    isDuplicate,
    amountMismatch,
    trackingKey: str(metadata?.trackingKey),
    bankAccountPeyId,
    webhookEventId: eventId,
  });
  await ctx.db.patch(eventId, { paymentId });

  if (charge && !isDuplicate && !amountMismatch) {
    if (attempt && attempt.status !== "paid") {
      await ctx.db.patch(attempt._id, { status: "paid", paidAt: datePaid });
    }
    const paidDate = mexicoDate(datePaid);
    await ctx.db.patch(charge._id, {
      status: "paid",
      paidVia: "codi",
      paidAt: datePaid,
      paidDate,
      daysLate: Math.max(0, daysBetween(charge.dueDate, paidDate)),
      paidPaymentId: paymentId,
    });
    await notifyPaymentReceived(ctx, charge);
  }
  return outcome;
}

export const process = internalMutation({
  args: { webhookId: v.string(), rawBody: v.string(), simulated: v.boolean() },
  handler: async (ctx, { webhookId, rawBody, simulated }): Promise<{ outcome: Outcome }> => {
    const seen = await ctx.db
      .query("webhook_events")
      .withIndex("by_webhook_id", (q) => q.eq("webhookId", webhookId))
      .first();
    if (seen) return { outcome: "duplicate_event" };

    const payload = JSON.parse(rawBody) as Payload;
    const type = str(payload.type) ?? "unknown";
    const record = (outcome: Outcome, extra: { peyTransactionId?: string } = {}) =>
      ctx.db.insert("webhook_events", {
        webhookId,
        type,
        receivedAt: Date.now(),
        rawBody,
        outcome,
        simulated,
        ...extra,
      });

    if (type === "codi.pn.payment_received" || type === "codi.qr.payment_received") {
      return { outcome: await handlePayment(ctx, payload, type, record) };
    }
    if (type === "bank.account.updated") {
      const peyId = str(payload.bankAccountId);
      const account = peyId
        ? await ctx.db
            .query("bank_accounts")
            .withIndex("by_pey_id", (q) => q.eq("peyBankAccountId", peyId))
            .first()
        : null;
      if (!account) {
        await record("ignored");
        return { outcome: "ignored" };
      }
      const codiStatus = str(payload.codiStatus);
      const inProgress = account.status === "PENDING" || account.status === "PROCESSING";
      if (codiStatus === "ACTIVE" && inProgress) {
        await ctx.db.patch(account._id, {
          status: "ACTIVE",
          activatedAt: Date.now(),
          errorMessage: undefined,
        });
      } else if (codiStatus === "ERROR" && (inProgress || account.status === "ACTIVE")) {
        await ctx.db.patch(account._id, {
          status: "ERROR",
          errorMessage: str(payload.errorMessage) ?? "Error de registro en CoDi",
          lastCheckedAt: Date.now(),
        });
      }
      await record("bank_account_updated");
      return { outcome: "bank_account_updated" };
    }
    await record("ignored");
    return { outcome: "ignored" };
  },
});
