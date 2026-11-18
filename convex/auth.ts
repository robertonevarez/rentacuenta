import { v } from "convex/values";
import type { Doc, Id } from "./_generated/dataModel";
import { internalMutation, mutation, query, type MutationCtx } from "./_generated/server";
import { SESSION_TTL_MS, requireUser, requireUserForWrite } from "./lib/auth";
import { newSessionToken, sha256Hex } from "./lib/crypto";
import { appError } from "./lib/errors";
import { MAX_PIN_FAILURES, hashPin, lockDurationMs, verifyPin } from "./lib/pin";
import { isValidPhone, isValidPin } from "./lib/validation";
import { mode } from "./schema";

function publicUser(user: Doc<"users">) {
  return { _id: user._id, phone: user.phone, name: user.name, lastMode: user.lastMode };
}

async function createSession(ctx: MutationCtx, userId: Id<"users">, deviceLabel?: string) {
  const sessionToken = newSessionToken();
  const now = Date.now();
  await ctx.db.insert("sessions", {
    userId,
    tokenHash: await sha256Hex(sessionToken),
    createdAt: now,
    expiresAt: now + SESSION_TTL_MS,
    lastUsedAt: now,
    deviceLabel,
  });
  return sessionToken;
}

type PinFailure =
  | { ok: false; reason: "PIN_INCORRECTO"; attemptsLeft: number }
  | { ok: false; reason: "BLOQUEADO"; lockedUntil: number };

async function recordPinFailure(ctx: MutationCtx, user: Doc<"users">): Promise<PinFailure> {
  const failures = user.failedPinCount + 1;
  if (failures >= MAX_PIN_FAILURES) {
    const lockLevel = user.lockLevel + 1;
    const lockedUntil = Date.now() + lockDurationMs(lockLevel);
    await ctx.db.patch(user._id, { failedPinCount: 0, lockLevel, lockedUntil });
    return { ok: false, reason: "BLOQUEADO", lockedUntil };
  }
  await ctx.db.patch(user._id, { failedPinCount: failures });
  return { ok: false, reason: "PIN_INCORRECTO", attemptsLeft: MAX_PIN_FAILURES - failures };
}

function lockedResult(user: Doc<"users">): PinFailure | null {
  if (user.lockedUntil !== undefined && user.lockedUntil > Date.now()) {
    return { ok: false, reason: "BLOQUEADO", lockedUntil: user.lockedUntil };
  }
  return null;
}

/** Checks the PIN and persists the failure counter. Never throws for a wrong PIN or a lock. */
async function checkPin(ctx: MutationCtx, user: Doc<"users">, pin: string) {
  const locked = lockedResult(user);
  if (locked) return locked;
  if (isValidPin(pin) && (await verifyPin(user, pin))) {
    if (user.failedPinCount !== 0 || user.lockLevel !== 0 || user.lockedUntil !== undefined) {
      await ctx.db.patch(user._id, { failedPinCount: 0, lockLevel: 0, lockedUntil: undefined });
    }
    return { ok: true as const };
  }
  return await recordPinFailure(ctx, user);
}

export const signUp = mutation({
  args: {
    phone: v.string(),
    name: v.string(),
    pin: v.string(),
    deviceLabel: v.optional(v.string()),
  },
  handler: async (ctx, args) => {
    const name = args.name.trim();
    if (!isValidPhone(args.phone)) throw appError("TELEFONO_INVALIDO");
    if (!isValidPin(args.pin)) throw appError("PIN_INVALIDO");
    if (!name || name.length > 120) throw appError("DATOS_INVALIDOS");
    const existing = await ctx.db
      .query("users")
      .withIndex("by_phone", (q) => q.eq("phone", args.phone))
      .unique();
    if (existing) throw appError("TELEFONO_REGISTRADO");

    const userId = await ctx.db.insert("users", {
      phone: args.phone,
      name,
      ...(await hashPin(args.pin)),
      failedPinCount: 0,
      lockLevel: 0,
      createdAt: Date.now(),
    });
    const tenantRows = await ctx.db
      .query("tenants")
      .withIndex("by_phone", (q) => q.eq("phone", args.phone))
      .collect();
    for (const row of tenantRows) {
      if (row.userId === undefined) await ctx.db.patch(row._id, { userId });
    }
    const sessionToken = await createSession(ctx, userId, args.deviceLabel);
    const user = (await ctx.db.get(userId))!;
    return { sessionToken, user: publicUser(user) };
  },
});

export const logIn = mutation({
  args: { phone: v.string(), pin: v.string(), deviceLabel: v.optional(v.string()) },
  handler: async (ctx, args) => {
    const user = isValidPhone(args.phone)
      ? await ctx.db
          .query("users")
          .withIndex("by_phone", (q) => q.eq("phone", args.phone))
          .unique()
      : null;
    if (!user) return { ok: false as const, reason: "NO_EXISTE" as const };
    const result = await checkPin(ctx, user, args.pin);
    if (!result.ok) return result;
    const sessionToken = await createSession(ctx, user._id, args.deviceLabel);
    return { ok: true as const, sessionToken, user: publicUser(user) };
  },
});

export const logOut = mutation({
  args: { sessionToken: v.string() },
  handler: async (ctx, { sessionToken }) => {
    const tokenHash = await sha256Hex(sessionToken);
    const session = await ctx.db
      .query("sessions")
      .withIndex("by_token_hash", (q) => q.eq("tokenHash", tokenHash))
      .unique();
    if (session) await ctx.db.delete(session._id);
    return null;
  },
});

export const me = query({
  args: { sessionToken: v.string() },
  handler: async (ctx, { sessionToken }) => {
    const user = await requireUser(ctx, sessionToken);
    const [unit, account, lease, tenantRow] = await Promise.all([
      ctx.db.query("units").withIndex("by_landlord", (q) => q.eq("landlordId", user._id)).first(),
      ctx.db
        .query("bank_accounts")
        .withIndex("by_landlord", (q) => q.eq("landlordId", user._id))
        .first(),
      ctx.db.query("leases").withIndex("by_landlord", (q) => q.eq("landlordId", user._id)).first(),
      ctx.db.query("tenants").withIndex("by_user", (q) => q.eq("userId", user._id)).first(),
    ]);
    const now = Date.now();
    const invites = await ctx.db
      .query("invites")
      .withIndex("by_landlord_phone", (q) => q.eq("landlordPhone", user.phone).eq("status", "pending"))
      .collect();
    const pendingInvites = [];
    for (const invite of invites) {
      if (invite.expiresAt <= now) continue;
      const from = await ctx.db.get(invite.fromUserId);
      pendingInvites.push({
        _id: invite._id,
        fromName: from?.name ?? "",
        unitLabel: invite.unitLabel,
        rentCentavos: invite.rentCentavos,
        dueDay: invite.dueDay,
        startDate: invite.startDate,
        expiresAt: invite.expiresAt,
      });
    }
    return {
      user: publicUser(user),
      isLandlord: Boolean(unit || account || lease),
      isTenant: Boolean(tenantRow),
      pendingInvites,
    };
  },
});

export const setMode = mutation({
  args: { sessionToken: v.string(), mode },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    await ctx.db.patch(user._id, { lastMode: args.mode });
    return null;
  },
});

export const changePin = mutation({
  args: { sessionToken: v.string(), currentPin: v.string(), newPin: v.string() },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    if (!isValidPin(args.newPin)) throw appError("PIN_INVALIDO");
    const result = await checkPin(ctx, user, args.currentPin);
    if (!result.ok) return result;
    await ctx.db.patch(user._id, await hashPin(args.newPin));
    return { ok: true as const };
  },
});

export const adminResetPin = internalMutation({
  args: { phone: v.string(), newPin: v.string() },
  handler: async (ctx, args) => {
    if (!isValidPin(args.newPin)) throw appError("PIN_INVALIDO");
    const user = await ctx.db
      .query("users")
      .withIndex("by_phone", (q) => q.eq("phone", args.phone))
      .unique();
    if (!user) throw appError("NO_ENCONTRADO");
    await ctx.db.patch(user._id, {
      ...(await hashPin(args.newPin)),
      failedPinCount: 0,
      lockLevel: 0,
      lockedUntil: undefined,
    });
    const sessions = await ctx.db
      .query("sessions")
      .withIndex("by_user", (q) => q.eq("userId", user._id))
      .collect();
    for (const s of sessions) await ctx.db.delete(s._id);
    return null;
  },
});
