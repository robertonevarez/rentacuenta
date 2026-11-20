import { env } from "../_generated/server";

export type PeyMode = "fake" | "live";

export function peyMode(): PeyMode {
  return env.PEY_MODE === "live" ? "live" : "fake";
}

export function appEnv(): string {
  return env.APP_ENV ?? "dev";
}

export function oneCentavoOnly(): boolean {
  return env.PEY_ONE_CENTAVO_ONLY !== "false";
}

export type SmsMode = "static" | "live";

/**
 * "static" (the default) sends no SMS and accepts one fixed code, for the demo. Prod is always
 * "live", whatever SMS_MODE says, so a missing or stray setting can't open every account.
 */
export function smsMode(): SmsMode {
  if (appEnv() === "prod") return "live";
  return env.SMS_MODE === "live" ? "live" : "static";
}

export function smsStaticCode(): string {
  const configured = env.SMS_STATIC_CODE;
  return configured && /^[0-9]{6}$/.test(configured) ? configured : "123456";
}

/** Server-side secret mixed into every stored SMS code hash. Named for the PIN login it first served. */
export function pinPepper(): string {
  const pepper = env.PIN_PEPPER;
  if (!pepper) throw new Error("PIN_PEPPER is not set");
  return pepper;
}

export function webhookSecret(): string | undefined {
  return env.PEY_WEBHOOK_SECRET || undefined;
}

export function peyApiKey(): string | undefined {
  return env.PEY_API_KEY || undefined;
}

export function pushExpirationSeconds(): number {
  const configured = Number(env.PEY_PUSH_EXPIRATION_SECONDS);
  return Number.isFinite(configured) && configured >= 360 ? Math.floor(configured) : 600;
}

/** Fake mode only: seconds after which every new pending attempt is paid automatically. 0 = off. */
export function fakeAutopaySeconds(): number {
  const configured = Number(env.FAKE_PEY_AUTOPAY_SECONDS);
  return Number.isFinite(configured) && configured > 0 ? configured : 0;
}

export function publicWebUrl(): string {
  return (env.PUBLIC_WEB_URL || "https://rentacuenta.com").replace(/\/+$/, "");
}

export function siteUrl(): string | undefined {
  return env.CONVEX_SITE_URL || undefined;
}
