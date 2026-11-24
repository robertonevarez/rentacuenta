import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import { conceptFor, periodLabel } from "./lib/payments";
import { testEnv } from "./test.env";
import {
  chargeForLease,
  landlordWithLease,
  routeFetchToTest,
  setup,
  signUp,
  type TestConvex,
} from "./test.helpers";

const NOW = Date.UTC(2026, 10, 17, 18, 0, 0);

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(NOW);
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
  delete testEnv.PEY_MODE;
  delete testEnv.PEY_API_KEY;
  delete testEnv.FAKE_PEY_AUTOPAY_SECONDS;
});

/**
 * Runs the functions scheduled for now (the Pey action, a simulated webhook) but not later ones such
 * as expiries. convex-test pins each transaction a millisecond or so ahead of the clock, so "now"
 * needs a small step rather than zero.
 */
async function runNow(t: TestConvex) {
  vi.advanceTimersByTime(2_000);
  await t.finishInProgressScheduledFunctions();
}

const attemptRow = (t: TestConvex, id: Id<"payment_attempts">) => t.run((ctx) => ctx.db.get(id));
const chargeRow = (t: TestConvex, id: Id<"charges">) => t.run((ctx) => ctx.db.get(id));
const attemptCount = (t: TestConvex) => t.run(async (ctx) => (await ctx.db.query("payment_attempts").collect()).length);

function jsonResponse(status: number, body: unknown) {
  return new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });
}

async function withTenant(t: TestConvex, opts: Parameters<typeof landlordWithLease>[1] = {}) {
  const a = await landlordWithLease(t, opts);
  const tenant = await signUp(t, { phone: a.tenantPhone, name: "Ana López" });
  const charge = await chargeForLease(t, a.leaseId);
  return { ...a, tenant, charge };
}

describe("concept and labels", () => {
  test("Spanish short month, at most 40 characters", () => {
    expect(conceptFor("2026-11", "Depto 3")).toBe("Renta nov 2026 Depto 3");
    expect(conceptFor("2027-01", "  Casa   grande ")).toBe("Renta ene 2027 Casa grande");
    const long = conceptFor("2026-12", "Departamento 302 de la torre norte con vista");
    expect(long.length).toBeLessThanOrEqual(40);
    expect(long.startsWith("Renta dic 2026 Departamento")).toBe(true);
    expect(periodLabel("2026-11")).toBe("noviembre 2026");
  });
});

describe("fake Pey end to end", () => {
  test("cobrarAhora push at a real-sized rent: created -> pending -> simulated payment -> paid", async () => {
    const t = setup();
    vi.stubGlobal("fetch", routeFetchToTest(t));
    const a = await withTenant(t, { rentCentavos: 1_250_000 });
    const tok = { sessionToken: a.landlord.token };
    const { attemptId } = await t.mutation(api.payments.cobrarAhora, { ...tok, chargeId: a.charge._id, kind: "push" });
    expect(await t.query(api.attempts.get, { ...tok, attemptId })).toMatchObject({ status: "created", kind: "push" });

    await runNow(t);
    const attempt = await attemptRow(t, attemptId);
    expect(attempt).toMatchObject({
      status: "pending",
      phone: a.tenantPhone,
      initiatedBy: "landlord",
      amountCentavos: 1_250_000,
      expirationSeconds: 600,
      mode: "fake",
    });
    expect(attempt!.expiresAt).toBe(attempt!.sentAt! + 600_000);
    expect(attempt!.peyTransactionId).toMatch(/^fake_/);
    expect(attempt!.peyCodiId).toMatch(/^\d{20}$/);
    expect((await chargeRow(t, a.charge._id))!.status).toBe("sent");
    const { rows } = await t.query(api.charges.listForLandlord, tok);
    expect(rows[0].latestAttempt).toEqual({ _id: attemptId, kind: "push", status: "pending", expiresAt: attempt!.expiresAt });

    await t.mutation(api.devtools.simulatePayment, { ...tok, attemptId });
    await runNow(t);
    expect(await chargeRow(t, a.charge._id)).toMatchObject({ status: "paid", paidVia: "codi" });
    const view = await t.query(api.attempts.get, { ...tok, attemptId });
    expect(view).toMatchObject({ status: "paid", chargeStatus: "paid", tenantName: "Ana López", unitLabel: "Depto 3" });
    const history = await t.query(api.charges.listForLease, { ...tok, leaseId: a.leaseId });
    expect(history[0].latestAttempt).toMatchObject({ _id: attemptId, status: "paid" });
  });

  test("cobrarAhora QR: one open QR per charge, paid by a simulated QR webhook", async () => {
    const t = setup();
    vi.stubGlobal("fetch", routeFetchToTest(t));
    const a = await withTenant(t);
    const tok = { sessionToken: a.landlord.token };
    const args = { ...tok, chargeId: a.charge._id, kind: "qr" as const };
    const { attemptId } = await t.mutation(api.payments.cobrarAhora, args);
    expect((await t.mutation(api.payments.cobrarAhora, args)).attemptId).toBe(attemptId);
    await runNow(t);
    expect((await t.mutation(api.payments.cobrarAhora, args)).attemptId).toBe(attemptId);
    expect(await attemptCount(t)).toBe(1);
    const view = await t.query(api.attempts.get, { ...tok, attemptId });
    expect(view).toMatchObject({ kind: "qr", status: "pending" });
    expect(view.expiresAt! - NOW).toBeGreaterThanOrEqual(600_000);
    expect(JSON.parse(view.qrString!)).toMatchObject({ TYP: 1 });

    // A push can still go out while the QR is open; only a second push is refused.
    await t.mutation(api.payments.cobrarAhora, { ...args, kind: "push" });

    await t.mutation(api.devtools.simulatePayment, { ...tok, attemptId });
    await runNow(t);
    expect((await chargeRow(t, a.charge._id))!.status).toBe("paid");
    expect((await attemptRow(t, attemptId))!.status).toBe("paid");
    const payments = await t.run((ctx) => ctx.db.query("payments").collect());
    expect(payments.map((p) => [p.type, p.matchedBy])).toEqual([["codi.qr.payment_received", "pey_id"]]);
  });

  test("an expired QR is replaced by a new one, and the charge goes back to expired", async () => {
    const t = setup();
    const a = await withTenant(t);
    const args = { sessionToken: a.landlord.token, chargeId: a.charge._id, kind: "qr" as const };
    const first = await t.mutation(api.payments.cobrarAhora, args);
    await runNow(t);
    vi.advanceTimersByTime(661_000);
    await t.finishInProgressScheduledFunctions();
    expect((await attemptRow(t, first.attemptId))!.status).toBe("expired");
    expect((await chargeRow(t, a.charge._id))!.status).toBe("expired");
    const second = await t.mutation(api.payments.cobrarAhora, args);
    expect(second.attemptId).not.toBe(first.attemptId);
  });

  test("pagarPush sends to the tenant's own celular; the receipt follows the payment", async () => {
    const t = setup();
    vi.stubGlobal("fetch", routeFetchToTest(t));
    const a = await withTenant(t, { rentCentavos: 1_250_000 });
    const tok = { sessionToken: a.tenant.token };
    const { attemptId } = await t.mutation(api.payments.pagarPush, { ...tok, chargeId: a.charge._id });
    await runNow(t);
    expect(await attemptRow(t, attemptId)).toMatchObject({
      status: "pending",
      phone: a.tenant.phone,
      initiatedBy: "tenant_app",
      initiatedByUserId: a.tenant.userId,
    });
    await expect(t.query(api.receipts.get, { ...tok, chargeId: a.charge._id })).rejects.toThrow("NO_ENCONTRADO");

    await t.mutation(api.devtools.simulatePayment, { ...tok, attemptId });
    await runNow(t);
    const rentals = await t.query(api.charges.listForTenant, tok);
    expect(rentals[0].charges[0]).toMatchObject({ status: "paid", latestAttempt: { _id: attemptId, kind: "push", status: "paid" } });

    const receipt = await t.query(api.receipts.get, { ...tok, chargeId: a.charge._id });
    expect(receipt).toMatchObject({
      folio: `RC-${a.charge.numRef}`,
      landlordName: "Roberto",
      tenantName: "Ana López",
      unitLabel: "Depto 3",
      period: "2026-11",
      periodLabel: "noviembre 2026",
      amountCentavos: 1_250_000,
      paidDate: "2026-11-17",
      paidVia: "codi",
      dueDate: "2026-11-15",
      daysLate: 2,
    });
    expect(receipt.paidAt! - NOW).toBeLessThan(60_000);
    expect(receipt.trackingKey).toMatch(/^FAKE\d{8}$/);
    expect(receipt.codiFolio).toMatch(/^\d{20}$/);
    expect(await t.query(api.receipts.get, { sessionToken: a.landlord.token, chargeId: a.charge._id })).toEqual(receipt);
    const json = JSON.stringify(receipt);
    expect(json).not.toContain(a.tenant.phone);
    expect(json).not.toContain(a.landlord.phone);
    expect(json).not.toMatch(/clabe|phone|celular/i);
    const account = await t.run((ctx) => ctx.db.get(a.bankAccountId));
    expect(json).not.toContain(account!.clabe);
  });

  test("FAKE_PEY_AUTOPAY_SECONDS pays a fake request on its own", async () => {
    const t = setup();
    vi.stubGlobal("fetch", routeFetchToTest(t));
    testEnv.FAKE_PEY_AUTOPAY_SECONDS = "5";
    const a = await withTenant(t);
    await t.mutation(api.payments.cobrarAhora, { sessionToken: a.landlord.token, chargeId: a.charge._id, kind: "push" });
    await runNow(t);
    expect((await chargeRow(t, a.charge._id))!.status).toBe("sent");
    vi.advanceTimersByTime(5_000);
    await t.finishInProgressScheduledFunctions();
    await runNow(t);
    expect((await chargeRow(t, a.charge._id))!.status).toBe("paid");
  });
});

describe("authorization", () => {
  test("another landlord, a stranger or the landlord as payer get NO_ENCONTRADO", async () => {
    const t = setup();
    const a = await withTenant(t);
    const other = await signUp(t, { name: "Otro arrendador" });
    const chargeId = a.charge._id;
    await expect(
      t.mutation(api.payments.cobrarAhora, { sessionToken: other.token, chargeId, kind: "push" }),
    ).rejects.toThrow("NO_ENCONTRADO");
    await expect(
      t.mutation(api.payments.cobrarAhora, { sessionToken: a.tenant.token, chargeId, kind: "qr" }),
    ).rejects.toThrow("NO_ENCONTRADO");
    await expect(t.mutation(api.payments.pagarPush, { sessionToken: other.token, chargeId })).rejects.toThrow(
      "NO_ENCONTRADO",
    );
    await expect(t.mutation(api.payments.pagarPush, { sessionToken: a.landlord.token, chargeId })).rejects.toThrow(
      "NO_ENCONTRADO",
    );

    const { attemptId } = await t.mutation(api.payments.pagarPush, { sessionToken: a.tenant.token, chargeId });
    await expect(t.query(api.attempts.get, { sessionToken: other.token, attemptId })).rejects.toThrow("NO_ENCONTRADO");
    expect((await t.query(api.attempts.get, { sessionToken: a.landlord.token, attemptId })).kind).toBe("push");
    await t.run((ctx) => ctx.db.patch(chargeId, { status: "paid", paidVia: "codi", paidDate: "2026-11-17" }));
    await expect(t.query(api.receipts.get, { sessionToken: other.token, chargeId })).rejects.toThrow("NO_ENCONTRADO");
    expect(await attemptCount(t)).toBe(1);
  });

  test("attempts.get never exposes phones, the CLABE or Pey's raw error text", async () => {
    const t = setup();
    const a = await withTenant(t);
    const { attemptId } = await t.mutation(api.payments.cobrarAhora, {
      sessionToken: a.landlord.token,
      chargeId: a.charge._id,
      kind: "push",
    });
    await t.run((ctx) =>
      ctx.db.patch(attemptId, { status: "failed", failureCode: "SERVICE_UNAVAILABLE", failureMessage: "raw pey text" }),
    );
    const view = await t.query(api.attempts.get, { sessionToken: a.tenant.token, attemptId });
    const allowed = new Set([
        "_id",
        "amountCentavos",
        "chargeId",
        "chargeKind",
        "chargeLabel",
        "chargePeriod",
        "chargeStatus",
        "expiresAt",
        "failureCode",
        "kind",
        "qrString",
        "status",
        "tenantName",
        "unitLabel",
    ]);
    expect(Object.keys(view).filter((k) => !allowed.has(k))).toEqual([]);
    expect(view.failureCode).toBe("SERVICE_UNAVAILABLE");
    expect(JSON.stringify(view)).not.toContain(a.tenantPhone);
    expect(JSON.stringify(view)).not.toContain("raw pey text");
  });
});

describe("refusals", () => {
  test("YA_PAGADO, CUENTA_NO_VALIDA and SOLICITUD_PENDIENTE", async () => {
    const t = setup();
    const a = await withTenant(t);
    const push = { sessionToken: a.landlord.token, chargeId: a.charge._id, kind: "push" as const };
    await t.mutation(api.payments.cobrarAhora, push);
    await expect(t.mutation(api.payments.cobrarAhora, push)).rejects.toThrow("SOLICITUD_PENDIENTE");
    await expect(
      t.mutation(api.payments.pagarPush, { sessionToken: a.tenant.token, chargeId: a.charge._id }),
    ).rejects.toThrow("SOLICITUD_PENDIENTE");

    const b = await withTenant(t);
    await t.run((ctx) => ctx.db.patch(b.bankAccountId, { status: "ERROR" }));
    for (const kind of ["push", "qr"] as const) {
      await expect(
        t.mutation(api.payments.cobrarAhora, { sessionToken: b.landlord.token, chargeId: b.charge._id, kind }),
      ).rejects.toThrow("CUENTA_NO_VALIDA");
    }

    await t.run((ctx) => ctx.db.patch(b.charge._id, { status: "paid", paidVia: "declared" }));
    await expect(
      t.mutation(api.payments.cobrarAhora, { sessionToken: b.landlord.token, chargeId: b.charge._id, kind: "qr" }),
    ).rejects.toThrow("YA_PAGADO");
    await expect(
      t.mutation(api.payments.pagarPush, { sessionToken: b.tenant.token, chargeId: b.charge._id }),
    ).rejects.toThrow("YA_PAGADO");
    expect(await attemptCount(t)).toBe(1);
  });

  test("RENTA_TERMINADA: the landlord can't charge an ended lease; the tenant can pay what it covered", async () => {
    const t = setup();
    const a = await withTenant(t);
    await t.mutation(api.leases.end, { sessionToken: a.landlord.token, leaseId: a.leaseId });
    await expect(
      t.mutation(api.payments.cobrarAhora, { sessionToken: a.landlord.token, chargeId: a.charge._id, kind: "push" }),
    ).rejects.toThrow("RENTA_TERMINADA");
    expect(await t.mutation(api.payments.pagarPush, { sessionToken: a.tenant.token, chargeId: a.charge._id })).toHaveProperty(
      "attemptId",
    );

    const b = await withTenant(t);
    await t.run((ctx) => ctx.db.patch(b.leaseId, { status: "ended", endDate: "2026-11-10" }));
    await expect(
      t.mutation(api.payments.pagarPush, { sessionToken: b.tenant.token, chargeId: b.charge._id }),
    ).rejects.toThrow("RENTA_TERMINADA");
  });

  test("live accounts: CELULAR_NO_PERMITIDO and MONTO_NO_PERMITIDO; fake ones skip both", async () => {
    const t = setup();
    const a = await withTenant(t);
    await t.run((ctx) => ctx.db.patch(a.bankAccountId, { mode: "live" }));
    const push = { sessionToken: a.landlord.token, chargeId: a.charge._id, kind: "push" as const };
    await expect(t.mutation(api.payments.cobrarAhora, push)).rejects.toThrow("CELULAR_NO_PERMITIDO");
    await expect(
      t.mutation(api.payments.pagarPush, { sessionToken: a.tenant.token, chargeId: a.charge._id }),
    ).rejects.toThrow("CELULAR_NO_PERMITIDO");

    for (const amountCentavos of [2, 20_000]) {
      await t.run((ctx) => ctx.db.patch(a.charge._id, { amountCentavos }));
      await expect(t.mutation(api.payments.cobrarAhora, { ...push, kind: "qr" })).rejects.toThrow(
        "MONTO_NO_PERMITIDO",
      );
    }
    expect(await attemptCount(t)).toBe(0);

    await t.run((ctx) => ctx.db.patch(a.bankAccountId, { mode: "fake" }));
    expect(await t.mutation(api.payments.cobrarAhora, push)).toHaveProperty("attemptId");
  });
});

describe("live Pey (stubbed)", () => {
  async function liveSetup(t: TestConvex) {
    const a = await withTenant(t);
    await t.run((ctx) => ctx.db.patch(a.bankAccountId, { mode: "live" }));
    await runNow(t);
    testEnv.PEY_MODE = "live";
    testEnv.PEY_API_KEY = "test-key-not-real";
    await t.run((ctx) => ctx.db.insert("allowed_phones", { phone: a.tenantPhone, label: "Ana", addedAt: NOW }));
    return a;
  }

  function stubPey(responses: Record<string, () => Response>) {
    const calls: { key: string; body?: unknown }[] = [];
    vi.stubGlobal("fetch", async (url: string, init?: RequestInit) => {
      const key = `${init?.method} ${new URL(url).pathname}`;
      calls.push({ key, body: init?.body ? JSON.parse(String(init.body)) : undefined });
      const match = Object.entries(responses).find(([k]) => key.startsWith(k));
      return match ? match[1]() : jsonResponse(500, { error: { type: "INTERNAL_SERVER_ERROR", message: "x" } });
    });
    return calls;
  }

  test("the CLABE is rechecked right before the request; one that fell to ERROR stops it", async () => {
    const t = setup();
    const a = await liveSetup(t);
    const calls = stubPey({
      "GET /bank-account/": () => jsonResponse(200, { id: a.peyBankAccountId, codiStatus: "ERROR", errorMessage: "x" }),
    });
    const { attemptId } = await t.mutation(api.payments.cobrarAhora, {
      sessionToken: a.landlord.token,
      chargeId: a.charge._id,
      kind: "push",
    });
    await runNow(t);
    expect(await attemptRow(t, attemptId)).toMatchObject({ status: "failed", failureCode: "GUARD_ACCOUNT_NOT_ACTIVE" });
    expect((await t.run((ctx) => ctx.db.get(a.bankAccountId)))!.status).toBe("ERROR");
    expect(calls.map((c) => c.key)).toEqual([`GET /bank-account/${a.peyBankAccountId}`]);
    expect((await chargeRow(t, a.charge._id))!.status).toBe("scheduled");
  });

  test("an ACTIVE CLABE gets the guarded request with concept, expiration and metadata", async () => {
    const t = setup();
    const a = await liveSetup(t);
    const calls = stubPey({
      "GET /bank-account/": () => jsonResponse(200, { id: a.peyBankAccountId, codiStatus: "ACTIVE" }),
      "POST /codi/pn": () => jsonResponse(200, { transactionId: "01LIVETX", codiId: "12345678901234567890" }),
    });
    const { attemptId } = await t.mutation(api.payments.cobrarAhora, {
      sessionToken: a.landlord.token,
      chargeId: a.charge._id,
      kind: "push",
    });
    await runNow(t);
    expect(await attemptRow(t, attemptId)).toMatchObject({
      status: "pending",
      mode: "live",
      peyTransactionId: "01LIVETX",
      peyCodiId: "12345678901234567890",
    });
    expect(calls[1]).toEqual({
      key: "POST /codi/pn",
      body: {
        amount: 0.01,
        phoneNumber: a.tenantPhone,
        concept: "Renta nov 2026 Depto 3",
        expiration: 600,
        numRef: a.charge.numRef,
        bankAccountId: a.peyBankAccountId,
        metadata: { chargeId: a.charge._id, attemptId, env: "dev" },
      },
    });
  });

  test("Pey 503 fails the attempt with SERVICE_UNAVAILABLE and nothing is retried", async () => {
    const t = setup();
    const a = await liveSetup(t);
    const calls = stubPey({
      "GET /bank-account/": () => jsonResponse(200, { id: a.peyBankAccountId, codiStatus: "ACTIVE" }),
      "POST /codi/qr": () => jsonResponse(503, { error: { type: "MAINTENANCE", message: "down", requestId: "req_1" } }),
    });
    const { attemptId } = await t.mutation(api.payments.cobrarAhora, {
      sessionToken: a.landlord.token,
      chargeId: a.charge._id,
      kind: "qr",
    });
    await runNow(t);
    await runNow(t);
    expect(await attemptRow(t, attemptId)).toMatchObject({
      status: "failed",
      failureCode: "SERVICE_UNAVAILABLE",
      peyRequestId: "req_1",
    });
    expect(calls.filter((c) => c.key === "POST /codi/qr")).toHaveLength(1);
    expect(calls[1].body).toMatchObject({ expiration: 600, concept: "Renta nov 2026 Depto 3" });
  });
});

describe("auth.me", () => {
  test("fakePey tells the app whether to show Simular pago", async () => {
    const t = setup();
    const user = await signUp(t);
    expect((await t.query(api.auth.me, { sessionToken: user.token })).fakePey).toBe(true);
    testEnv.PEY_MODE = "live";
    expect((await t.query(api.auth.me, { sessionToken: user.token })).fakePey).toBe(false);
  });
});
