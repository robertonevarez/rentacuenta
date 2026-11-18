import { peyApiKey, peyMode, type PeyMode } from "../lib/env";
import { makeFakeClient } from "./fake";
import { assertSendable, type GuardCode, type GuardInput } from "./guards";
import { makeLiveClient, makeNotConfiguredClient } from "./live";
import type { CreatePushInput, CreateQrInput, PeyClient, PeyError, PeyResult } from "./types";

/**
 * Live requests need both `PEY_MODE=live` and `PEY_API_KEY`. Anything else gets
 * the fake client, or a client that fails with PEY_NOT_CONFIGURED for rows that
 * were created in live mode.
 */
export function peyClientFor(rowMode: PeyMode = peyMode()): PeyClient {
  if (rowMode === "fake") return makeFakeClient();
  const key = peyApiKey();
  if (peyMode() !== "live" || !key) return makeNotConfiguredClient();
  return makeLiveClient(key);
}

type GuardRefusal = { ok: false; guard: GuardCode };

function guardRefusal(guard: GuardInput): GuardRefusal | null {
  const result = assertSendable(guard);
  return result.ok ? null : { ok: false, guard: result.code };
}

/** The only path to Pey's push endpoint; the amount always comes from the guarded centavos. */
export async function guardedCreatePush(
  client: PeyClient,
  guard: GuardInput & { kind: "push"; phone: string },
  request: Omit<CreatePushInput, "amount" | "phoneNumber">,
): Promise<GuardRefusal | PeyResult<{ transactionId: string; codiId: string }> | PeyError> {
  const refusal = guardRefusal(guard);
  if (refusal) return refusal;
  return await client.createPush({
    ...request,
    amount: guard.amountCentavos / 100,
    phoneNumber: guard.phone,
  });
}

/** The only path to Pey's QR endpoint. */
export async function guardedCreateQr(
  client: PeyClient,
  guard: GuardInput & { kind: "qr" },
  request: Omit<CreateQrInput, "amount">,
): Promise<GuardRefusal | PeyResult<{ id: string; qrString: string }>> {
  const refusal = guardRefusal(guard);
  if (refusal) return refusal;
  return await client.createQr({ ...request, amount: guard.amountCentavos / 100 });
}
