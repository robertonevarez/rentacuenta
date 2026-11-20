/// <reference types="vite/client" />
import { convexTest } from "convex-test";
import { api } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import type { MutationCtx } from "./_generated/server";
import { ensureCharge, leaseCoversPeriod, leaseStartDateFor } from "./lib/charges";
import { mexicoDate, periodOf } from "./lib/time";
import { clabeCheckDigit } from "./lib/validation";
import { signedWebhookHeaders } from "./pey/signature";
import schema from "./schema";
import { testEnv } from "./test.env";

export const modules = import.meta.glob([
  "./**/*.ts",
  "./_generated/*.js",
  "!./**/*.test.ts",
  "!./**/*.d.ts",
  "!./test.*.ts",
  "!./convex.config.ts",
]);

export type TestConvex = ReturnType<typeof setup>;

export function setup() {
  return convexTest(schema, modules);
}

export function makeClabe(first17: string): string {
  return first17 + String(clabeCheckDigit(first17));
}

export const VALID_CLABE = makeClabe("00218070000000000");

let phoneCounter = 0;
export function nextPhone(): string {
  phoneCounter++;
  return `55${String(10_000_000 + phoneCounter).slice(-8)}`;
}

export async function signUp(t: TestConvex, opts: { phone?: string; name?: string } = {}) {
  const phone = opts.phone ?? nextPhone();
  const { demoCode } = await t.mutation(api.auth.requestCode, { phone });
  const verified = await t.mutation(api.auth.verifyCode, { phone, code: demoCode! });
  if (!verified.ok || verified.status !== "needsName") throw new Error(`sign-up of ${phone} did not reach the name step`);
  const result = await t.mutation(api.auth.completeSignUp, {
    signupToken: verified.signupToken,
    name: opts.name ?? "Usuario Prueba",
  });
  return { ...result, phone, token: result.sessionToken, userId: result.user._id };
}

/** Signs an existing phone in with the static demo code and returns the session token. */
export async function signIn(t: TestConvex, phone: string): Promise<string> {
  const { demoCode } = await t.mutation(api.auth.requestCode, { phone });
  const verified = await t.mutation(api.auth.verifyCode, { phone, code: demoCode! });
  if (!verified.ok || verified.status !== "signedIn") throw new Error(`sign-in of ${phone} failed`);
  return verified.sessionToken;
}
/**
 * A landlord with an ACTIVE bank account, a unit, a tenant and a lease. The lease is created with the
 * only start date the server accepts today, then backdated to `startDate` (default 2026-01-01) as an
 * older lease would be, with this month's charge when the backdated lease covers it. Pass
 * `startDate: "server"` to keep the created start date.
 */
export async function landlordWithLease(
  t: TestConvex,
  opts: { tenantPhone?: string; rentCentavos?: number; dueDay?: number; startDate?: string } = {},
) {
  const landlord = await signUp(t, { name: "Roberto" });
  const bankAccountId = await t.mutation(api.bankAccounts.register, {
    sessionToken: landlord.token,
    alias: "BBVA",
    holderName: "Roberto Nevarez",
    clabe: VALID_CLABE,
    entity: "PERSON",
  });
  const peyBankAccountId = `fake_ACCT${bankAccountId.slice(-8)}`;
  await t.run(async (ctx) => {
    await ctx.db.patch(bankAccountId, { status: "ACTIVE", peyBankAccountId });
  });
  const unitId = await t.mutation(api.units.create, { sessionToken: landlord.token, label: "Depto 3" });
  const tenantPhone = opts.tenantPhone ?? nextPhone();
  const tenantId = await t.mutation(api.tenants.create, {
    sessionToken: landlord.token,
    name: "Ana López",
    phone: tenantPhone,
  });
  const dueDay = opts.dueDay ?? 15;
  const leaseId = await t.mutation(api.leases.create, {
    sessionToken: landlord.token,
    unitId,
    tenantId,
    bankAccountId,
    rentCentavos: opts.rentCentavos ?? 1,
    dueDay,
    startDate: leaseStartDateFor(mexicoDate(Date.now()), dueDay),
  });
  const startDate = opts.startDate ?? "2026-01-01";
  if (startDate !== "server") {
    await t.run(async (ctx) => {
      await ctx.db.patch(leaseId, { startDate });
      const lease = (await ctx.db.get(leaseId))!;
      const period = periodOf(mexicoDate(Date.now()));
      if (leaseCoversPeriod(lease, period)) await ensureCharge(ctx as unknown as MutationCtx, lease, period);
    });
  }
  return { landlord, bankAccountId, peyBankAccountId, unitId, tenantId, tenantPhone, leaseId };
}

export async function chargeForLease(t: TestConvex, leaseId: Id<"leases">) {
  return await t.run(async (ctx) => {
    const charges = await ctx.db
      .query("charges")
      .withIndex("by_lease_period", (q) => q.eq("leaseId", leaseId))
      .collect();
    return charges[charges.length - 1];
  });
}

export async function postWebhook(
  t: TestConvex,
  payload: unknown,
  opts: { webhookId?: string; secret?: string; nowMs?: number } = {},
) {
  const body = JSON.stringify(payload);
  const headers = await signedWebhookHeaders(
    opts.secret ?? testEnv.PEY_WEBHOOK_SECRET!,
    opts.webhookId ?? `msg_${Math.random().toString(36).slice(2)}`,
    body,
    opts.nowMs ?? Date.now(),
  );
  return await t.fetch("/pey/webhook", { method: "POST", headers, body });
}

/** Routes fetches to the deployment's own site URL into convex-test; anything else fails the test. */
export function routeFetchToTest(t: TestConvex) {
  return async (input: string | URL | Request, init?: RequestInit) => {
    const url = new URL(typeof input === "string" || input instanceof URL ? input : input.url);
    if (url.origin !== new URL(testEnv.CONVEX_SITE_URL!).origin) {
      throw new Error(`Unexpected outbound fetch in test: ${url.origin}`);
    }
    return await t.fetch(url.pathname, init);
  };
}
