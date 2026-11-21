import { v } from "convex/values";
import { internal } from "./_generated/api";
import type { Doc, Id } from "./_generated/dataModel";
import { internalAction, internalMutation, internalQuery, mutation, query } from "./_generated/server";
import { accountFailureCode, accountStatus, isUnusable } from "./lib/accounts";
import { requireUser, requireUserForWrite } from "./lib/auth";
import { peyMode } from "./lib/env";
import { appError } from "./lib/errors";
import { PEY_TEST_CLABE, isValidClabe } from "./lib/validation";
import { peyClientFor } from "./pey/client";
import { entity, peyCodiStatus } from "./schema";

const REGISTER_TIMEOUT_MS = 10 * 60_000;

/**
 * Pey's raw error text stays on the server; clients explain each status, and `failureCode` when
 * the account can't be used, in Spanish. `activeLeaseCount` lets the app alert only about the
 * accounts active rentals pay into.
 */
function projectAccount(account: Doc<"bank_accounts">, activeLeaseCount: number) {
  return {
    _id: account._id,
    alias: account.alias,
    holderName: account.holderName,
    entity: account.entity,
    clabe: account.clabe,
    status: accountStatus(account),
    failureCode: accountFailureCode(account),
    activeLeaseCount,
    isPeyTestAccount: account.isPeyTestAccount,
    mode: account.mode,
    activatedAt: account.activatedAt,
    lastCheckedAt: account.lastCheckedAt,
    createdAt: account.createdAt,
  };
}

export const listMine = query({
  args: { sessionToken: v.string() },
  handler: async (ctx, { sessionToken }) => {
    const user = await requireUser(ctx, sessionToken);
    const rows = await ctx.db
      .query("bank_accounts")
      .withIndex("by_landlord", (q) => q.eq("landlordId", user._id))
      .order("desc")
      .collect();
    const leases = await ctx.db
      .query("leases")
      .withIndex("by_landlord", (q) => q.eq("landlordId", user._id))
      .collect();
    const inUse = new Map<Id<"bank_accounts">, number>();
    for (const lease of leases) {
      if (lease.status === "active") inUse.set(lease.bankAccountId, (inUse.get(lease.bankAccountId) ?? 0) + 1);
    }
    return rows.map((row) => projectAccount(row, inUse.get(row._id) ?? 0));
  },
});

export const register = mutation({
  args: {
    sessionToken: v.string(),
    alias: v.string(),
    holderName: v.string(),
    clabe: v.string(),
    entity,
  },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const alias = args.alias.trim();
    const holderName = args.holderName.trim();
    const clabe = args.clabe.replace(/\s+/g, "");
    if (!alias || alias.length > 255 || !holderName || holderName.length > 255) {
      throw appError("DATOS_INVALIDOS");
    }
    if (!isValidClabe(clabe)) throw appError("CLABE_INVALIDA");
    const mine = await ctx.db
      .query("bank_accounts")
      .withIndex("by_landlord", (q) => q.eq("landlordId", user._id))
      .collect();
    // A failed or rejected copy can be added again; that is how the landlord retries.
    if (mine.some((a) => a.clabe === clabe && !isUnusable(a))) throw appError("CLABE_REPETIDA");
    const bankAccountId = await ctx.db.insert("bank_accounts", {
      landlordId: user._id,
      alias,
      holderName,
      entity: args.entity,
      clabe,
      status: "REGISTERING",
      isPeyTestAccount: clabe === PEY_TEST_CLABE,
      mode: peyMode(),
      createdAt: Date.now(),
    });
    await ctx.scheduler.runAfter(0, internal.pey.actions.registerBankAccount, { bankAccountId });
    return bankAccountId;
  },
});

export const getInternal = internalQuery({
  args: { bankAccountId: v.id("bank_accounts") },
  handler: async (ctx, { bankAccountId }) => await ctx.db.get(bankAccountId),
});

export const applyRegisterResult = internalMutation({
  args: {
    bankAccountId: v.id("bank_accounts"),
    result: v.union(
      v.object({ ok: v.literal(true), peyBankAccountId: v.string(), codiStatus: peyCodiStatus }),
      v.object({ ok: v.literal(false), errorMessage: v.string() }),
    ),
  },
  handler: async (ctx, { bankAccountId, result }) => {
    const account = await ctx.db.get(bankAccountId);
    if (!account || account.status !== "REGISTERING") return null;
    const now = Date.now();
    if (result.ok) {
      await ctx.db.patch(bankAccountId, {
        peyBankAccountId: result.peyBankAccountId,
        status: result.codiStatus,
        lastCheckedAt: now,
        ...(result.codiStatus === "ACTIVE" ? { activatedAt: now } : {}),
      });
    } else {
      await ctx.db.patch(bankAccountId, {
        status: "REGISTER_FAILED",
        errorMessage: result.errorMessage,
        lastCheckedAt: now,
      });
    }
    return null;
  },
});

/**
 * Applies a polled Pey status. PENDING/PROCESSING rows take any status; an ACTIVE row can only
 * fall to ERROR (CoDi stopped accepting it). ERROR is terminal.
 */
export const applyStatus = internalMutation({
  args: {
    bankAccountId: v.id("bank_accounts"),
    codiStatus: peyCodiStatus,
    errorMessage: v.optional(v.string()),
  },
  handler: async (ctx, { bankAccountId, codiStatus, errorMessage }) => {
    const account = await ctx.db.get(bankAccountId);
    if (!account) return false;
    const movable =
      account.status === "PENDING" ||
      account.status === "PROCESSING" ||
      (account.status === "ACTIVE" && codiStatus === "ERROR");
    if (!movable) return false;
    const now = Date.now();
    await ctx.db.patch(bankAccountId, {
      status: codiStatus,
      lastCheckedAt: now,
      errorMessage: codiStatus === "ERROR" ? (errorMessage ?? "Error de registro en CoDi") : undefined,
      ...(codiStatus === "ACTIVE" ? { activatedAt: now } : {}),
    });
    return account.status !== codiStatus;
  },
});

export const listPendingForPoll = internalQuery({
  args: {},
  handler: async (ctx) => {
    const pending = await ctx.db
      .query("bank_accounts")
      .withIndex("by_status", (q) => q.eq("status", "PENDING"))
      .collect();
    const processing = await ctx.db
      .query("bank_accounts")
      .withIndex("by_status", (q) => q.eq("status", "PROCESSING"))
      .collect();
    // Live ACTIVE accounts that active leases pay into are rechecked, since Pey sends no webhook
    // when one falls to ERROR. Fake accounts never fall, so they are left alone.
    const leases = await ctx.db
      .query("leases")
      .withIndex("by_status", (q) => q.eq("status", "active"))
      .collect();
    const inUse = [];
    for (const id of new Set(leases.map((l) => l.bankAccountId))) {
      const account = await ctx.db.get(id);
      if (account?.status === "ACTIVE" && account.mode === "live") inUse.push(account);
    }
    return [...pending, ...processing, ...inUse].map((a) => ({
      _id: a._id,
      peyBankAccountId: a.peyBankAccountId,
      mode: a.mode,
    }));
  },
});

/**
 * A REGISTERING row whose registration action never reported back is failed so it doesn't hang.
 * Runs every 10 minutes on its own cron (the REGISTERING index is almost always empty) and before
 * each 3-hourly poll.
 */
export const failStuckRegistering = internalMutation({
  args: {},
  handler: async (ctx) => {
    const now = Date.now();
    const registering = await ctx.db
      .query("bank_accounts")
      .withIndex("by_status", (q) => q.eq("status", "REGISTERING"))
      .collect();
    let failed = 0;
    for (const account of registering) {
      if (account.peyBankAccountId || account.createdAt > now - REGISTER_TIMEOUT_MS) continue;
      await ctx.db.patch(account._id, {
        status: "REGISTER_FAILED",
        errorMessage: "REGISTER_TIMEOUT: no response from the registration call",
        lastCheckedAt: now,
      });
      failed++;
    }
    return failed;
  },
});

export const pollPending = internalAction({
  args: {},
  handler: async (ctx): Promise<{ checked: number; total: number }> => {
    await ctx.runMutation(internal.bankAccounts.failStuckRegistering, {});
    const accounts = await ctx.runQuery(internal.bankAccounts.listPendingForPoll, {});
    let checked = 0;
    for (const account of accounts) {
      if (!account.peyBankAccountId) continue;
      const result = await peyClientFor(account.mode).getBankAccount(account.peyBankAccountId);
      if (result.ok) {
        await ctx.runMutation(internal.bankAccounts.applyStatus, {
          bankAccountId: account._id,
          codiStatus: result.codiStatus,
          errorMessage: result.errorMessage,
        });
        checked++;
      } else if (result.type === "BANK_ACCOUNT_NOT_FOUND") {
        await ctx.runMutation(internal.bankAccounts.applyStatus, {
          bankAccountId: account._id,
          codiStatus: "ERROR",
          errorMessage: `${result.type}: ${result.message}`,
        });
        checked++;
      } else {
        console.warn(`Bank account poll failed for ${account._id}: ${result.type}`);
      }
    }
    return { checked, total: accounts.length };
  },
});
