import { PEY_TEST_CLABE } from "../lib/validation";

export const MAX_AMOUNT_CENTAVOS = 10_000;

export type GuardCode =
  | "GUARD_AMOUNT_INVALID"
  | "GUARD_OVER_CAP"
  | "GUARD_TEST_CLABE_AMOUNT"
  | "GUARD_ONE_CENTAVO_ONLY"
  | "GUARD_PHONE_NOT_ALLOWED"
  | "GUARD_ACCOUNT_NOT_ACTIVE"
  | "GUARD_ACCOUNT_NOT_OWNED"
  | "GUARD_CHARGE_PAID"
  | "GUARD_PENDING_EXISTS";

export type GuardInput = {
  kind: "push" | "qr";
  /**
   * True when the request goes to live Pey (the bank account row's mode is "live"). The amount cap,
   * test-CLABE, one-centavo and allow-list rules protect real money, so fake requests skip them.
   */
  live: boolean;
  amountCentavos: number;
  phone?: string;
  bankAccount: { landlordId: string; status: string; clabe: string; isPeyTestAccount: boolean };
  lease: { landlordId: string };
  charge: { status: string };
  hasPendingAttemptOfKind: boolean;
  oneCentavoOnly: boolean;
  allowList: readonly string[];
};

export type GuardResult = { ok: true } | { ok: false; code: GuardCode };

/** Every Pey payment request must pass this check, both in the mutation and right before the call. */
export function assertSendable(input: GuardInput): GuardResult {
  const fail = (code: GuardCode): GuardResult => ({ ok: false, code });
  const { amountCentavos, live } = input;
  if (!Number.isInteger(amountCentavos) || amountCentavos <= 0) return fail("GUARD_AMOUNT_INVALID");
  if (live) {
    if (amountCentavos > MAX_AMOUNT_CENTAVOS) return fail("GUARD_OVER_CAP");
    const isTestAccount = input.bankAccount.isPeyTestAccount || input.bankAccount.clabe === PEY_TEST_CLABE;
    if (isTestAccount && amountCentavos !== 1) return fail("GUARD_TEST_CLABE_AMOUNT");
    if (input.oneCentavoOnly && amountCentavos !== 1) return fail("GUARD_ONE_CENTAVO_ONLY");
  }
  if (input.charge.status === "paid") return fail("GUARD_CHARGE_PAID");
  if (input.bankAccount.landlordId !== input.lease.landlordId) return fail("GUARD_ACCOUNT_NOT_OWNED");
  if (input.bankAccount.status !== "ACTIVE") return fail("GUARD_ACCOUNT_NOT_ACTIVE");
  if (input.kind === "push") {
    if (!input.phone) return fail("GUARD_PHONE_NOT_ALLOWED");
    if (live && !input.allowList.includes(input.phone)) return fail("GUARD_PHONE_NOT_ALLOWED");
  }
  if (input.hasPendingAttemptOfKind) return fail("GUARD_PENDING_EXISTS");
  return { ok: true };
}
