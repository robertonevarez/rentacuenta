import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import * as allowList from "./allowList";
import { testEnv } from "./test.env";
import { chargeForLease, landlordWithLease, routeFetchToTest, setup } from "./test.helpers";

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(Date.UTC(2026, 10, 15, 18, 0, 0));
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
  delete testEnv.PEY_MODE;
});

describe("fake Pey end to end", () => {
  test("simulatePayment sends a signed webhook that marks the charge paid", async () => {
    const t = setup();
    vi.stubGlobal("fetch", routeFetchToTest(t));
    const a = await landlordWithLease(t);
    const charge = await chargeForLease(t, a.leaseId);
    const attemptId = await t.run(async (ctx) => {
      await ctx.db.patch(charge._id, { status: "sent" });
      return await ctx.db.insert("payment_attempts", {
        chargeId: charge._id,
        kind: "push",
        initiatedBy: "landlord",
        amountCentavos: 1,
        numRef: charge.numRef,
        status: "pending",
        peyTransactionId: "fake_01TESTTRANSACTION0000000000",
        expirationSeconds: 600,
        expiresAt: Date.now() + 600_000,
        mode: "fake",
        createdAt: Date.now(),
      });
    });
    await t.mutation(api.devtools.simulatePayment, { sessionToken: a.landlord.token, attemptId });
    await t.finishAllScheduledFunctions(vi.runAllTimers);
    const [after, events] = await t.run(async (ctx) => [
      await ctx.db.get(charge._id),
      await ctx.db.query("webhook_events").collect(),
    ] as const);
    expect(after).toMatchObject({ status: "paid", paidVia: "codi" });
    expect(events[0]).toMatchObject({ outcome: "matched", simulated: true });
    const rows = (await t.query(api.charges.listForLandlord, { sessionToken: a.landlord.token })).rows;
    expect(rows[0].badge).toBe("Pagado");
  });

  test("simulated payments and webhooks are refused in live mode", async () => {
    const t = setup();
    const a = await landlordWithLease(t);
    const charge = await chargeForLease(t, a.leaseId);
    const attemptId = await t.run((ctx) =>
      ctx.db.insert("payment_attempts", {
        chargeId: charge._id,
        kind: "qr",
        initiatedBy: "landlord",
        amountCentavos: 1,
        numRef: charge.numRef,
        status: "pending",
        expirationSeconds: 600,
        mode: "fake",
        createdAt: Date.now(),
      }),
    );
    testEnv.PEY_MODE = "live";
    await expect(
      t.mutation(api.devtools.simulatePayment, { sessionToken: a.landlord.token, attemptId }),
    ).rejects.toThrow("SOLO_MODO_FAKE");
    await expect(t.action(internal.pey.fake.deliverWebhook, { body: "{}" })).rejects.toThrow("fake mode");
  });

  test("allow-list is internal-only and starts empty", async () => {
    const t = setup();
    expect(await t.query(internal.allowList.list, {})).toEqual([]);
    await t.mutation(internal.allowList.add, { phone: "5512345678", label: "iPhone Roberto" });
    await t.mutation(internal.allowList.add, { phone: "5512345678", label: "iPhone Roberto" });
    expect(await t.query(internal.allowList.list, {})).toHaveLength(1);
    expect(await t.mutation(internal.allowList.remove, { phone: "5512345678" })).toBe(1);
    for (const fn of [allowList.add, allowList.remove, allowList.list]) {
      expect((fn as unknown as { isInternal: boolean }).isInternal).toBe(true);
    }
  });

  test("crypto runtime check runs PBKDF2 and getRandomValues inside a mutation", async () => {
    const t = setup();
    const a = await t.mutation(internal.diagnostics.cryptoCheck, {});
    const b = await t.mutation(internal.diagnostics.cryptoCheck, {});
    expect(a.derivedBytes).toBe(32);
    expect(a.saltHex).not.toBe(b.saltHex);
  });
});
