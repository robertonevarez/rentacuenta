import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import { chargeForLease, landlordWithLease, setup, signUp, type TestConvex } from "./test.helpers";

const NOW = Date.UTC(2026, 10, 17, 18, 0, 0);

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(NOW);
});
afterEach(() => {
  vi.useRealTimers();
});

async function withTenant(t: TestConvex) {
  const a = await landlordWithLease(t);
  const tenant = await signUp(t, { phone: a.tenantPhone, name: "Ana López" });
  return { ...a, tenant, charge: await chargeForLease(t, a.leaseId) };
}

const chargeRow = (t: TestConvex, id: Id<"charges">) => t.run((ctx) => ctx.db.get(id));

describe("declared.declare", () => {
  test("marks the charge Pagado · sin CoDi everywhere and keeps the declaration", async () => {
    const t = setup();
    const a = await withTenant(t);
    const tok = { sessionToken: a.landlord.token };
    const { declaredPaymentId } = await t.mutation(api.declared.declare, {
      ...tok,
      chargeId: a.charge._id,
      paidDate: "2026-11-16",
      method: "efectivo",
      note: "  En mano ",
    });
    expect(await t.run((ctx) => ctx.db.get(a.charge._id))).toMatchObject({
      status: "paid",
      paidVia: "declared",
      paidDate: "2026-11-16",
      daysLate: 1,
    });
    expect(await t.run((ctx) => ctx.db.get(declaredPaymentId))).toMatchObject({
      chargeId: a.charge._id,
      leaseId: a.leaseId,
      landlordId: a.landlord.userId,
      amountCentavos: 1,
      method: "efectivo",
      note: "En mano",
    });
    const { rows } = await t.query(api.charges.listForLandlord, tok);
    expect(rows[0]).toMatchObject({ badge: "Pagado · sin CoDi", paidVia: "declared" });
    const rentals = await t.query(api.charges.listForTenant, { sessionToken: a.tenant.token });
    expect(rentals[0].charges[0]).toMatchObject({ badge: "Pagado · sin CoDi", paidVia: "declared" });
    const detail = await t.query(api.charges.getForLandlord, { ...tok, chargeId: a.charge._id });
    expect(detail.declared).toMatchObject({ paidDate: "2026-11-16", method: "efectivo", note: "En mano" });
    const receipt = await t.query(api.receipts.get, { sessionToken: a.tenant.token, chargeId: a.charge._id });
    expect(receipt).toMatchObject({ paidVia: "declared", paidDate: "2026-11-16" });
    expect(receipt.paidAt).toBeUndefined();
  });

  test("refusals: dates, notes, CoDi-paid, open requests and other people", async () => {
    const t = setup();
    const a = await withTenant(t);
    const args = { sessionToken: a.landlord.token, chargeId: a.charge._id, paidDate: "2026-11-17", method: "otro" as const };
    for (const paidDate of ["2026-11-18", "17/11/2026", "2026-02-30"]) {
      await expect(t.mutation(api.declared.declare, { ...args, paidDate })).rejects.toThrow("DATOS_INVALIDOS");
    }
    await expect(t.mutation(api.declared.declare, { ...args, note: "x".repeat(201) })).rejects.toThrow("DATOS_INVALIDOS");
    const other = await signUp(t);
    await expect(t.mutation(api.declared.declare, { ...args, sessionToken: other.token })).rejects.toThrow("NO_ENCONTRADO");
    await expect(t.mutation(api.declared.declare, { ...args, sessionToken: a.tenant.token })).rejects.toThrow(
      "NO_ENCONTRADO",
    );

    await t.mutation(api.payments.cobrarAhora, { sessionToken: a.landlord.token, chargeId: a.charge._id, kind: "push" });
    await expect(t.mutation(api.declared.declare, args)).rejects.toThrow("SOLICITUD_PENDIENTE");

    await t.run((ctx) => ctx.db.patch(a.charge._id, { status: "paid", paidVia: "codi", paidDate: "2026-11-15" }));
    await expect(t.mutation(api.declared.declare, args)).rejects.toThrow("YA_PAGADO");
    expect(await t.run((ctx) => ctx.db.query("declared_payments").collect())).toHaveLength(0);
  });

  test("a declared charge can't be charged through CoDi", async () => {
    const t = setup();
    const a = await withTenant(t);
    await t.mutation(api.declared.declare, {
      sessionToken: a.landlord.token,
      chargeId: a.charge._id,
      paidDate: "2026-11-17",
      method: "transferencia",
    });
    await expect(
      t.mutation(api.payments.pagarPush, { sessionToken: a.tenant.token, chargeId: a.charge._id }),
    ).rejects.toThrow("YA_PAGADO");
    await expect(
      t.mutation(api.declared.declare, {
        sessionToken: a.landlord.token,
        chargeId: a.charge._id,
        paidDate: "2026-11-17",
        method: "otro",
      }),
    ).rejects.toThrow("YA_PAGADO");
  });
});

describe("declared.undo", () => {
  async function declared(t: TestConvex) {
    const a = await withTenant(t);
    await t.mutation(api.declared.declare, {
      sessionToken: a.landlord.token,
      chargeId: a.charge._id,
      paidDate: "2026-11-15",
      method: "efectivo",
    });
    return a;
  }

  test("inside grace the charge goes back to scheduled, and can be declared again", async () => {
    const t = setup();
    const a = await declared(t);
    const tok = { sessionToken: a.landlord.token, chargeId: a.charge._id };
    expect(await t.mutation(api.declared.undo, tok)).toEqual({ status: "scheduled" });
    const charge = await chargeRow(t, a.charge._id);
    expect(charge).toMatchObject({ status: "scheduled" });
    expect(charge).not.toHaveProperty("paidVia");
    expect(charge).not.toHaveProperty("paidDate");
    expect(charge).not.toHaveProperty("daysLate");
    const rows = await t.run((ctx) => ctx.db.query("declared_payments").collect());
    expect(rows[0].undoneAt).toBeDefined();
    expect((await t.query(api.charges.getForLandlord, { sessionToken: a.landlord.token, chargeId: a.charge._id })).declared).toBeNull();
    await expect(t.mutation(api.declared.undo, tok)).rejects.toThrow("NO_DECLARADO");
    await t.mutation(api.declared.declare, { ...tok, paidDate: "2026-11-16", method: "otro" });
    expect(await chargeRow(t, a.charge._id)).toMatchObject({ status: "paid", paidDate: "2026-11-16" });
  });

  test("after grace it is late; with an expired request it is expired", async () => {
    const t = setup();
    const a = await declared(t);
    await t.mutation(internal.appState.setToday, { date: "2026-11-19" });
    expect(await t.mutation(api.declared.undo, { sessionToken: a.landlord.token, chargeId: a.charge._id })).toEqual({
      status: "late",
    });

    const b = await withTenant(t);
    await t.mutation(internal.appState.setToday, { date: "2026-11-17" });
    const { attemptId } = await t.mutation(api.payments.cobrarAhora, {
      sessionToken: b.landlord.token,
      chargeId: b.charge._id,
      kind: "qr",
    });
    await t.run((ctx) => ctx.db.patch(attemptId, { status: "expired" }));
    await t.mutation(api.declared.declare, {
      sessionToken: b.landlord.token,
      chargeId: b.charge._id,
      paidDate: "2026-11-17",
      method: "efectivo",
    });
    expect(await t.mutation(api.declared.undo, { sessionToken: b.landlord.token, chargeId: b.charge._id })).toEqual({
      status: "expired",
    });
  });

  test("only the landlord, and only a declared charge", async () => {
    const t = setup();
    const a = await declared(t);
    await expect(t.mutation(api.declared.undo, { sessionToken: a.tenant.token, chargeId: a.charge._id })).rejects.toThrow(
      "NO_ENCONTRADO",
    );
    await t.run((ctx) => ctx.db.patch(a.charge._id, { paidVia: "codi" }));
    await expect(
      t.mutation(api.declared.undo, { sessionToken: a.landlord.token, chargeId: a.charge._id }),
    ).rejects.toThrow("NO_DECLARADO");
  });
});
