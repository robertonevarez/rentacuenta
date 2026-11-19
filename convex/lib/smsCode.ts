import { randomBytes, sha256Hex } from "./crypto";
import { pinPepper, smsMode, smsStaticCode } from "./env";

export const CODE_LENGTH = 6;
export const CODE_TTL_MS = 10 * 60_000;
export const MAX_CODE_ATTEMPTS = 5;
/** A second request inside this window reuses the code already sent instead of sending another. */
export const RESEND_AFTER_MS = 30_000;
export const MAX_CODES_PER_HOUR = 5;
/** How long a verified phone may take to finish sign-up (the name step). */
export const SIGNUP_TTL_MS = 30 * 60_000;

export function isCodeShaped(code: string): boolean {
  return new RegExp(`^[0-9]{${CODE_LENGTH}}$`).test(code);
}

/** Static mode always issues the same code and sends nothing; live mode draws a random one. */
export function newCode(): string {
  if (smsMode() === "static") return smsStaticCode();
  const [a, b, c, d] = randomBytes(4);
  const n = ((a << 24) | (b << 16) | (c << 8) | d) >>> 0;
  return String(n % 10 ** CODE_LENGTH).padStart(CODE_LENGTH, "0");
}

/** Codes are stored only as a peppered hash bound to the phone. */
export async function hashCode(phone: string, code: string): Promise<string> {
  return await sha256Hex(`${pinPepper()}:sms:${phone}:${code}`);
}
