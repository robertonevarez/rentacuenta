/// <reference types="vite/client" />
import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import { DEMO_BANK_ACCOUNT, DEMO_LANDLORD, DEMO_PHONES, DEMO_TENANTS } from "./demo";
import { setup, signIn, signUp, type TestConvex } from "./test.helpers";

/** docs/architecture.md section 6, "Privacy rules": each rule has a test here. */

const D = "2026-11-15";

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(Date.UTC(2026, 10, 15, 18, 0, 0));
});
afterEach(() => {
  vi.useRealTimers();
});

const sources = import.meta.glob(["./*.ts", "./lib/*.ts", "./pey/*.ts", "!./**/*.test.ts", "!./test.*.ts"], {
  query: "?raw",
  import: "default",
  eager: true,
}) as Record<string, string>;

function resolveImport(from: string, spec: string): string | null {
  if (!spec.startsWith(".")) return null;
  const parts = from.split("/").slice(0, -1);
  for (const piece of spec.split("/")) {
    if (piece === "..") parts.pop();
    else if (piece !== ".") parts.push(piece);
  }
  const path = parts.join("/") + ".ts";
  return path in sources ? path : null;
}

/** Every module `entry` loads, directly or through others. */
function transitiveImports(entry: string): Set<string> {
  const seen = new Set<string>();
  const stack = [entry];
  while (stack.length) {
    const file = stack.pop()!;
    for (const match of sources[file].matchAll(/from\s+"([^"]+)"/g)) {
      const target = resolveImport(file, match[1]);
      if (target && !seen.has(target)) {
        seen.add(target);
        stack.push(target);
      }
    }
  }
  return seen;
}

const SCORE_MODULES = ["./lib/score.ts", "./lib/tenantScore.ts"];
const LANDLORD_AND_WEB_T_MODULES = [
  "./charges.ts",
  "./leases.ts",
  "./tenants.ts",
  "./units.ts",
  "./bankAccounts.ts",
  "./tenantLinks.ts",
  "./declared.ts",
  "./payments.ts",
  "./attempts.ts",
  "./receipts.ts",
  "./invites.ts",
  "./auth.ts",
  "./tenantPage.ts",
];

async function seeded(t: TestConvex) {
  await t.mutation(internal.demo.seed, { demoDate: D });
  return {
    carlos: await signIn(t, DEMO_LANDLORD.phone),
    ana: await signIn(t, DEMO_TENANTS.ana.phone),
  };
}

async function anaShareToken(t: TestConvex) {
  return (await t.query(internal.demo.links, {}))!.shareToken!;
}

describe("the score stays out of landlord and /t code", () => {
  test("no landlord query and no /t query imports lib/score, even indirectly", () => {
    for (const file of LANDLORD_AND_WEB_T_MODULES) {
      expect(sources[file], file).toBeDefined();
      const reached = transitiveImports(file);
      for (const scoreModule of SCORE_MODULES) expect(reached.has(scoreModule), `${file} -> ${scoreModule}`).toBe(false);
    }
  });

  test("only score, reports and shareLinks import the score modules directly", () => {
    const importers = Object.keys(sources).filter((file) =>
      [...sources[file].matchAll(/from\s+"([^"]+)"/g)].some((m) => {
        const target = resolveImport(file, m[1]);
        return target !== null && SCORE_MODULES.includes(target);
      }),
    );
    expect(importers.sort()).toEqual(["./lib/tenantScore.ts", "./reports.ts", "./score.ts", "./shareLinks.ts"]);
  });

  test("landlord projections carry no score field", async () => {
    const t = setup();
    const { carlos } = await seeded(t);
    const tok = { sessionToken: carlos };
    const cobros = await t.query(api.charges.listForLandlord, tok);
    const leases = await t.query(api.leases.list, tok);
    const outputs = [
      cobros,
      leases,
      await t.query(api.tenants.list, tok),
      await t.query(api.charges.listForLease, { ...tok, leaseId: leases[0]._id }),
      await t.query(api.charges.getForLandlord, { ...tok, chargeId: cobros.rows[0]._id }),
      await t.query(api.auth.me, tok),
    ];
    for (const output of outputs) expect(JSON.stringify(output)).not.toMatch(/score|tier|puntaje|Excelente|Bueno/i);
  });
});

describe("tenant web page", () => {
  test("never returns the score, phones, the CLABE, the address or the landlord's full name", async () => {
    const t = setup();
    await seeded(t);
    const { tenantToken } = (await t.query(internal.demo.links, {}))!;
    const page = await t.query(api.tenantPage.get, { token: tenantToken! });
    expect(page.status).toBe("ok");
    const json = JSON.stringify(page);
    expect(json).not.toMatch(/score|tier|puntaje|Excelente|Bueno|onTime|monthsCounted/i);
    for (const phone of DEMO_PHONES) expect(json).not.toContain(phone);
    expect(json).not.toContain(DEMO_BANK_ACCOUNT.clabe);
    expect(json).not.toContain(DEMO_BANK_ACCOUNT.alias);
    expect(json).not.toContain("Ramírez");
    expect(json).not.toContain("Colima");
    expect(json).not.toMatch(/seeded|numRef|trackingKey|MBAN|seed_/);
  });
});

describe("lender report", () => {
  test("only the allowed projection: no phones, landlord, bank, address, declared months, seeded flags or ids", async () => {
    const t = setup();
    const { carlos } = await seeded(t);
    // Carlos declares Ana's current month as paid in cash: it must not show up or move the score.
    const cobros = await t.query(api.charges.listForLandlord, { sessionToken: carlos });
    const anaRow = cobros.rows.find((r) => r.tenantName === DEMO_TENANTS.ana.name)!;
    await t.mutation(api.declared.declare, { sessionToken: carlos, chargeId: anaRow._id, paidDate: D, method: "efectivo" });

    const report = await t.query(api.reports.byToken, { token: await anaShareToken(t) });
    if (report.status !== "ok") throw new Error("unavailable");
    expect(Object.keys(report).sort()).toEqual([
      "components",
      "generatedAt",
      "generatedDate",
      "months",
      "monthsCounted",
      "onTimeMonths",
      "score",
      "status",
      "streakMonths",
      "tenantName",
      "tier",
      "totalDaysLate",
      "verifiedNote",
    ]);
    expect(Object.keys(report.months[0]).sort()).toEqual([
      "amountCentavos",
      "daysLate",
      "dueDate",
      "onTime",
      "paid",
      "paidDate",
      "period",
      "periodLabel",
    ]);
    expect(report).toMatchObject({ tenantName: "Ana López", score: 79.8, tier: "Bueno", monthsCounted: 12 });
    expect(report.months.some((m) => m.period === "2026-11")).toBe(false);

    const json = JSON.stringify(report);
    for (const phone of DEMO_PHONES) expect(json).not.toContain(phone);
    expect(json).not.toContain("Carlos");
    expect(json).not.toContain("Ramírez");
    expect(json).not.toContain(DEMO_BANK_ACCOUNT.clabe);
    expect(json).not.toContain(DEMO_BANK_ACCOUNT.alias);
    expect(json).not.toMatch(/clabe|bank|banco|BBVA/i);
    expect(json).not.toContain("Colima");
    expect(json).not.toContain("Depto 3");
    expect(json).not.toMatch(/declared|efectivo|sin CoDi/i);
    expect(json).not.toMatch(/seeded|demo/i);
    expect(json).not.toMatch(/_id|paymentId|numRef|trackingKey|MBAN|seed_|fake_/);
  });

  test("unknown, revoked and expired tokens are indistinguishable", async () => {
    const t = setup();
    const { ana } = await seeded(t);
    const created = await t.mutation(api.shareLinks.create, { sessionToken: ana, consent: true });
    const revoked = await t.mutation(api.shareLinks.create, { sessionToken: ana, consent: true });
    await t.mutation(api.shareLinks.revoke, { sessionToken: ana, shareLinkId: revoked.shareLinkId });
    vi.setSystemTime(created.expiresAt);
    const fresh = await t.mutation(api.shareLinks.create, { sessionToken: ana, consent: true });

    const answers = [];
    for (const token of ["AAAAAAAAAAAAAAAAAAAAAA", revoked.token, created.token, ""]) {
      answers.push(await t.query(api.reports.byToken, { token }));
      expect(await t.mutation(api.reports.recordView, { token })).toBeNull();
    }
    for (const answer of answers) expect(answer).toEqual({ status: "unavailable" });
    const views = await t.run(async (ctx) => (await ctx.db.query("share_links").collect()).map((l) => l.viewCount));
    expect(views.every((v) => v === 0)).toBe(true);
    expect((await t.query(api.reports.byToken, { token: fresh.token })).status).toBe("ok");
  });
});

describe("authorization across people", () => {
  test("another landlord or tenant gets NO_ENCONTRADO", async () => {
    const t = setup();
    const { carlos, ana } = await seeded(t);
    const stranger = await signUp(t);
    const cobros = await t.query(api.charges.listForLandlord, { sessionToken: carlos });
    const chargeId = cobros.rows[0]._id;
    const leaseId = cobros.rows[0].leaseId;
    await expect(
      t.mutation(api.declared.declare, { sessionToken: stranger.token, chargeId, paidDate: D, method: "otro" }),
    ).rejects.toThrow("NO_ENCONTRADO");
    await expect(t.query(api.charges.getForLandlord, { sessionToken: ana, chargeId })).rejects.toThrow("NO_ENCONTRADO");
    await expect(t.query(api.tenantLinks.getForLease, { sessionToken: ana, leaseId })).rejects.toThrow("NO_ENCONTRADO");
    const [link] = await t.query(api.shareLinks.listMine, { sessionToken: ana });
    await expect(t.mutation(api.shareLinks.revoke, { sessionToken: carlos, shareLinkId: link._id })).rejects.toThrow(
      "NO_ENCONTRADO",
    );
    expect(await t.query(api.shareLinks.listMine, { sessionToken: carlos })).toEqual([]);
    expect((await t.query(api.score.mine, { sessionToken: carlos })).score).toBeNull();
  });
});
