import { internal } from "./_generated/api";
import { internalAction, internalMutation } from "./_generated/server";
import { pbkdf2, randomBytes, toHex } from "./lib/crypto";
import { PIN_ITERATIONS } from "./lib/pin";

/** Day-1 runtime check: Web Crypto PBKDF2 and getRandomValues inside a mutation. */
export const cryptoCheck = internalMutation({
  args: {},
  handler: async () => {
    const salt = randomBytes(16);
    const derived = await pbkdf2("pepper-check-123456", salt, PIN_ITERATIONS);
    return { saltHex: toHex(salt), derivedBytes: derived.length, iterations: PIN_ITERATIONS };
  },
});

export const cryptoTiming = internalAction({
  args: {},
  handler: async (
    ctx,
  ): Promise<{ elapsedMsForTwoMutations: number; derivedBytes: number; saltsDiffer: boolean }> => {
    const started = Date.now();
    const first = await ctx.runMutation(internal.diagnostics.cryptoCheck, {});
    const second = await ctx.runMutation(internal.diagnostics.cryptoCheck, {});
    return {
      elapsedMsForTwoMutations: Date.now() - started,
      derivedBytes: first.derivedBytes,
      saltsDiffer: first.saltHex !== second.saltHex,
    };
  },
});
