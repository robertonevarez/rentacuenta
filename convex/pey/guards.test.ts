import { describe, expect, test, vi } from "vitest";
import { PEY_TEST_CLABE } from "../lib/validation";
import { guardedCreatePush, guardedCreateQr } from "./client";
import { assertSendable, type GuardInput } from "./guards";
import type { PeyClient } from "./types";

const base: GuardInput = {
  kind: "push",
  live: true,
  amountCentavos: 1,
  phone: "5512345678",
  bankAccount: { landlordId: "L1", status: "ACTIVE", clabe: "012180001234567899", isPeyTestAccount: false },
  lease: { landlordId: "L1" },
  charge: { status: "scheduled" },
  hasPendingAttemptOfKind: false,
  oneCentavoOnly: true,
  allowList: ["5512345678"],
};

const code = (overrides: Partial<GuardInput>) => {
  const result = assertSendable({ ...base, ...overrides });
  return result.ok ? "ok" : result.code;
};

describe("assertSendable", () => {
  test("allows a 0.01 push to an allow-listed phone", () => {
    expect(code({})).toBe("ok");
  });

  test("hard cap of $100 MXN regardless of one-centavo mode", () => {
    expect(code({ amountCentavos: 10_001, oneCentavoOnly: false })).toBe("GUARD_OVER_CAP");
    expect(code({ amountCentavos: 1_250_000, oneCentavoOnly: false })).toBe("GUARD_OVER_CAP");
    expect(code({ amountCentavos: 10_000, oneCentavoOnly: false })).toBe("ok");
  });

  test("invalid amounts", () => {
    expect(code({ amountCentavos: 0 })).toBe("GUARD_AMOUNT_INVALID");
    expect(code({ amountCentavos: -1 })).toBe("GUARD_AMOUNT_INVALID");
    expect(code({ amountCentavos: 1.5 })).toBe("GUARD_AMOUNT_INVALID");
    expect(code({ amountCentavos: Number.NaN })).toBe("GUARD_AMOUNT_INVALID");
  });

  test("Pey's test CLABE only takes 0.01", () => {
    const testAccount = { ...base.bankAccount, clabe: PEY_TEST_CLABE, isPeyTestAccount: true };
    expect(code({ bankAccount: testAccount, amountCentavos: 2, oneCentavoOnly: false })).toBe(
      "GUARD_TEST_CLABE_AMOUNT",
    );
    expect(
      code({ bankAccount: { ...base.bankAccount, clabe: PEY_TEST_CLABE }, amountCentavos: 100, oneCentavoOnly: false }),
    ).toBe("GUARD_TEST_CLABE_AMOUNT");
    expect(code({ bankAccount: testAccount, amountCentavos: 1 })).toBe("ok");
  });

  test("one-centavo mode refuses anything but 0.01", () => {
    expect(code({ amountCentavos: 2 })).toBe("GUARD_ONE_CENTAVO_ONLY");
    expect(code({ amountCentavos: 2, oneCentavoOnly: false })).toBe("ok");
  });

  test("an empty allow-list blocks every push but not QR", () => {
    expect(code({ allowList: [] })).toBe("GUARD_PHONE_NOT_ALLOWED");
    expect(code({ phone: "5599999999" })).toBe("GUARD_PHONE_NOT_ALLOWED");
    expect(code({ phone: undefined })).toBe("GUARD_PHONE_NOT_ALLOWED");
    expect(code({ kind: "qr", phone: undefined, allowList: [] })).toBe("ok");
  });

  test("account, charge and pending-attempt checks", () => {
    expect(code({ bankAccount: { ...base.bankAccount, status: "PENDING" } })).toBe("GUARD_ACCOUNT_NOT_ACTIVE");
    expect(code({ lease: { landlordId: "L2" } })).toBe("GUARD_ACCOUNT_NOT_OWNED");
    expect(code({ charge: { status: "paid" } })).toBe("GUARD_CHARGE_PAID");
    expect(code({ hasPendingAttemptOfKind: true })).toBe("GUARD_PENDING_EXISTS");
  });
});

describe("assertSendable for fake Pey", () => {
  const fake = { live: false, oneCentavoOnly: true, allowList: [] as string[] };

  test("real-sized rent passes: the real-money rules only apply to live requests", () => {
    expect(code({ ...fake, amountCentavos: 1_250_000 })).toBe("ok");
    expect(code({ ...fake, kind: "qr", phone: undefined, amountCentavos: 1_250_000 })).toBe("ok");
    const testAccount = { ...base.bankAccount, clabe: PEY_TEST_CLABE, isPeyTestAccount: true };
    expect(code({ ...fake, bankAccount: testAccount, amountCentavos: 1_250_000 })).toBe("ok");
    expect(code({ ...fake, phone: "5599999999" })).toBe("ok");
  });

  test("the same $12,500 is refused when live", () => {
    expect(code({ amountCentavos: 1_250_000 })).toBe("GUARD_OVER_CAP");
    expect(code({ amountCentavos: 9_999 })).toBe("GUARD_ONE_CENTAVO_ONLY");
  });

  test("amount, account, charge, phone presence and pending checks still apply", () => {
    expect(code({ ...fake, amountCentavos: 0 })).toBe("GUARD_AMOUNT_INVALID");
    expect(code({ ...fake, amountCentavos: 12.5 })).toBe("GUARD_AMOUNT_INVALID");
    expect(code({ ...fake, bankAccount: { ...base.bankAccount, status: "ERROR" } })).toBe("GUARD_ACCOUNT_NOT_ACTIVE");
    expect(code({ ...fake, lease: { landlordId: "L2" } })).toBe("GUARD_ACCOUNT_NOT_OWNED");
    expect(code({ ...fake, charge: { status: "paid" } })).toBe("GUARD_CHARGE_PAID");
    expect(code({ ...fake, phone: undefined })).toBe("GUARD_PHONE_NOT_ALLOWED");
    expect(code({ ...fake, hasPendingAttemptOfKind: true })).toBe("GUARD_PENDING_EXISTS");
  });
});

describe("guarded Pey calls", () => {
  const spyClient = () => {
    const client = {
      mode: "fake",
      registerBankAccount: vi.fn(),
      getBankAccount: vi.fn(),
      createPush: vi.fn(async () => ({ ok: true as const, transactionId: "tx", codiId: "c" })),
      createQr: vi.fn(async () => ({ ok: true as const, id: "qr", qrString: "{}" })),
    } satisfies PeyClient;
    return client;
  };
  const request = { concept: "Renta", expiration: 600, numRef: "1", bankAccountId: "acct", metadata: {} };

  test("a refused push never reaches the client", async () => {
    const client = spyClient();
    const result = await guardedCreatePush(client, { ...base, kind: "push", phone: "5512345678", allowList: [] }, request);
    expect(result).toEqual({ ok: false, guard: "GUARD_PHONE_NOT_ALLOWED" });
    const over = await guardedCreateQr(client, { ...base, kind: "qr", amountCentavos: 20_000 }, request);
    expect(over).toEqual({ ok: false, guard: "GUARD_OVER_CAP" });
    expect(client.createPush).not.toHaveBeenCalled();
    expect(client.createQr).not.toHaveBeenCalled();
  });

  test("an allowed push sends the guarded amount in pesos to the guarded phone", async () => {
    const client = spyClient();
    const result = await guardedCreatePush(client, { ...base, kind: "push", phone: "5512345678" }, request);
    expect(result.ok).toBe(true);
    expect(client.createPush).toHaveBeenCalledWith({ ...request, amount: 0.01, phoneNumber: "5512345678" });
  });
});
