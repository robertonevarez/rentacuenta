import { v } from "convex/values";
import type { Doc, Id, TableNames } from "./_generated/dataModel";
import { internalMutation, internalQuery, type MutationCtx } from "./_generated/server";
import { setState, storedToday } from "./lib/appState";
import { nextNumRef } from "./lib/charges";
import { newUrlToken, randomBytes, ulidLike } from "./lib/crypto";
import { DEMO_LANDLORD, DEMO_PHONES, DEMO_TENANTS, type DemoTenantKey } from "./lib/demoCast";
import { peyMode, publicWebUrl } from "./lib/env";
import { appError } from "./lib/errors";
import { GRACE_DAYS, addDays, addMonths, daysBetween, dueDateFor, isValidDate, periodOf } from "./lib/time";
import { isValidPhone, normalizePhone } from "./lib/validation";
import { fakeId } from "./pey/fake";
import { SHARE_CONSENT_TEXT_VERSION, SHARE_LINK_TTL_MS } from "./shareLinks";

/**
 * Demo data for the dev deployment and the stage: landlord Carlos Ramírez with five rentals, each
 * tenant with an account of their own. Everything is relative to the demo date D. See
 * docs/architecture.md section 7 "Demo seed".
 */

export { DEMO_LANDLORD, DEMO_PHONES, DEMO_TENANTS, type DemoTenantKey };

export const DEMO_BANK_ACCOUNT = {
  alias: "Cuenta de rentas",
  holderName: "Carlos Ramírez",
  clabe: "012180001234567899",
} as const;

const UNIT_ADDRESSES: Record<DemoTenantKey, string> = {
  ana: "Calle Colima 210, Roma Norte, CDMX",
  luis: "Calle Colima 210, Roma Norte, CDMX",
  maria: "Calle Colima 210, Roma Norte, CDMX",
  jorge: "Calle Francisco Sosa 85, Coyoacán, CDMX",
  sofia: "Av. Insurgentes Sur 1520, Del Valle, CDMX",
};

/** One month of a plan: `paid` with the day offset from the due date (negative = early), or unpaid. */
type MonthPlan = { offset: number; paidDaysAfterDue: number | null; demoLive?: boolean };

export type ScenarioPlan = { key: DemoTenantKey; dueDay: number; months: MonthPlan[] };

function paidRun(fromOffset: number, daysAfterDue: number[]): MonthPlan[] {
  return daysAfterDue.map((paidDaysAfterDue, i) => ({ offset: fromOffset + i, paidDaysAfterDue }));
}

function lastDayOfMonth(date: string): number {
  return Number(dueDateFor(periodOf(date), 31).slice(8, 10));
}

/**
 * The five rentals for demo date D (day d). When the day of the month makes a scenario impossible
 * the nearest equivalent is used:
 * - Luis (paid earlier this month): on the 1st his pay day is today, paid today.
 * - María (due later this month): on the month's last day she is due today.
 * - Jorge (this month past grace): needs d >= 5. On the 1st-4th his pay day is the 1st, still in
 *   grace this month, and last month is the one overdue.
 * - Sofía (not yet due this month): on the month's last day she is due today.
 */
export function demoPlans(demoDate: string): ScenarioPlan[] {
  const d = Number(demoDate.slice(8, 10));
  const last = lastDayOfMonth(demoDate);
  const jorgeThisMonthLate = d >= 5;
  return [
    {
      key: "ana",
      dueDay: d,
      months: [
        { offset: -12, paidDaysAfterDue: 4 },
        ...paidRun(-11, Array(11).fill(0)),
        { offset: 0, paidDaysAfterDue: null, demoLive: true },
      ],
    },
    {
      key: "luis",
      dueDay: d > 1 ? Math.max(1, d - 5) : 1,
      months: paidRun(-8, [0, -1, 0, 0, -2, 0, 0, -1, 0]),
    },
    {
      key: "maria",
      dueDay: Math.min(d + 5, last),
      months: [...paidRun(-6, [0, 0, 5, 0, -1, 0]), { offset: 0, paidDaysAfterDue: null }],
    },
    jorgeThisMonthLate
      ? {
          key: "jorge",
          dueDay: Math.max(1, d - 6),
          months: [...paidRun(-10, [0, 6, 0, 0, 9, 1, 0, 5, 0, 0]), { offset: 0, paidDaysAfterDue: null }],
        }
      : {
          key: "jorge",
          dueDay: 1,
          months: [
            ...paidRun(-10, [0, 6, 0, 0, 9, 1, 0, 5, 0]),
            { offset: -1, paidDaysAfterDue: null },
            { offset: 0, paidDaysAfterDue: null },
          ],
        },
    {
      key: "sofia",
      dueDay: Math.min(d + 2, last),
      months: [
        ...paidRun(-7, [0, 0, 1, 0, 0, 0]),
        { offset: -1, paidDaysAfterDue: null },
        { offset: 0, paidDaysAfterDue: null },
      ],
    },
  ];
}

/** An instant on `date` between 08:00 and 20:59 Mexico City time (UTC-6). */
function instantOn(date: string, seed: number): number {
  const hour = 8 + (seed % 13);
  const minute = (seed * 17) % 60;
  return Date.parse(`${date}T00:00:00Z`) + (6 + hour) * 3_600_000 + minute * 60_000;
}

function randomDigits(length: number): string {
  return Array.from(randomBytes(length), (b) => String(b % 10)).join("");
}

/** Shaped like a SPEI clave de rastreo: bank prefix, date, sequence. */
function trackingKeyFor(paidDate: string): string {
  return `MBAN0100${paidDate.replaceAll("-", "")}${randomDigits(6)}`;
}

async function resolveDemoDate(ctx: MutationCtx, demoDate: string | undefined): Promise<string> {
  if (demoDate === undefined) return await storedToday(ctx);
  if (!isValidDate(demoDate)) throw appError("DATOS_INVALIDOS");
  await setState(ctx, "today", demoDate);
  return demoDate;
}

async function userByPhone(ctx: MutationCtx, phone: string) {
  return await ctx.db
    .query("users")
    .withIndex("by_phone", (q) => q.eq("phone", phone))
    .unique();
}

async function insertCharges(
  ctx: MutationCtx,
  lease: Doc<"leases">,
  plan: ScenarioPlan,
  demoDate: string,
  bankAccountPeyId: string,
) {
  const period = periodOf(demoDate);
  for (const [i, month] of plan.months.entries()) {
    const chargePeriod = addMonths(period, month.offset);
    const dueDate = dueDateFor(chargePeriod, plan.dueDay);
    const graceEndDate = addDays(dueDate, GRACE_DAYS);
    const amountCentavos = month.demoLive && peyMode() === "live" ? 1 : lease.rentCentavos;
    const base = {
      leaseId: lease._id,
      landlordId: lease.landlordId,
      tenantId: lease.tenantId,
      period: chargePeriod,
      dueDate,
      graceEndDate,
      amountCentavos,
      numRef: await nextNumRef(ctx),
      seeded: true,
      ...(month.demoLive ? { demoLive: true } : {}),
    };
    if (month.paidDaysAfterDue === null) {
      await ctx.db.insert("charges", { ...base, status: graceEndDate < demoDate ? "late" : "scheduled" });
      continue;
    }
    const paidDate = addDays(dueDate, month.paidDaysAfterDue);
    const paidAt = instantOn(paidDate, i + plan.dueDay);
    const chargeId = await ctx.db.insert("charges", { ...base, status: "paid" });
    const paymentId = await ctx.db.insert("payments", {
      peyTransactionId: `seed_${ulidLike(paidAt)}`,
      chargeId,
      type: "seed",
      amountCentavos,
      datePaid: paidAt,
      matchedBy: "none",
      isDuplicate: false,
      amountMismatch: false,
      trackingKey: trackingKeyFor(paidDate),
      bankAccountPeyId,
      seeded: true,
    });
    await ctx.db.patch(chargeId, {
      paidVia: "codi",
      paidAt,
      paidDate,
      daysLate: Math.max(0, daysBetween(dueDate, paidDate)),
      paidPaymentId: paymentId,
    });
  }
}

/**
 * Ana's deposit: an "Otros cobros" extra of one month's rent, due and paid through CoDi on the
 * lease's first day, a month before her first rent. Never in the current month, so Cobros' numbers
 * stay the same.
 */
async function insertDeposit(ctx: MutationCtx, lease: Doc<"leases">, bankAccountPeyId: string) {
  const dueDate = lease.startDate;
  const paidAt = instantOn(dueDate, 3);
  const chargeId = await ctx.db.insert("charges", {
    leaseId: lease._id,
    landlordId: lease.landlordId,
    tenantId: lease.tenantId,
    kind: "extra",
    category: "deposit",
    label: "Depósito",
    period: periodOf(dueDate),
    dueDate,
    graceEndDate: addDays(dueDate, GRACE_DAYS),
    amountCentavos: lease.rentCentavos,
    numRef: await nextNumRef(ctx),
    status: "paid",
    seeded: true,
  });
  const paymentId = await ctx.db.insert("payments", {
    peyTransactionId: `seed_${ulidLike(paidAt)}`,
    chargeId,
    type: "seed",
    amountCentavos: lease.rentCentavos,
    datePaid: paidAt,
    matchedBy: "none",
    isDuplicate: false,
    amountMismatch: false,
    trackingKey: trackingKeyFor(dueDate),
    bankAccountPeyId,
    seeded: true,
  });
  await ctx.db.patch(chargeId, { paidVia: "codi", paidAt, paidDate: dueDate, daysLate: 0, paidPaymentId: paymentId });
}

/** True when the demo is already seeded; throws when a non-demo account holds a demo phone. */
async function demoExists(ctx: MutationCtx, anaPhone: string = DEMO_TENANTS.ana.phone): Promise<boolean> {
  const existing = [];
  for (const phone of new Set([...DEMO_PHONES, anaPhone])) {
    const user = await userByPhone(ctx, phone);
    if (user) existing.push(user);
  }
  if (existing.length === 0) return false;
  if (existing.every((u) => u.seeded)) return true;
  throw new Error(
    `A non-demo account already uses a demo phone (${existing.map((u) => u.phone).join(", ")}); remove it first`,
  );
}

/**
 * Ana's celular: the demo default, or the tenant iPhone's real CoDi-registered number so a live
 * "Cobrar ahora" reaches a real bank app.
 */
function resolveAnaPhone(anaPhone: string | undefined): string {
  if (anaPhone === undefined) return DEMO_TENANTS.ana.phone;
  const phone = normalizePhone(anaPhone);
  if (!isValidPhone(phone)) throw appError("TELEFONO_INVALIDO");
  return phone;
}

async function seedDemo(ctx: MutationCtx, demoDate: string, anaPhone: string) {
  const phoneOf = (key: DemoTenantKey) => (key === "ana" ? anaPhone : DEMO_TENANTS[key].phone);
  const now = Date.now();
  const landlordId = await ctx.db.insert("users", { ...DEMO_LANDLORD, createdAt: now, seeded: true });
  const tenantUserIds = new Map<DemoTenantKey, Id<"users">>();
  for (const key of Object.keys(DEMO_TENANTS) as DemoTenantKey[]) {
    const { name } = DEMO_TENANTS[key];
    tenantUserIds.set(key, await ctx.db.insert("users", { name, phone: phoneOf(key), createdAt: now, seeded: true }));
  }

  // The fake client reads the registration time from the id and reports ACTIVE after 30 s, so an
  // id stamped a minute ago keeps the account ACTIVE under the 3-hourly poll.
  const peyBankAccountId = fakeId(now - 60_000);
  const bankAccountId = await ctx.db.insert("bank_accounts", {
    landlordId,
    peyBankAccountId,
    ...DEMO_BANK_ACCOUNT,
    entity: "PERSON",
    status: "ACTIVE",
    isPeyTestAccount: false,
    mode: "fake",
    lastCheckedAt: now,
    activatedAt: now,
    createdAt: now - 60_000,
    seeded: true,
  });

  const startDate = `${addMonths(periodOf(demoDate), -13)}-01`;
  const plans = demoPlans(demoDate);
  for (const plan of plans) {
    const spec = DEMO_TENANTS[plan.key];
    const unitId = await ctx.db.insert("units", {
      landlordId,
      label: spec.unitLabel,
      address: UNIT_ADDRESSES[plan.key],
      createdAt: now,
      seeded: true,
    });
    const tenantId = await ctx.db.insert("tenants", {
      landlordId,
      name: spec.name,
      phone: phoneOf(plan.key),
      userId: tenantUserIds.get(plan.key),
      createdAt: now,
      seeded: true,
    });
    const leaseId = await ctx.db.insert("leases", {
      landlordId,
      unitId,
      tenantId,
      bankAccountId,
      rentCentavos: spec.rentCentavos,
      dueDay: plan.dueDay,
      startDate,
      status: "active",
      createdFrom: "landlord",
      seeded: true,
    });
    await ctx.db.insert("tenant_links", {
      tenantId,
      leaseId,
      token: newUrlToken(),
      createdByUserId: landlordId,
      createdAt: now,
      seeded: true,
    });
    const lease = (await ctx.db.get(leaseId))!;
    await insertCharges(ctx, lease, plan, demoDate, peyBankAccountId);
    if (plan.key === "ana") await insertDeposit(ctx, lease, peyBankAccountId);
  }
  // Ana's lender link, so /r/<token> has real data on dev (see `links` below).
  await ctx.db.insert("share_links", {
    tenantUserId: tenantUserIds.get("ana")!,
    token: newUrlToken(),
    label: "Demo",
    consentAt: now,
    consentTextVersion: SHARE_CONSENT_TEXT_VERSION,
    createdAt: now,
    expiresAt: now + SHARE_LINK_TTL_MS,
    viewCount: 0,
    seeded: true,
  });
  return {
    demoDate,
    landlordId,
    dueDays: Object.fromEntries(plans.map((p) => [p.key, p.dueDay])),
  };
}

/**
 * Deletes the demo: every `seeded` row, the demo live charge, everything hanging off a seeded charge
 * (attempts, payments, declarations, made during the demo or not), the rows the seeded landlord
 * created during the demo, and the seeded users' sessions and sign-in codes. Tenant rows of other
 * landlords that were linked to a seeded user are unlinked, not deleted.
 */
async function deleteDemo(ctx: MutationCtx) {
  const counts: Record<string, number> = {};
  const del = async (table: TableNames, id: Id<TableNames>) => {
    await ctx.db.delete(id);
    counts[table] = (counts[table] ?? 0) + 1;
  };

  const seededUsers = (await ctx.db.query("users").collect()).filter((u) => u.seeded);
  const userIds = new Set<string>(seededUsers.map((u) => u._id));
  const ownedBySeeded = (row: { seeded?: boolean; landlordId: Id<"users"> }) =>
    row.seeded === true || userIds.has(row.landlordId);

  const charges = (await ctx.db.query("charges").collect()).filter((c) => ownedBySeeded(c) || c.demoLive);
  for (const charge of charges) {
    for (const table of ["payment_attempts", "payments", "declared_payments"] as const) {
      const rows = await ctx.db
        .query(table)
        .withIndex("by_charge", (q) => q.eq("chargeId", charge._id))
        .collect();
      for (const row of rows) await del(table, row._id);
    }
    await del("charges", charge._id);
  }
  for (const table of ["payment_attempts", "payments", "declared_payments"] as const) {
    for (const row of await ctx.db.query(table).collect()) {
      if (row.seeded) await del(table, row._id);
    }
  }

  const leases = (await ctx.db.query("leases").collect()).filter(ownedBySeeded);
  const leaseIds = new Set<string>(leases.map((l) => l._id));
  for (const link of await ctx.db.query("tenant_links").collect()) {
    if (link.seeded || leaseIds.has(link.leaseId) || userIds.has(link.createdByUserId)) {
      await del("tenant_links", link._id);
    }
  }
  for (const lease of leases) await del("leases", lease._id);

  for (const tenant of await ctx.db.query("tenants").collect()) {
    if (ownedBySeeded(tenant)) await del("tenants", tenant._id);
    else if (tenant.userId && userIds.has(tenant.userId)) await ctx.db.patch(tenant._id, { userId: undefined });
  }
  for (const table of ["units", "bank_accounts"] as const) {
    for (const row of await ctx.db.query(table).collect()) {
      if (ownedBySeeded(row)) await del(table, row._id);
    }
  }
  for (const link of await ctx.db.query("share_links").collect()) {
    if (link.seeded || userIds.has(link.tenantUserId)) await del("share_links", link._id);
  }
  for (const invite of await ctx.db.query("invites").collect()) {
    if (invite.seeded || userIds.has(invite.fromUserId)) await del("invites", invite._id);
  }

  for (const user of seededUsers) {
    const sessions = await ctx.db
      .query("sessions")
      .withIndex("by_user", (q) => q.eq("userId", user._id))
      .collect();
    for (const session of sessions) await del("sessions", session._id);
    const codes = await ctx.db
      .query("sms_codes")
      .withIndex("by_phone", (q) => q.eq("phone", user.phone))
      .collect();
    for (const code of codes) await del("sms_codes", code._id);
    for (const table of ["push_tokens", "notifications"] as const) {
      const rows = await ctx.db
        .query(table)
        .withIndex("by_user", (q) => q.eq("userId", user._id))
        .collect();
      for (const row of rows) await del(table, row._id);
    }
    await del("users", user._id);
  }
  return counts;
}

/** Internal only. Seeds the demo once; a second run is a no-op (use `reset` to start over). */
export const seed = internalMutation({
  args: { demoDate: v.optional(v.string()), anaPhone: v.optional(v.string()) },
  handler: async (ctx, args) => {
    const anaPhone = resolveAnaPhone(args.anaPhone);
    if (await demoExists(ctx, anaPhone)) return { alreadySeeded: true as const, demoDate: await storedToday(ctx) };
    const demoDate = await resolveDemoDate(ctx, args.demoDate);
    return { alreadySeeded: false as const, ...(await seedDemo(ctx, demoDate, anaPhone)) };
  },
});

/** Internal only. Deletes the demo (see `deleteDemo`) and seeds it again for `demoDate`. */
export const reset = internalMutation({
  args: { demoDate: v.optional(v.string()), anaPhone: v.optional(v.string()) },
  handler: async (ctx, args) => {
    const anaPhone = resolveAnaPhone(args.anaPhone);
    const demoDate = await resolveDemoDate(ctx, args.demoDate);
    const deleted = await deleteDemo(ctx);
    if (await demoExists(ctx, anaPhone)) throw new Error("Demo rows remain after the reset delete");
    return { deleted, ...(await seedDemo(ctx, demoDate, anaPhone)) };
  },
});

/**
 * Internal only. The demo's web links for checking the pages on a deployment:
 * `npx convex run demo:links '{}'` gives Ana's tenant page (/t) and lender report (/r) URLs.
 */
export const links = internalQuery({
  args: {},
  handler: async (ctx) => {
    const ana = (await ctx.db.query("users").collect()).find((u) => u.seeded && u.name === DEMO_TENANTS.ana.name);
    if (!ana) return null;
    const tenant = await ctx.db
      .query("tenants")
      .withIndex("by_user", (q) => q.eq("userId", ana._id))
      .first();
    const tenantLink = tenant
      ? (
          await ctx.db
            .query("tenant_links")
            .withIndex("by_tenant", (q) => q.eq("tenantId", tenant._id))
            .collect()
        ).find((l) => l.revokedAt === undefined)
      : undefined;
    const shareLink = (
      await ctx.db
        .query("share_links")
        .withIndex("by_tenant_user", (q) => q.eq("tenantUserId", ana._id))
        .order("desc")
        .collect()
    ).find((l) => l.revokedAt === undefined && l.expiresAt > Date.now());
    const base = publicWebUrl();
    return {
      tenantToken: tenantLink?.token ?? null,
      tenantUrl: tenantLink ? `${base}/t/${tenantLink.token}` : null,
      shareToken: shareLink?.token ?? null,
      reportUrl: shareLink ? `${base}/r/${shareLink.token}` : null,
    };
  },
});
