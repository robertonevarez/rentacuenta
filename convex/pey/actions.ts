import { v } from "convex/values";
import { internal } from "../_generated/api";
import type { Id } from "../_generated/dataModel";
import { internalAction, type ActionCtx } from "../_generated/server";
import { fakeAutopaySeconds } from "../lib/env";
import { conceptForCharge, guardInputFor } from "../lib/payments";
import { guardedCreatePush, guardedCreateQr, peyClientFor } from "./client";
import { FAKE_ACTIVATION_DELAY_MS, bankAccountActivatedPayload } from "./fake";
import type { PeyClient, PeyError } from "./types";

export const registerBankAccount = internalAction({
  args: { bankAccountId: v.id("bank_accounts") },
  handler: async (ctx, { bankAccountId }) => {
    const account = await ctx.runQuery(internal.bankAccounts.getInternal, { bankAccountId });
    if (!account || account.status !== "REGISTERING") return null;
    const client = peyClientFor(account.mode);
    let result: Awaited<ReturnType<PeyClient["registerBankAccount"]>>;
    try {
      result = await client.registerBankAccount({
        alias: account.alias,
        name: account.holderName,
        clabe: account.clabe,
        entity: account.entity,
      });
    } catch (e) {
      // Without this the row would stay "Registrando" until the stuck-registration sweep.
      result = { ok: false, httpStatus: 0, type: "NETWORK_ERROR", message: String(e) };
    }
    if (!result.ok) {
      await ctx.runMutation(internal.bankAccounts.applyRegisterResult, {
        bankAccountId,
        result: { ok: false, errorMessage: `${result.type}: ${result.message}` },
      });
      return null;
    }
    await ctx.runMutation(internal.bankAccounts.applyRegisterResult, {
      bankAccountId,
      result: { ok: true, peyBankAccountId: result.id, codiStatus: result.codiStatus },
    });
    if (client.mode === "fake" && result.codiStatus !== "ACTIVE") {
      const body = JSON.stringify(
        bankAccountActivatedPayload({
          peyBankAccountId: result.id,
          holderName: account.holderName,
          clabe: account.clabe,
          entity: account.entity,
        }),
      );
      await ctx.scheduler.runAfter(FAKE_ACTIVATION_DELAY_MS, internal.pey.fake.deliverWebhook, { body });
    }
    return null;
  },
});

type Failure = { failureCode: string; failureMessage?: string; peyRequestId?: string };

/** A 503 is always reported as SERVICE_UNAVAILABLE so the app can say "CoDi no disponible". */
function peyFailure(error: PeyError): Failure {
  return {
    failureCode: error.httpStatus === 503 ? "SERVICE_UNAVAILABLE" : error.type,
    failureMessage: error.message,
    peyRequestId: error.requestId,
  };
}

/**
 * Asks Pey for the live account's status right before a request, since a CLABE can fall to ERROR
 * between polls. Returns the failure to record, or null when the account is ACTIVE.
 */
async function recheckLiveAccount(
  ctx: ActionCtx,
  client: PeyClient,
  bankAccountId: Id<"bank_accounts">,
  peyBankAccountId: string | undefined,
): Promise<Failure | null> {
  if (!peyBankAccountId) return { failureCode: "GUARD_ACCOUNT_NOT_ACTIVE" };
  const result = await client.getBankAccount(peyBankAccountId);
  if (result.ok && result.codiStatus === "ACTIVE") return null;
  if (result.ok || result.type === "BANK_ACCOUNT_NOT_FOUND") {
    await ctx.runMutation(internal.bankAccounts.applyStatus, {
      bankAccountId,
      codiStatus: result.ok ? result.codiStatus : "ERROR",
      errorMessage: result.ok ? result.errorMessage : `${result.type}: ${result.message}`,
    });
    return { failureCode: "GUARD_ACCOUNT_NOT_ACTIVE" };
  }
  return peyFailure(result);
}

/** Order of operations: reload, recheck a live CLABE, guard again, call Pey, record the outcome. */
async function send(ctx: ActionCtx, attemptId: Id<"payment_attempts">, kind: "push" | "qr"): Promise<null> {
  const data = await ctx.runQuery(internal.pey.attempts.loadForSend, { attemptId });
  if (!data || data.attempt.status !== "created" || data.attempt.kind !== kind) return null;
  const { attempt, charge, lease, account } = data;
  const fail = async (failure: Failure) => {
    await ctx.runMutation(internal.pey.attempts.markFailed, { attemptId, ...failure });
    return null;
  };

  const client = peyClientFor(account.mode);
  if (account.mode === "live" && account.status === "ACTIVE") {
    const failure = await recheckLiveAccount(ctx, client, account._id, account.peyBankAccountId);
    if (failure) return await fail(failure);
  }
  const guard = guardInputFor({
    kind,
    amountCentavos: attempt.amountCentavos,
    phone: attempt.phone,
    charge,
    lease,
    account,
    hasPendingAttemptOfKind: data.hasPendingAttemptOfKind,
    allowList: data.allowList,
  });
  const request = {
    concept: conceptForCharge(charge, data.unitLabel),
    expiration: attempt.expirationSeconds,
    numRef: attempt.numRef,
    bankAccountId: account.peyBankAccountId ?? "",
    metadata: { chargeId: charge._id, attemptId, env: data.env },
  };

  let pending: { peyTransactionId?: string; peyCodiId?: string; peyQrId?: string; qrString?: string };
  if (kind === "push") {
    if (!attempt.phone) return await fail({ failureCode: "GUARD_PHONE_NOT_ALLOWED" });
    const result = await guardedCreatePush(client, { ...guard, kind: "push", phone: attempt.phone }, request);
    if (!result.ok) return await fail("guard" in result ? { failureCode: result.guard } : peyFailure(result));
    pending = { peyTransactionId: result.transactionId, peyCodiId: result.codiId };
  } else {
    const result = await guardedCreateQr(client, { ...guard, kind: "qr" }, request);
    if (!result.ok) return await fail("guard" in result ? { failureCode: result.guard } : peyFailure(result));
    pending = { peyQrId: result.id, qrString: result.qrString };
  }

  const marked = await ctx.runMutation(internal.pey.attempts.markPending, { attemptId, ...pending });
  const autopay = fakeAutopaySeconds();
  if (marked && client.mode === "fake" && autopay > 0) {
    await ctx.scheduler.runAfter(autopay * 1000, internal.devtools.autopay, { attemptId });
  }
  return null;
}

/** No automatic retry: retrying a push that Pey may have accepted could ask for the money twice. */
export const sendPush = internalAction({
  args: { attemptId: v.id("payment_attempts") },
  handler: async (ctx, { attemptId }): Promise<null> => await send(ctx, attemptId, "push"),
});

export const createQr = internalAction({
  args: { attemptId: v.id("payment_attempts") },
  handler: async (ctx, { attemptId }): Promise<null> => await send(ctx, attemptId, "qr"),
});
