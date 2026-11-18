import { constantTimeEqual, fromBase64, pbkdf2, randomBytes, toBase64 } from "./crypto";
import { pinPepper } from "./env";

export const PIN_ITERATIONS = 100_000;
export const MAX_PIN_FAILURES = 5;
export const LOCK_DURATIONS_MS = [15 * 60_000, 60 * 60_000, 24 * 60 * 60_000];

export function lockDurationMs(lockLevel: number): number {
  return LOCK_DURATIONS_MS[Math.min(lockLevel, LOCK_DURATIONS_MS.length) - 1];
}

export async function hashPin(pin: string) {
  const salt = randomBytes(16);
  const hash = await pbkdf2(pinPepper() + pin, salt, PIN_ITERATIONS);
  return { pinHash: toBase64(hash), pinSalt: toBase64(salt), pinIterations: PIN_ITERATIONS };
}

export async function verifyPin(
  user: { pinHash: string; pinSalt: string; pinIterations: number },
  pin: string,
): Promise<boolean> {
  const hash = await pbkdf2(pinPepper() + pin, fromBase64(user.pinSalt), user.pinIterations);
  return constantTimeEqual(toBase64(hash), user.pinHash);
}
