import { Webhook } from "standardwebhooks";
import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import type { Id } from "../_generated/dataModel";
import { chargeForLease, landlordWithLease, postWebhook, setup, type TestConvex } from "../test.helpers";
import { testEnv } from "../test.env";
import { paymentPayload } from "./fake";
import { signWebhook, verifyWebhook } from "./signature";

const NOW = Date.UTC(2026, 10, 15, 18, 0, 0);

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(NOW);
});
afterEach(() => {
  vi.useRealTimers();
});

async function pendingAttempt(
  t: TestConvex,
  chargeId: Id<"charges">,
  kind: "push" | "qr",
  ids: { peyTransactionId?: string; peyQrId?: string },
) {
  return await t.run(async (ctx) => {
    const charge = (await ctx.db.get(chargeId))!;
    await ctx.db.patch(chargeId, { status: "sent" });
    return await ctx.db.insert("payment_attempts", {
      chargeId,
      kind,
      initiatedBy: "landlord",
      amountCentavos: charge.amountCentavos,
      numRef: charge.numRef,
      status: "pending",
      expirationSeconds: 600,
      expiresAt: Date.now() + 600_000,
      mode: "fake",
      createdAt: Date.now(),
      sentAt: Date.now(),
      ...ids,
    });
  });
}

function payment(overrides: Partial<Parameters<typeof paymentPayload>[0]> & { numRef: string }) {
  return paymentPayload({
    kind: "push",
    amountCentavos: 1,
    concept: "Renta",
    datePaidMs: Date.now(),
    externalMetadata: {},
    ...overrides,
  });
}

async function counts(t: TestConvex) {
  return await t.run(async (ctx) => ({
    events: (await ctx.db.query("webhook_events").collect()).length,
    payments: (await ctx.db.query("payments").collect()).length,
  }));
}

describe("signature verification", () => {
  test("interoperates with the standardwebhooks reference library", async () => {
    const secret = testEnv.PEY_WEBHOOK_SECRET!;
    const wh = new Webhook(secret);
    const body = JSON.stringify({ type: "x", n: 1 });
    const ts = Math.floor(NOW / 1000);
    const libSig = wh.sign("msg_1", new Date(ts * 1000), body);
    expect(libSig).toBe(await signWebhook(secret, "msg_1", ts, body));
    const headers = { id: "msg_1", timestamp: String(ts), signature: `v1,bogus ${libSig}` };
    expect(await verifyWebhook(secret, headers, body, NOW)).toBe("ok");
    expect(() =>
      wh.verify(body, {
        "webhook-id": "msg_1",
        "webhook-timestamp": String(ts),
        "webhook-signature": libSig,
      }),
    ).not.toThrow();
  });

  test("rejects unsigned, tampered, wrongly keyed and stale requests without storing them", async () => {
    const t = setup();
    const body = JSON.stringify({ type: "bank.account.updated" });
    const unsigned = await t.fetch("/pey/webhook", { method: "POST", body });
    expect(unsigned.status).toBe(400);

    const otherSecret = "whsec_" + btoa("another-secret-another-secret-12");
    expect((await postWebhook(t, { type: "x" }, { secret: otherSecret })).status).toBe(401);
    expect((await postWebhook(t, { type: "x" }, { nowMs: NOW - 301_000 })).status).toBe(401);
    expect((await postWebhook(t, { type: "x" }, { nowMs: NOW + 301_000 })).status).toBe(401);

    const ts = String(Math.floor(NOW / 1000));
    const sig = await signWebhook(testEnv.PEY_WEBHOOK_SECRET!, "msg_t", Number(ts), body);
    const tampered = await t.fetch("/pey/webhook", {
      method: "POST",
      headers: { "webhook-id": "msg_t", "webhook-timestamp": ts, "webhook-signature": sig },
      body: body.replace("bank", "bonk"),
    });
    expect(tampered.status).toBe(401);
    expect(await counts(t)).toEqual({ events: 0, payments: 0 });
  });

  test("accepts a valid event and returns 200 for unknown types", async () => {
    const t = setup();
    const res = await postWebhook(t, { type: "something.new" }, { webhookId: "msg_ok" });
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({ outcome: "ignored" });
    expect((await counts(t)).events).toBe(1);
  });
});

describe("bank account webhook", () => {
  test("bank.account.updated activates a pending account", async () => {
    const t = setup();
    const { bankAccountId, peyBankAccountId } = await landlordWithLease(t);
    await t.run((ctx) => ctx.db.patch(bankAccountId, { status: "PENDING" }));
    const res = await postWebhook(t, {
      type: "bank.account.updated",
      bankAccountId: peyBankAccountId,
      codiStatus: "ACTIVE",
    });
    expect(await res.json()).toEqual({ outcome: "bank_account_updated" });
    const account = await t.run((ctx) => ctx.db.get(bankAccountId));
    expect(account!.status).toBe("ACTIVE");
    expect(account!.activatedAt).toBeDefined();
  });
});

describe("bank account falling to ERROR", () => {
  test("bank.account.updated with ERROR moves an ACTIVE account to ERROR, which stays terminal", async () => {
    const t = setup();
    const { bankAccountId, peyBankAccountId } = await landlordWithLease(t);
    const update = (codiStatus: string) =>
      postWebhook(t, { type: "bank.account.updated", bankAccountId: peyBankAccountId, codiStatus });
    await update("ERROR");
    expect(await t.run((ctx) => ctx.db.get(bankAccountId))).toMatchObject({ status: "ERROR" });
    await update("ACTIVE");
    expect((await t.run((ctx) => ctx.db.get(bankAccountId)))!.status).toBe("ERROR");
  });
});

describe("payment webhooks", () => {
  test("push payment matched by transactionId marks the charge and attempt paid", async () => {
    const t = setup();
    const { leaseId, peyBankAccountId } = await landlordWithLease(t);
    const charge = await chargeForLease(t, leaseId);
    const attemptId = await pendingAttempt(t, charge._id, "push", { peyTransactionId: "fake_TX1" });
    const res = await postWebhook(
      t,
      payment({ numRef: charge.numRef, peyTransactionId: "fake_TX1", bankAccountId: peyBankAccountId }),
    );
    expect(await res.json()).toEqual({ outcome: "matched" });
    const [after, attempt, payments] = await t.run(async (ctx) => [
      await ctx.db.get(charge._id),
      await ctx.db.get(attemptId),
      await ctx.db.query("payments").collect(),
    ] as const);
    expect(after).toMatchObject({ status: "paid", paidVia: "codi", paidDate: "2026-11-15", daysLate: 0 });
    expect(attempt!.status).toBe("paid");
    expect(payments).toHaveLength(1);
    expect(payments[0]).toMatchObject({ matchedBy: "pey_id", isDuplicate: false, amountCentavos: 1 });
    expect(after!.paidPaymentId).toBe(payments[0]._id);
  });

  test("the same webhook-id twice and the same transaction twice are processed once", async () => {
    const t = setup();
    const { leaseId } = await landlordWithLease(t);
    const charge = await chargeForLease(t, leaseId);
    await pendingAttempt(t, charge._id, "push", { peyTransactionId: "fake_TX2" });
    const body = payment({ numRef: charge.numRef, peyTransactionId: "fake_TX2" });
    expect(await (await postWebhook(t, body, { webhookId: "msg_same" })).json()).toEqual({ outcome: "matched" });
    expect(await (await postWebhook(t, body, { webhookId: "msg_same" })).json()).toEqual({
      outcome: "duplicate_event",
    });
    expect(await (await postWebhook(t, body, { webhookId: "msg_retry" })).json()).toEqual({
      outcome: "duplicate_event",
    });
    expect(await counts(t)).toEqual({ events: 2, payments: 1 });
  });

  test("QR matched by codiQrId; a second payment of the same QR is a hidden duplicate", async () => {
    const t = setup();
    const { leaseId } = await landlordWithLease(t);
    const charge = await chargeForLease(t, leaseId);
    await pendingAttempt(t, charge._id, "qr", { peyQrId: "abcdef1234" });
    const first = await postWebhook(t, payment({ kind: "qr", numRef: charge.numRef, peyQrId: "abcdef1234" }));
    expect(await first.json()).toEqual({ outcome: "matched" });
    const paidAt = (await t.run((ctx) => ctx.db.get(charge._id)))!.paidAt;
    vi.setSystemTime(NOW + 60_000);
    const second = await postWebhook(t, payment({ kind: "qr", numRef: charge.numRef, peyQrId: "abcdef1234" }));
    expect(await second.json()).toEqual({ outcome: "duplicate_payment" });
    const payments = await t.run((ctx) => ctx.db.query("payments").collect());
    expect(payments.map((p) => p.isDuplicate)).toEqual([false, true]);
    expect((await t.run((ctx) => ctx.db.get(charge._id)))!.paidAt).toBe(paidAt);
  });

  test("numRef fallback when no attempt has the Pey id, checked against the bank account", async () => {
    const t = setup();
    const { leaseId, peyBankAccountId } = await landlordWithLease(t);
    const charge = await chargeForLease(t, leaseId);
    const wrongAccount = await postWebhook(
      t,
      payment({ numRef: charge.numRef, peyTransactionId: "fake_TX3", bankAccountId: "fake_OTHER" }),
    );
    expect(await wrongAccount.json()).toEqual({ outcome: "unmatched" });
    const ok = await postWebhook(
      t,
      payment({ numRef: charge.numRef, peyTransactionId: "fake_TX4", bankAccountId: peyBankAccountId }),
    );
    expect(await ok.json()).toEqual({ outcome: "matched" });
    const payments = await t.run((ctx) => ctx.db.query("payments").collect());
    expect(payments.map((p) => p.matchedBy)).toEqual(["none", "num_ref"]);
    expect((await t.run((ctx) => ctx.db.get(charge._id)))!.status).toBe("paid");
  });

  test("underpayment is recorded without marking paid; other env is skipped", async () => {
    const t = setup();
    const { leaseId } = await landlordWithLease(t, { rentCentavos: 500 });
    const charge = await chargeForLease(t, leaseId);
    const under = await postWebhook(t, payment({ numRef: charge.numRef, amountCentavos: 499 }));
    expect(await under.json()).toEqual({ outcome: "matched" });
    expect((await t.run((ctx) => ctx.db.get(charge._id)))!.status).toBe("scheduled");
    const other = await postWebhook(
      t,
      payment({ numRef: charge.numRef, amountCentavos: 500, externalMetadata: { env: "prod" } }),
    );
    expect(await other.json()).toEqual({ outcome: "other_env" });
    const payments = await t.run((ctx) => ctx.db.query("payments").collect());
    expect(payments).toHaveLength(1);
    expect(payments[0].amountMismatch).toBe(true);
  });

  test("an underpayment leaves the attempt pending, so the charge can still be paid", async () => {
    const t = setup();
    const { leaseId } = await landlordWithLease(t, { rentCentavos: 500 });
    const charge = await chargeForLease(t, leaseId);
    const attemptId = await pendingAttempt(t, charge._id, "push", { peyTransactionId: "fake_TXU" });
    const res = await postWebhook(
      t,
      payment({ numRef: charge.numRef, peyTransactionId: "fake_TXU", amountCentavos: 499 }),
    );
    expect(await res.json()).toEqual({ outcome: "matched" });
    const [after, attempt, payments] = await t.run(async (ctx) => [
      await ctx.db.get(charge._id),
      await ctx.db.get(attemptId),
      await ctx.db.query("payments").collect(),
    ] as const);
    expect(after!.status).toBe("sent");
    expect(attempt!.status).toBe("pending");
    expect(payments.map((p) => [p.amountMismatch, p.attemptId])).toEqual([[true, attemptId]]);
  });

  test("a payment with a missing, non-numeric or zero amount is an error and pays nothing", async () => {
    const t = setup();
    const { leaseId } = await landlordWithLease(t);
    const charge = await chargeForLease(t, leaseId);
    const attemptId = await pendingAttempt(t, charge._id, "push", { peyTransactionId: "fake_TXN" });
    for (const amount of [undefined, "abc", 0, -1]) {
      const body = { ...payment({ numRef: charge.numRef, peyTransactionId: "fake_TXN" }), amount };
      expect(await (await postWebhook(t, body)).json()).toEqual({ outcome: "error" });
    }
    const [after, attempt] = await t.run(async (ctx) => [
      await ctx.db.get(charge._id),
      await ctx.db.get(attemptId),
    ] as const);
    expect([after!.status, attempt!.status]).toEqual(["sent", "pending"]);
    expect(await counts(t)).toEqual({ events: 4, payments: 0 });
  });

  test("a payment after the grace period records days late", async () => {
    const t = setup();
    const { leaseId } = await landlordWithLease(t, { dueDay: 10 });
    const charge = await chargeForLease(t, leaseId);
    await t.run((ctx) => ctx.db.patch(charge._id, { status: "late" }));
    await postWebhook(t, payment({ numRef: charge.numRef }));
    expect(await t.run((ctx) => ctx.db.get(charge._id))).toMatchObject({ status: "paid", daysLate: 5 });
  });
});
