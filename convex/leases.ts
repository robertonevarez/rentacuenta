import { v } from "convex/values";
import type { Doc, Id } from "./_generated/dataModel";
import { mutation, query, type MutationCtx, type QueryCtx } from "./_generated/server";
import { assertOwned, requireUser, requireUserForWrite } from "./lib/auth";
import { storedToday } from "./lib/appState";
import {
  ensureCharge,
  leaseCoversPeriod,
  leaseStartDateFor,
  removeChargesAfterEnd,
  syncCurrentCharge,
} from "./lib/charges";
import { newUrlToken } from "./lib/crypto";
import { appError } from "./lib/errors";
import { revokeLeaseLinks } from "./lib/links";
import { isValidDate, periodOf } from "./lib/time";
import { isValidCentavos } from "./lib/validation";

const UNUSABLE_ACCOUNT_STATUSES = new Set(["REGISTER_FAILED", "ERROR"]);

function validateTerms(rentCentavos: number, dueDay: number, startDate: string, endDate?: string) {
  if (!isValidCentavos(rentCentavos)) throw appError("DATOS_INVALIDOS");
  if (!Number.isInteger(dueDay) || dueDay < 1 || dueDay > 31) throw appError("DATOS_INVALIDOS");
  if (!isValidDate(startDate)) throw appError("DATOS_INVALIDOS");
  if (endDate !== undefined && (!isValidDate(endDate) || endDate < startDate)) {
    throw appError("DATOS_INVALIDOS");
  }
}

async function usableAccount(ctx: QueryCtx, user: Doc<"users">, bankAccountId: Id<"bank_accounts">) {
  const account = assertOwned(await ctx.db.get(bankAccountId), user);
  if (UNUSABLE_ACCOUNT_STATUSES.has(account.status)) throw appError("CUENTA_NO_VALIDA");
  return account;
}

async function createTenantLink(ctx: MutationCtx, lease: Doc<"leases">, userId: Id<"users">) {
  const now = Date.now();
  await revokeLeaseLinks(ctx, lease, now);
  await ctx.db.insert("tenant_links", {
    tenantId: lease.tenantId,
    leaseId: lease._id,
    token: newUrlToken(),
    createdByUserId: userId,
    createdAt: now,
  });
}

async function projectLease(ctx: QueryCtx, lease: Doc<"leases">) {
  const [unit, tenant, account] = await Promise.all([
    ctx.db.get(lease.unitId),
    ctx.db.get(lease.tenantId),
    ctx.db.get(lease.bankAccountId),
  ]);
  return {
    _id: lease._id,
    unitId: lease.unitId,
    unitLabel: unit?.label ?? "",
    tenantId: lease.tenantId,
    tenantName: tenant?.name ?? "",
    tenantPhone: tenant?.phone ?? "",
    bankAccountId: lease.bankAccountId,
    bankAccountAlias: account?.alias ?? "",
    bankAccountStatus: account?.status ?? "ERROR",
    rentCentavos: lease.rentCentavos,
    dueDay: lease.dueDay,
    startDate: lease.startDate,
    endDate: lease.endDate,
    status: lease.status,
    createdFrom: lease.createdFrom,
  };
}

export const list = query({
  args: { sessionToken: v.string() },
  handler: async (ctx, { sessionToken }) => {
    const user = await requireUser(ctx, sessionToken);
    const leases = await ctx.db
      .query("leases")
      .withIndex("by_landlord", (q) => q.eq("landlordId", user._id))
      .collect();
    return await Promise.all(leases.map((l) => projectLease(ctx, l)));
  },
});

export const getForLandlord = query({
  args: { sessionToken: v.string(), leaseId: v.id("leases") },
  handler: async (ctx, args) => {
    const user = await requireUser(ctx, args.sessionToken);
    const lease = assertOwned(await ctx.db.get(args.leaseId), user);
    return await projectLease(ctx, lease);
  },
});

export const create = mutation({
  args: {
    sessionToken: v.string(),
    unitId: v.id("units"),
    tenantId: v.id("tenants"),
    bankAccountId: v.id("bank_accounts"),
    rentCentavos: v.number(),
    dueDay: v.number(),
    startDate: v.string(),
    endDate: v.optional(v.string()),
  },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const unit = assertOwned(await ctx.db.get(args.unitId), user);
    if (unit.archivedAt !== undefined) throw appError("DATOS_INVALIDOS");
    assertOwned(await ctx.db.get(args.tenantId), user);
    await usableAccount(ctx, user, args.bankAccountId);
    validateTerms(args.rentCentavos, args.dueDay, args.startDate, args.endDate);
    const today = await storedToday(ctx);
    if (args.startDate !== leaseStartDateFor(today, args.dueDay)) throw appError("DATOS_INVALIDOS");
    const active = await ctx.db
      .query("leases")
      .withIndex("by_landlord", (q) => q.eq("landlordId", user._id))
      .collect();
    if (active.some((l) => l.unitId === unit._id && l.status === "active")) {
      throw appError("UNIDAD_OCUPADA");
    }
    const leaseId = await ctx.db.insert("leases", {
      landlordId: user._id,
      unitId: args.unitId,
      tenantId: args.tenantId,
      bankAccountId: args.bankAccountId,
      rentCentavos: args.rentCentavos,
      dueDay: args.dueDay,
      startDate: args.startDate,
      endDate: args.endDate,
      status: "active",
      createdFrom: "landlord",
    });
    const lease = (await ctx.db.get(leaseId))!;
    await createTenantLink(ctx, lease, user._id);
    const period = periodOf(today);
    if (leaseCoversPeriod(lease, period)) await ensureCharge(ctx, lease, period);
    return leaseId;
  },
});

export const update = mutation({
  args: {
    sessionToken: v.string(),
    leaseId: v.id("leases"),
    rentCentavos: v.optional(v.number()),
    dueDay: v.optional(v.number()),
    bankAccountId: v.optional(v.id("bank_accounts")),
    endDate: v.optional(v.string()),
  },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const lease = assertOwned(await ctx.db.get(args.leaseId), user);
    if (lease.status !== "active") throw appError("DATOS_INVALIDOS");
    if (args.bankAccountId) await usableAccount(ctx, user, args.bankAccountId);
    const next = {
      rentCentavos: args.rentCentavos ?? lease.rentCentavos,
      dueDay: args.dueDay ?? lease.dueDay,
      endDate: args.endDate ?? lease.endDate,
      bankAccountId: args.bankAccountId ?? lease.bankAccountId,
    };
    validateTerms(next.rentCentavos, next.dueDay, lease.startDate, next.endDate);
    await ctx.db.patch(lease._id, next);
    const updated = (await ctx.db.get(lease._id))!;
    if (next.endDate !== lease.endDate) await removeChargesAfterEnd(ctx, updated);
    if (
      next.rentCentavos !== lease.rentCentavos ||
      next.dueDay !== lease.dueDay ||
      next.bankAccountId !== lease.bankAccountId ||
      next.endDate !== lease.endDate
    ) {
      await syncCurrentCharge(ctx, updated, await storedToday(ctx));
    }
    return null;
  },
});

/**
 * An end date in the future keeps the lease active until the midnight job passes it, so the
 * months before it are still charged; an end date today or earlier ends it now.
 */
export const end = mutation({
  args: { sessionToken: v.string(), leaseId: v.id("leases"), endDate: v.optional(v.string()) },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const lease = assertOwned(await ctx.db.get(args.leaseId), user);
    const today = await storedToday(ctx);
    const endDate = args.endDate ?? today;
    if (!isValidDate(endDate) || endDate < lease.startDate) throw appError("DATOS_INVALIDOS");
    const endsNow = endDate <= today;
    await ctx.db.patch(lease._id, endsNow ? { status: "ended", endDate } : { endDate });
    await removeChargesAfterEnd(ctx, (await ctx.db.get(lease._id))!);
    if (endsNow) await revokeLeaseLinks(ctx, lease);
    return null;
  },
});
