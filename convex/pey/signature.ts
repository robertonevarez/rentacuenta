import { constantTimeEqual, fromBase64, hmacSha256, toBase64 } from "../lib/crypto";

export const WEBHOOK_TOLERANCE_SECONDS = 300;

export type WebhookHeaders = {
  id: string | null;
  timestamp: string | null;
  signature: string | null;
};

export type VerifyResult = "ok" | "missing_headers" | "stale" | "bad_signature";

function secretKey(secret: string): Uint8Array<ArrayBuffer> {
  return fromBase64(secret.startsWith("whsec_") ? secret.slice("whsec_".length) : secret);
}

export async function signWebhook(
  secret: string,
  id: string,
  timestampSeconds: number,
  body: string,
): Promise<string> {
  const mac = await hmacSha256(secretKey(secret), `${id}.${timestampSeconds}.${body}`);
  return `v1,${toBase64(mac)}`;
}

/** Standard Webhooks verification over the raw body. */
export async function verifyWebhook(
  secret: string,
  headers: WebhookHeaders,
  rawBody: string,
  nowMs: number,
): Promise<VerifyResult> {
  const { id, timestamp, signature } = headers;
  if (!id || !timestamp || !signature) return "missing_headers";
  const ts = Number(timestamp);
  if (!/^\d+$/.test(timestamp) || Math.abs(nowMs / 1000 - ts) > WEBHOOK_TOLERANCE_SECONDS) {
    return "stale";
  }
  const expected = (await signWebhook(secret, id, ts, rawBody)).slice("v1,".length);
  let matched = false;
  for (const entry of signature.split(" ")) {
    const [version, sig] = entry.split(",", 2);
    if (version === "v1" && sig !== undefined && constantTimeEqual(sig, expected)) matched = true;
  }
  return matched ? "ok" : "bad_signature";
}

export async function signedWebhookHeaders(
  secret: string,
  id: string,
  body: string,
  nowMs: number,
): Promise<Record<string, string>> {
  const timestamp = Math.floor(nowMs / 1000);
  return {
    "content-type": "application/json",
    "webhook-id": id,
    "webhook-timestamp": String(timestamp),
    "webhook-signature": await signWebhook(secret, id, timestamp, body),
  };
}
