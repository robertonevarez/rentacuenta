import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import { SHARE_CONSENT_TEXT_VERSION } from "./shareLinks";
import { testEnv } from "./test.env";
import { chargeForLease, landlordWithLease, setup, signUp, type TestConvex } from "./test.helpers";

const NOW = Date.UTC(2026, 10, 17, 18, 0, 0);
const DAY = 86_400_000;

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(NOW);
});
afterEach(() => {
  vi.useRealTimers();
  delete testEnv.PUBLIC_WEB_URL;
});

/** A tenant with an account whose November charge was paid through CoDi on the due date. */
async function tenantWithHistory(t: TestConvex) {
  const a = await landlordWithLease(t);
  const tenant = await signUp(t, { phone: a.tenantPhone, name: "Ana López" });
  const charge = await chargeForLease(t, a.leaseId);
  await t.run((ctx) => ctx.db.patch(charge._id, { status: "paid", paidVia: "codi", paidDate: "2026-11-15", daysLate: 0 }));
  return { ...a, tenant, charge };
}

describe("share links", () => {
  test("consent is required every time, and an empty history can't be shared", async () => {
    const t = setup();
    const a = await landlordWithLease(t);
    const tenant = await signUp(t, { phone: a.tenantPhone });
    await expect(t.mutation(api.shareLinks.create, { sessionToken: tenant.token, consent: false })).rejects.toThrow(
      "CONSENTIMIENTO_REQUERIDO",
    );
    // The November charge is still inside grace, so nothing counts yet.
    await expect(t.mutation(api.shareLinks.create, { sessionToken: tenant.token, consent: true })).rejects.toThrow(
      "SIN_HISTORIAL",
    );
    const stranger = await signUp(t);
    await expect(t.mutation(api.shareLinks.create, { sessionToken: stranger.token, consent: true })).rejects.toThrow(
      "SIN_HISTORIAL",
    );
    expect(await t.run((ctx) => ctx.db.query("share_links").collect())).toHaveLength(0);
  });

  test("create, list, view and revoke", async () => {
    const t = setup();
    const a = await tenantWithHistory(t);
    const tok = { sessionToken: a.tenant.token };
    const created = await t.mutation(api.shareLinks.create, { ...tok, consent: true, label: "  Banco X " });
    expect(created.token).toMatch(/^[A-Za-z0-9_-]{22}$/);
    expect(created.url).toBe(`https://rentacuenta.com/r/${created.token}`);
    const row = await t.run((ctx) => ctx.db.get(created.shareLinkId));
    expect(created.expiresAt).toBe(row!.createdAt + 30 * DAY);
    expect(row!.createdAt - NOW).toBeLessThan(1_000);
    expect(row).toMatchObject({
      tenantUserId: a.tenant.userId,
      label: "Banco X",
      consentAt: row!.createdAt,
      consentTextVersion: SHARE_CONSENT_TEXT_VERSION,
      viewCount: 0,
    });
    expect(await t.query(api.shareLinks.consent, {})).toMatchObject({ version: SHARE_CONSENT_TEXT_VERSION });

    const report = await t.query(api.reports.byToken, { token: created.token });
    expect(report).toMatchObject({ status: "ok", tenantName: "Ana López", monthsCounted: 1, verifiedNote: "Verificado con CoDi" });
    expect(await t.mutation(api.reports.recordView, { token: created.token })).toBeNull();
    await t.mutation(api.reports.recordView, { token: created.token });
    const [listed] = await t.query(api.shareLinks.listMine, tok);
    expect(listed).toMatchObject({ _id: created.shareLinkId, status: "active", viewCount: 2, label: "Banco X" });
    expect(listed.lastViewedAt! - NOW).toBeLessThan(1_000);

    const other = await signUp(t);
    await expect(
      t.mutation(api.shareLinks.revoke, { sessionToken: other.token, shareLinkId: created.shareLinkId }),
    ).rejects.toThrow("NO_ENCONTRADO");
    await t.mutation(api.shareLinks.revoke, { ...tok, shareLinkId: created.shareLinkId });
    await t.mutation(api.shareLinks.revoke, { ...tok, shareLinkId: created.shareLinkId });
    expect(await t.query(api.reports.byToken, { token: created.token })).toEqual({ status: "unavailable" });
    await t.mutation(api.reports.recordView, { token: created.token });
    expect((await t.query(api.shareLinks.listMine, tok))[0]).toMatchObject({ status: "revoked", viewCount: 2 });
  });

  test("a link expires 30 days after creation, computed when read", async () => {
    const t = setup();
    const a = await tenantWithHistory(t);
    const { token, expiresAt } = await t.mutation(api.shareLinks.create, { sessionToken: a.tenant.token, consent: true });
    vi.setSystemTime(expiresAt - 1_000);
    expect((await t.query(api.reports.byToken, { token })).status).toBe("ok");
    vi.setSystemTime(expiresAt);
    expect(await t.query(api.reports.byToken, { token })).toEqual({ status: "unavailable" });
    expect((await t.query(api.shareLinks.listMine, { sessionToken: a.tenant.token }))[0].status).toBe("expired");
  });

  test("PUBLIC_WEB_URL sets the base of the URLs", async () => {
    const t = setup();
    testEnv.PUBLIC_WEB_URL = "http://localhost:3100/";
    const a = await tenantWithHistory(t);
    const { url, token } = await t.mutation(api.shareLinks.create, { sessionToken: a.tenant.token, consent: true });
    expect(url).toBe(`http://localhost:3100/r/${token}`);
  });
});

describe("reports.sample", () => {
  test("Ana after the demo payment: 13 months, 83.0 Excelente, without reading the database", async () => {
    const t = setup();
    const sample = await t.query(api.reports.sample, {});
    expect(sample).toMatchObject({
      status: "ok",
      tenantName: "Ana López",
      score: 83,
      tier: "Excelente",
      monthsCounted: 13,
      onTimeMonths: 12,
      streakMonths: 12,
      totalDaysLate: 4,
      verifiedNote: "Verificado con CoDi",
      generatedAt: NOW,
      generatedDate: "2026-11-17",
    });
    expect(sample.months[0]).toMatchObject({ period: "2026-11", periodLabel: "noviembre 2026", paidDate: "2026-11-01" });
    expect(sample.months.at(-1)).toMatchObject({ period: "2025-11", daysLate: 4, onTime: false });
    expect(sample.components.map((c) => c.points)).toEqual([36.9, 16.3, 20, 9.8]);
  });
});

describe("tenant links", () => {
  test("getForLease gives the URL; regenerate revokes it and the old token stops working", async () => {
    const t = setup();
    const a = await landlordWithLease(t);
    const tok = { sessionToken: a.landlord.token };
    const first = (await t.query(api.tenantLinks.getForLease, { ...tok, leaseId: a.leaseId }))!;
    expect(first.url).toBe(`https://rentacuenta.com/t/${first.token}`);
    expect((await t.query(api.tenantPage.get, { token: first.token })).status).toBe("ok");
    const second = await t.mutation(api.tenantLinks.regenerate, { ...tok, leaseId: a.leaseId });
    expect(second.token).not.toBe(first.token);
    expect(await t.query(api.tenantPage.get, { token: first.token })).toEqual({ status: "unavailable" });
    expect((await t.query(api.tenantPage.get, { token: second.token })).status).toBe("ok");
    const rows = await t.run((ctx) => ctx.db.query("tenant_links").collect());
    expect(rows.filter((r) => r.revokedAt === undefined)).toHaveLength(1);
  });

  test("ending the lease revokes the link; a new one lets the tenant pay what the lease covered", async () => {
    const t = setup();
    const a = await landlordWithLease(t);
    const tok = { sessionToken: a.landlord.token };
    const old = (await t.query(api.tenantLinks.getForLease, { ...tok, leaseId: a.leaseId }))!;
    await t.mutation(api.leases.end, { ...tok, leaseId: a.leaseId });
    expect(await t.query(api.tenantPage.get, { token: old.token })).toEqual({ status: "unavailable" });
    expect(await t.query(api.tenantLinks.getForLease, { ...tok, leaseId: a.leaseId })).toBeNull();
    const fresh = await t.mutation(api.tenantLinks.regenerate, { ...tok, leaseId: a.leaseId });
    const page = await t.query(api.tenantPage.get, { token: fresh.token });
    expect(page).toMatchObject({ status: "ok", leaseStatus: "ended", currentCharge: { period: "2026-11", payable: true } });
    const charge = await chargeForLease(t, a.leaseId);
    const { attemptId } = await t.mutation(api.tenantPage.pagarQr, { token: fresh.token, chargeId: charge._id as Id<"charges"> });
    expect(attemptId).toBeTruthy();
  });
});
