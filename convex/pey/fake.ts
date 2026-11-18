import { v } from "convex/values";
import { internalAction } from "../_generated/server";
import { randomBytes, toHex, ulidLike } from "../lib/crypto";
import { peyMode, siteUrl, webhookSecret } from "../lib/env";
import { isValidClabe } from "../lib/validation";
import { signedWebhookHeaders } from "./signature";
import type { PeyClient } from "./types";

export const FAKE_ACTIVATION_DELAY_MS = 30_000;
export const FAKE_WEBHOOK_ID_PREFIX = "msg_fake_";
const ULID_ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

export function fakeId(nowMs: number): string {
  return `fake_${ulidLike(nowMs)}`;
}

function fakeIdTime(id: string): number | null {
  const time = id.slice("fake_".length, "fake_".length + 10);
  if (time.length !== 10) return null;
  let ms = 0;
  for (const ch of time) {
    const idx = ULID_ALPHABET.indexOf(ch);
    if (idx < 0) return null;
    ms = ms * 32 + idx;
  }
  return ms;
}

function randomDigits(length: number): string {
  return Array.from(randomBytes(length), (b) => String(b % 10)).join("");
}

/** Same interface as the live client, with no network calls. Accounts activate 30 s after registration. */
export function makeFakeClient(now: () => number = Date.now): PeyClient {
  return {
    mode: "fake",
    async registerBankAccount(input) {
      if (!isValidClabe(input.clabe)) {
        return { ok: false, httpStatus: 400, type: "INVALID_CLABE", message: "clabe is not valid" };
      }
      return { ok: true, id: fakeId(now()), codiStatus: "PENDING" };
    },
    async getBankAccount(id) {
      const registeredAt = id.startsWith("fake_") ? fakeIdTime(id) : null;
      if (registeredAt === null) {
        return {
          ok: false,
          httpStatus: 404,
          type: "BANK_ACCOUNT_NOT_FOUND",
          message: "Bank Account not found",
        };
      }
      const active = now() - registeredAt >= FAKE_ACTIVATION_DELAY_MS;
      return { ok: true, id, codiStatus: active ? "ACTIVE" : "PENDING" };
    },
    async createPush() {
      return { ok: true, transactionId: fakeId(now()), codiId: randomDigits(20) };
    },
    async createQr() {
      const idc = toHex(randomBytes(5));
      return { ok: true, id: idc, qrString: JSON.stringify({ TYP: 1, v: "01", ic: 0, IDC: idc }) };
    },
  };
}

export function bankAccountActivatedPayload(account: {
  peyBankAccountId: string;
  holderName: string;
  clabe: string;
  entity: string;
}) {
  return {
    type: "bank.account.updated",
    bankAccountId: account.peyBankAccountId,
    name: account.holderName,
    ownerType: "API_KEY",
    ownerId: "fake_api_key",
    codiStatus: "ACTIVE",
    clabe: account.clabe,
    entity: account.entity,
  };
}

export function paymentPayload(input: {
  kind: "push" | "qr";
  amountCentavos: number;
  numRef: string;
  concept: string;
  peyTransactionId?: string;
  peyQrId?: string;
  bankAccountId?: string;
  datePaidMs: number;
  externalMetadata: Record<string, string>;
}) {
  return {
    amount: input.amountCentavos / 100,
    apiKeyId: "fake_api_key",
    ...(input.bankAccountId ? { bankAccountId: input.bankAccountId } : {}),
    ...(input.kind === "qr" ? { codiQrId: input.peyQrId } : {}),
    concept: input.concept,
    datePaid: Math.floor(input.datePaidMs / 1000),
    metadata: {
      clabe: "000000000000000000",
      bankCode: 40012,
      accountType: 40,
      description: input.concept,
      trackingKey: `FAKE${randomDigits(8)}`,
      externalMetadata: input.externalMetadata,
    },
    numRef: input.numRef,
    transactionId:
      input.kind === "push" && input.peyTransactionId ? input.peyTransactionId : fakeId(input.datePaidMs),
    type: input.kind === "push" ? "codi.pn.payment_received" : "codi.qr.payment_received",
  };
}

/** Sends a signed simulated webhook to this deployment's own endpoint. Refused outside fake mode. */
export const deliverWebhook = internalAction({
  args: { body: v.string() },
  handler: async (_ctx, { body }) => {
    if (peyMode() !== "fake") throw new Error("Simulated webhooks are only allowed in fake mode");
    const secret = webhookSecret();
    const base = siteUrl();
    if (!secret || !base) throw new Error("PEY_WEBHOOK_SECRET and CONVEX_SITE_URL are required");
    const now = Date.now();
    const id = `${FAKE_WEBHOOK_ID_PREFIX}${ulidLike(now)}`;
    const response = await fetch(`${base}/pey/webhook`, {
      method: "POST",
      headers: await signedWebhookHeaders(secret, id, body, now),
      body,
    });
    return { status: response.status, webhookId: id };
  },
});
