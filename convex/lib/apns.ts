import { internal } from "../_generated/api";
import type { Id } from "../_generated/dataModel";
import type { FunctionReference } from "convex/server";
import { env } from "../_generated/server";

export type PushEnvironment = "development" | "production";

export type ApnsConfig = {
  keyId: string;
  teamId: string;
  privateKey: string;
  bundleId: string;
  environment: PushEnvironment;
};

/** Device tokens of the server's APNs environment receive pushes; tokens of the other one wait. */
export function apnsEnvironment(): PushEnvironment {
  return env.APNS_ENV === "production" ? "production" : "development";
}

/** Null (fake mode: deliveries are recorded, nothing is sent) until all four APNs settings exist. */
export function apnsConfig(): ApnsConfig | null {
  const keyId = env.APNS_KEY_ID?.trim();
  const teamId = env.APNS_TEAM_ID?.trim();
  const privateKey = env.APNS_PRIVATE_KEY;
  const bundleId = env.APNS_BUNDLE_ID?.trim();
  if (!keyId || !teamId || !privateKey || !bundleId) return null;
  return { keyId, teamId, privateKey, bundleId, environment: apnsEnvironment() };
}

export function apnsHost(environment: PushEnvironment): string {
  return environment === "production" ? "api.push.apple.com" : "api.sandbox.push.apple.com";
}

/** Lowercase hex, as iOS hands it over: 32 bytes today, longer allowed. */
export function isDeviceToken(token: string): boolean {
  return /^[0-9a-f]{64,200}$/.test(token);
}

export type DeliveryPayload = {
  title: string;
  body: string;
  kind: string;
  chargeId?: string;
  role?: string;
};

export function apnsPayload(p: DeliveryPayload): string {
  return JSON.stringify({
    aps: { alert: { title: p.title, body: p.body }, sound: "default" },
    kind: p.kind,
    ...(p.chargeId ? { chargeId: p.chargeId } : {}),
    ...(p.role ? { role: p.role } : {}),
  });
}

export type ApnsResult = { token: string; status: number; reason?: string };

/** One HTTP/2 request per token; resolves with every token's outcome (never throws per token). */
export type ApnsSender = (tokens: string[], payload: string) => Promise<ApnsResult[]>;

/** APNs says the token will never work again: 410, or 400 BadDeviceToken / Unregistered. */
export function isDeadToken(result: ApnsResult): boolean {
  if (result.status === 410) return true;
  return result.status === 400 && (result.reason === "BadDeviceToken" || result.reason === "Unregistered");
}

type DeliveryCtx = {
  runQuery: <Q extends FunctionReference<"query", "internal">>(ref: Q, args: Q["_args"]) => Promise<Q["_returnType"]>;
  runMutation: <M extends FunctionReference<"mutation", "internal">>(
    ref: M,
    args: M["_args"],
  ) => Promise<M["_returnType"]>;
};

/**
 * Delivers one queued notification: skips it when it went stale (the charge got paid before a
 * scheduled reminder) or the person has no token for this environment, records it as "fake" when
 * there is no sender, otherwise sends and forgets the tokens APNs reports dead. Kept apart from the
 * Node action so tests can pass their own sender.
 */
export async function deliverNotification(
  ctx: DeliveryCtx,
  notificationId: Id<"notifications">,
  sender: ApnsSender | null,
  environment: PushEnvironment = apnsEnvironment(),
): Promise<string> {
  const data = await ctx.runQuery(internal.push.loadDelivery, { notificationId, environment });
  if (!data) return "missing";
  const record = (args: {
    status: "sent" | "fake" | "failed" | "skipped";
    detail?: string;
    tokenCount?: number;
    sentCount?: number;
    deadTokens?: string[];
  }) => ctx.runMutation(internal.push.recordDelivery, { notificationId, deadTokens: [], ...args });

  if (data.stale) {
    await record({ status: "skipped", detail: data.stale });
    return "skipped";
  }
  if (data.tokens.length === 0) {
    await record({ status: "skipped", detail: "no_tokens", tokenCount: 0 });
    return "skipped";
  }
  if (!sender) {
    await record({ status: "fake", tokenCount: data.tokens.length });
    return "fake";
  }
  const payload = apnsPayload(data.payload);
  let results: ApnsResult[];
  try {
    results = await sender(data.tokens, payload);
  } catch (e) {
    await record({ status: "failed", detail: String(e).slice(0, 200), tokenCount: data.tokens.length, sentCount: 0 });
    return "failed";
  }
  const sentCount = results.filter((r) => r.status === 200).length;
  const deadTokens = results.filter(isDeadToken).map((r) => r.token);
  const failures = results.filter((r) => r.status !== 200).map((r) => `${r.status}${r.reason ? ` ${r.reason}` : ""}`);
  await record({
    status: sentCount > 0 ? "sent" : "failed",
    detail: failures.length ? failures.join(", ").slice(0, 200) : undefined,
    tokenCount: data.tokens.length,
    sentCount,
    deadTokens,
  });
  return sentCount > 0 ? "sent" : "failed";
}
