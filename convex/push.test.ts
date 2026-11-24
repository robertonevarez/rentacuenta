import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import type { MutationCtx } from "./_generated/server";
import { apnsPayload, deliverNotification, isDeadToken, type ApnsSender } from "./lib/apns";
import { notifyPaymentReceived, pesosShort } from "./lib/notifications";
import { paymentPayload } from "./pey/fake";
import { testEnv } from "./test.env";
import { chargeForLease, landlordWithLease, postWebhook, setup, signUp, type TestConvex } from "./test.helpers";

const at = (iso: string) => Date.parse(iso);
const TOKEN_A = "a".repeat(64);
const TOKEN_B = "b".repeat(64);
const TOKEN_C = "c".repeat(64);

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(at("2026-11-12T18:00:00Z"));
});
afterEach(() => {
  vi.useRealTimers();
  testEnv.APP_ENV = "dev";
});

/** Roberto collects Ana López's $8,500 rent; both have a device registered unless told otherwise. */
async function world(t: TestConvex, opts: { dueDay?: number; tenantToken?: string | null; landlordToken?: string | null } = {}) {
  const a = await landlordWithLease(t, { rentCentavos: 850_000, dueDay: opts.dueDay ?? 15 });
  const tenant = await signUp(t, { phone: a.tenantPhone, name: "Ana López" });
  const landlordToken = opts.landlordToken === undefined ? TOKEN_A : opts.landlordToken;
  const tenantToken = opts.tenantToken === undefined ? TOKEN_B : opts.tenantToken;
  if (landlordToken) {
    await t.mutation(api.push.register, { sessionToken: a.landlord.token, token: landlordToken, environment: "development" });
  }
  if (tenantToken) {
    await t.mutation(api.push.register, { sessionToken: tenant.token, token: tenantToken, environment: "development" });
  }
  return { ...a, tenant, charge: await chargeForLease(t, a.leaseId) };
}

async function notifications(t: TestConvex) {
  return await t.run((ctx) => ctx.db.query("notifications").collect());
}

async function tokens(t: TestConvex) {
  return await t.run((ctx) => ctx.db.query("push_tokens").collect());
}

async function deliverAll(t: TestConvex) {
  await t.finishAllScheduledFunctions(vi.runAllTimers);
}

function paid(numRef: string, amountCentavos: number) {
  return paymentPayload({ kind: "push", amountCentavos, numRef, concept: "Renta", datePaidMs: Date.now(), externalMetadata: {} });
}

type LooseCall = (ref: unknown, args: unknown) => Promise<unknown>;

function adapter(t: TestConvex) {
  const query = t.query as unknown as LooseCall;
  const mutation = t.mutation as unknown as LooseCall;
  return {
    runQuery: ((ref: unknown, args: unknown) => query(ref, args)) as never,
    runMutation: ((ref: unknown, args: unknown) => mutation(ref, args)) as never,
  };
}

describe("device tokens", () => {
  test("register upserts, moves a reused token to the new person and unregister only removes your own", async () => {
    const t = setup();
    const ana = await signUp(t, { name: "Ana" });
    const luis = await signUp(t, { name: "Luis" });
    await t.mutation(api.push.register, { sessionToken: ana.token, token: TOKEN_A.toUpperCase(), environment: "development" });
    await t.mutation(api.push.register, { sessionToken: ana.token, token: TOKEN_A, environment: "production" });
    let rows = await tokens(t);
    expect(rows.map((r) => [r.userId, r.token, r.environment])).toEqual([[ana.userId, TOKEN_A, "production"]]);

    await t.mutation(api.push.register, { sessionToken: luis.token, token: TOKEN_A, environment: "development" });
    rows = await tokens(t);
    expect(rows.map((r) => [r.userId, r.environment])).toEqual([[luis.userId, "development"]]);

    await t.mutation(api.push.unregister, { sessionToken: ana.token, token: TOKEN_A });
    expect(await tokens(t)).toHaveLength(1);
    await t.mutation(api.push.unregister, { sessionToken: luis.token, token: TOKEN_A });
    expect(await tokens(t)).toHaveLength(0);
  });

  test("refuses malformed tokens and missing sessions", async () => {
    const t = setup();
    const ana = await signUp(t);
    await expect(
      t.mutation(api.push.register, { sessionToken: ana.token, token: "not-a-token", environment: "development" }),
    ).rejects.toThrow("DATOS_INVALIDOS");
    await expect(
      t.mutation(api.push.register, { sessionToken: "nope", token: TOKEN_A, environment: "development" }),
    ).rejects.toThrow("NO_AUTORIZADO");
  });
});

describe("Pago recibido", () => {
  test("a CoDi payment tells the landlord once, with the tenant's name, amount and month", async () => {
    const t = setup();
    const w = await world(t);
    const first = await postWebhook(t, paid(w.charge.numRef, 850_000));
    expect(await first.json()).toEqual({ outcome: "matched" });
    await postWebhook(t, paid(w.charge.numRef, 850_000));
    let rows = await notifications(t);
    expect(rows.map((n) => [n.kind, n.userId, n.role, n.chargeId, n.title, n.body, n.status])).toEqual([
      ["payment_received", w.landlord.userId, "landlord", w.charge._id, "Pago recibido", "Ana López pagó $8,500 de la renta de noviembre.", "queued"],
    ]);
    await deliverAll(t);
    rows = await notifications(t);
    expect(rows[0]).toMatchObject({ status: "fake", tokenCount: 1 });
  });

  test("each charge notifies each person at most once", async () => {
    const t = setup();
    const w = await world(t);
    await t.run(async (ctx) => {
      const charge = (await ctx.db.get(w.charge._id))!;
      expect(await notifyPaymentReceived(ctx as unknown as MutationCtx, charge)).not.toBeNull();
      expect(await notifyPaymentReceived(ctx as unknown as MutationCtx, charge)).toBeNull();
    });
    expect(await notifications(t)).toHaveLength(1);
  });

  test("an extra reads by its name", async () => {
    const t = setup();
    const w = await world(t, { tenantToken: null });
    const chargeId = await t.mutation(api.charges.createExtra, {
      sessionToken: w.landlord.token,
      leaseId: w.leaseId,
      category: "water",
      amountCentavos: 35_000,
      dueDate: "2026-11-20",
    });
    const extra = (await t.run((ctx) => ctx.db.get(chargeId)))!;
    await postWebhook(t, paid(extra.numRef, 35_000));
    expect((await notifications(t)).map((n) => n.body)).toEqual(["Ana López pagó $350 de Agua."]);
  });

  test("marking a charge paid without CoDi sends nothing", async () => {
    const t = setup();
    const w = await world(t);
    await t.mutation(api.declared.declare, {
      sessionToken: w.landlord.token,
      chargeId: w.charge._id,
      paidDate: "2026-11-12",
      method: "efectivo",
    });
    await deliverAll(t);
    expect(await notifications(t)).toEqual([]);
  });

  test("nobody without a device is recorded", async () => {
    const t = setup();
    const w = await world(t, { landlordToken: null });
    await postWebhook(t, paid(w.charge.numRef, 850_000));
    expect(await notifications(t)).toEqual([]);
  });
});

describe("Renta por vencer", () => {
  test("the tenant hears the day before at 09:00, once, for rent and extras", async () => {
    vi.setSystemTime(at("2026-11-14T15:00:00Z"));
    const t = setup();
    const w = await world(t, { dueDay: 15 });
    await t.mutation(api.charges.createExtra, {
      sessionToken: w.landlord.token,
      leaseId: w.leaseId,
      category: "water",
      amountCentavos: 35_000,
      dueDate: "2026-11-15",
    });
    const first = await t.mutation(internal.jobs.dueTomorrowReminders, {});
    expect(first).toMatchObject({ today: "2026-11-14", candidates: 2, queued: 2 });
    expect((await t.mutation(internal.jobs.dueTomorrowReminders, {})).queued).toBe(0);
    const due = (await notifications(t)).filter((n) => n.kind === "due_tomorrow");
    expect(due.map((n) => [n.userId, n.role, n.title, n.body]).sort()).toEqual(
      [
        [w.tenant.userId, "tenant", "Cobro por vencer", "Tu cobro de Agua de $350 vence mañana."],
        [w.tenant.userId, "tenant", "Renta por vencer", "Tu renta de $8,500 vence mañana."],
      ].sort(),
    );
    await deliverAll(t);
    expect((await notifications(t)).every((n) => n.status === "fake")).toBe(true);
  });

  test("paid charges and ended leases are skipped", async () => {
    vi.setSystemTime(at("2026-11-14T15:00:00Z"));
    const t = setup();
    const paidOne = await world(t, { dueDay: 15 });
    await t.run((ctx) => ctx.db.patch(paidOne.charge._id, { status: "paid" }));
    const ended = await world(t, { dueDay: 15, landlordToken: TOKEN_C, tenantToken: "d".repeat(64) });
    await t.run((ctx) => ctx.db.patch(ended.leaseId, { status: "ended", endDate: "2026-11-13" }));
    expect(await t.mutation(internal.jobs.dueTomorrowReminders, {})).toMatchObject({ candidates: 2, queued: 0 });
  });
});

describe("Renta atrasada", () => {
  test("the day it turns late, tenant and landlord each hear once, delivered at 09:00", async () => {
    const t = setup();
    const w = await world(t, { dueDay: 10 });
    vi.setSystemTime(at("2026-11-14T06:01:00Z"));
    expect((await t.mutation(internal.jobs.midnight, {})).markedLate).toBe(1);
    await t.mutation(internal.jobs.midnight, {});
    const rows = await notifications(t);
    expect(rows.map((n) => [n.userId, n.role, n.title, n.body]).sort()).toEqual(
      [
        [w.tenant.userId, "tenant", "Renta atrasada", "Tu renta de noviembre está atrasada. Puedes pagarla con CoDi desde la app."],
        [w.landlord.userId, "landlord", "Renta atrasada", "La renta de noviembre de Ana López está atrasada."],
      ].sort(),
    );
    expect(rows.every((n) => n.deliverAt === at("2026-11-14T15:00:00Z") && n.status === "queued")).toBe(true);
    await deliverAll(t);
    expect((await notifications(t)).map((n) => n.status)).toEqual(["fake", "fake"]);
  });

  test("a charge paid before 09:00 is not announced as late", async () => {
    const t = setup();
    const w = await world(t, { dueDay: 10 });
    vi.setSystemTime(at("2026-11-14T06:01:00Z"));
    await t.mutation(internal.jobs.midnight, {});
    await t.run((ctx) => ctx.db.patch(w.charge._id, { status: "paid", paidVia: "declared" }));
    await deliverAll(t);
    expect((await notifications(t)).map((n) => [n.status, n.detail])).toEqual([
      ["skipped", "already_paid"],
      ["skipped", "already_paid"],
    ]);
  });

  test("an ended lease is never marked late, so nobody hears about it", async () => {
    const t = setup();
    const w = await world(t, { dueDay: 10 });
    await t.run((ctx) => ctx.db.patch(w.leaseId, { status: "ended" }));
    vi.setSystemTime(at("2026-11-14T06:01:00Z"));
    await t.mutation(internal.jobs.midnight, {});
    expect(await notifications(t)).toEqual([]);
  });
});

describe("Nuevo cobro", () => {
  test("the tenant hears who added what and for how much", async () => {
    const t = setup();
    const w = await world(t);
    const chargeId = await t.mutation(api.charges.createExtra, {
      sessionToken: w.landlord.token,
      leaseId: w.leaseId,
      category: "water",
      amountCentavos: 35_000,
      dueDate: "2026-11-20",
    });
    expect((await notifications(t)).map((n) => [n.kind, n.userId, n.chargeId, n.title, n.body])).toEqual([
      ["new_charge", w.tenant.userId, chargeId, "Nuevo cobro", "Roberto te agregó un cobro de Agua por $350."],
    ]);
  });

  test("a deleted extra is not delivered", async () => {
    const t = setup();
    const w = await world(t);
    const chargeId = await t.mutation(api.charges.createExtra, {
      sessionToken: w.landlord.token,
      leaseId: w.leaseId,
      category: "gas",
      amountCentavos: 35_000,
      dueDate: "2026-11-20",
    });
    await t.mutation(api.charges.deleteExtra, { sessionToken: w.landlord.token, chargeId });
    await deliverAll(t);
    expect((await notifications(t)).map((n) => [n.status, n.detail])).toEqual([["skipped", "charge_gone"]]);
  });
});

describe("delivery", () => {
  async function queued(t: TestConvex): Promise<Id<"notifications">> {
    const ana = await signUp(t, { name: "Ana" });
    await t.run(async (ctx) => {
      for (const [token, environment] of [
        [TOKEN_A, "development"],
        [TOKEN_B, "development"],
        [TOKEN_C, "development"],
        ["d".repeat(64), "production"],
      ] as const) {
        await ctx.db.insert("push_tokens", { userId: ana.userId, token, environment, createdAt: 0, updatedAt: 0 });
      }
    });
    return await t.run((ctx) =>
      ctx.db.insert("notifications", {
        kind: "test",
        userId: ana.userId,
        title: "Hola",
        body: "Prueba",
        status: "queued",
        createdAt: Date.now(),
      }),
    );
  }

  test("sends to the environment's tokens and forgets the ones APNs reports dead", async () => {
    const t = setup();
    const notificationId = await queued(t);
    const seen: string[][] = [];
    const sender: ApnsSender = async (list, payload) => {
      seen.push(list);
      expect(JSON.parse(payload)).toEqual({ aps: { alert: { title: "Hola", body: "Prueba" }, sound: "default" }, kind: "test" });
      return [
        { token: TOKEN_A, status: 410, reason: "Unregistered" },
        { token: TOKEN_B, status: 400, reason: "BadDeviceToken" },
        { token: TOKEN_C, status: 200 },
      ];
    };
    expect(await deliverNotification(adapter(t), notificationId, sender, "development")).toBe("sent");
    expect(seen).toEqual([[TOKEN_A, TOKEN_B, TOKEN_C]]);
    expect((await tokens(t)).map((r) => r.token).sort()).toEqual([TOKEN_C, "d".repeat(64)]);
    const row = (await t.run((ctx) => ctx.db.get(notificationId)))!;
    expect(row).toMatchObject({ status: "sent", tokenCount: 3, sentCount: 1 });
    // Delivered once: a second run finds nothing queued.
    expect(await deliverNotification(adapter(t), notificationId, sender, "development")).toBe("missing");
  });

  test("a failed send keeps the tokens APNs did not reject for good", async () => {
    const t = setup();
    const notificationId = await queued(t);
    const sender: ApnsSender = async (list) => list.map((token) => ({ token, status: 429, reason: "TooManyRequests" }));
    expect(await deliverNotification(adapter(t), notificationId, sender, "development")).toBe("failed");
    expect(await tokens(t)).toHaveLength(4);
    expect((await t.run((ctx) => ctx.db.get(notificationId)))!.detail).toContain("429 TooManyRequests");
  });

  test("without APNs settings the action records a fake delivery", async () => {
    const t = setup();
    const notificationId = await queued(t);
    expect(await t.action(internal.push.deliver, { notificationId })).toBe("fake");
    expect((await t.run((ctx) => ctx.db.get(notificationId)))!).toMatchObject({ status: "fake", tokenCount: 3 });
  });

  test("dead-token rules and payload shape", () => {
    expect(isDeadToken({ token: "x", status: 410 })).toBe(true);
    expect(isDeadToken({ token: "x", status: 400, reason: "Unregistered" })).toBe(true);
    expect(isDeadToken({ token: "x", status: 400, reason: "BadDeviceToken" })).toBe(true);
    expect(isDeadToken({ token: "x", status: 400, reason: "BadTopic" })).toBe(false);
    expect(isDeadToken({ token: "x", status: 500 })).toBe(false);
    expect(JSON.parse(apnsPayload({ title: "T", body: "B", kind: "late", chargeId: "c1", role: "tenant" }))).toEqual({
      aps: { alert: { title: "T", body: "B" }, sound: "default" },
      kind: "late",
      chargeId: "c1",
      role: "tenant",
    });
    expect([pesosShort(850_000), pesosShort(35_050), pesosShort(1), pesosShort(123_456_700)]).toEqual([
      "$8,500",
      "$350.50",
      "$0.01",
      "$1,234,567",
    ]);
  });
});

describe("sendTest", () => {
  test("queues a test push on dev and is refused on prod", async () => {
    const t = setup();
    const ana = await signUp(t, { name: "Ana" });
    expect(await t.mutation(internal.push.sendTest, { phone: ana.phone })).toEqual({ notificationId: null, reason: "no_tokens" });
    await t.mutation(api.push.register, { sessionToken: ana.token, token: TOKEN_A, environment: "development" });
    const result = await t.mutation(internal.push.sendTest, { userId: ana.userId });
    expect(result.notificationId).not.toBeNull();
    await deliverAll(t);
    const recent = await t.query(internal.push.recent, { userId: ana.userId });
    expect(recent.devices).toEqual([{ environment: "development", updatedAt: expect.any(Number), tokenEnd: "aaaaaa" }]);
    expect(recent.notifications[0]).toMatchObject({ kind: "test", status: "fake", title: "Avisos activados" });
    testEnv.APP_ENV = "prod";
    await expect(t.mutation(internal.push.sendTest, { userId: ana.userId })).rejects.toThrow("dev deployment");
  });
});
