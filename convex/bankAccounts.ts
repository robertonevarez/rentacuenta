import { v } from "convex/values";
import { internal } from "./_generated/api";
import type { Doc } from "./_generated/dataModel";
import { internalAction, internalMutation, internalQuery, mutation, query } from "./_generated/server";
import { requireUser, requireUserForWrite } from "./lib/auth";
import { peyMode } from "./lib/env";
import { appError } from "./lib/errors";
import { PEY_TEST_CLABE, isValidClabe } from "./lib/validation";
import { peyClientFor } from "./pey/client";
import { entity, peyCodiStatus } from "./schema";

function projectAccount(account: Doc<"bank_accounts">) {
  return {
    _id: account._id,
    alias: account.alias,
    holderName: account.holderName,
    entity: account.entity,
    clabe: account.clabe,
    status: account.status,
    errorMessage: account.errorMessage,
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
    return rows.map(projectAccount);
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

/** Applies a polled Pey status. ACTIVE and ERROR are terminal; only PENDING/PROCESSING rows move. */
export const applyStatus = internalMutation({
  args: {
    bankAccountId: v.id("bank_accounts"),
    codiStatus: peyCodiStatus,
    errorMessage: v.optional(v.string()),
  },
  handler: async (ctx, { bankAccountId, codiStatus, errorMessage }) => {
    const account = await ctx.db.get(bankAccountId);
    if (!account || (account.status !== "PENDING" && account.status !== "PROCESSING")) return false;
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
    return [...pending, ...processing].map((a) => ({
      _id: a._id,
      peyBankAccountId: a.peyBankAccountId,
      mode: a.mode,
    }));
  },
});

export const pollPending = internalAction({
  args: {},
  handler: async (ctx): Promise<{ checked: number; total: number }> => {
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
