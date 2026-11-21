import { v } from "convex/values";
import type { Doc, Id } from "./_generated/dataModel";
import { mutation, query, type MutationCtx } from "./_generated/server";
import { storedToday } from "./lib/appState";
import { SESSION_TTL_MS, renewSessionFor, requireUser } from "./lib/auth";
import { constantTimeEqual, newSessionToken, sha256Hex } from "./lib/crypto";
import { type DemoRole, demoRoleTitle } from "./lib/demoCast";
import { peyMode, smsMode, smsStaticCode } from "./lib/env";
import { appError } from "./lib/errors";
import {
  CODE_TTL_MS,
  MAX_CODES_PER_HOUR,
  MAX_CODE_ATTEMPTS,
  RESEND_AFTER_MS,
  SIGNUP_TTL_MS,
  hashCode,
  isCodeShaped,
  newCode,
} from "./lib/smsCode";
import { isValidPhone, normalizePhone } from "./lib/validation";

const HOUR_MS = 60 * 60_000;

function publicUser(user: Doc<"users">) {
  return { _id: user._id, phone: user.phone, name: user.name };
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

async function userByPhone(ctx: MutationCtx, phone: string) {
  return await ctx.db
    .query("users")
    .withIndex("by_phone", (q) => q.eq("phone", phone))
    .unique();
}

function isOpen(row: Doc<"sms_codes">, now: number) {
  return (
    row.usedAt === undefined &&
    row.verifiedAt === undefined &&
    row.expiresAt > now &&
    row.attempts < MAX_CODE_ATTEMPTS
  );
}

/**
 * Starts phone sign-in: issues a 6-digit code for the phone. In static mode (the demo) no SMS is
 * sent and the response carries the fixed code so the app can show it. `isNewUser` tells the app
 * whether a name step follows the code.
 */
export const requestCode = mutation({
  args: { phone: v.string() },
  handler: async (ctx, args) => {
    const phone = normalizePhone(args.phone);
    if (!isValidPhone(phone)) throw appError("TELEFONO_INVALIDO");
    const sms = smsMode();
    // No SMS provider is wired up yet; live mode refuses rather than pretending to send.
    if (sms === "live") throw appError("SMS_NO_DISPONIBLE");
    const now = Date.now();
    const recent = await ctx.db
      .query("sms_codes")
      .withIndex("by_phone", (q) => q.eq("phone", phone).gt("createdAt", now - HOUR_MS))
      .collect();
    const last = recent[recent.length - 1];
    const reuseLast = last !== undefined && now - last.createdAt < RESEND_AFTER_MS && isOpen(last, now);
    if (!reuseLast) {
      if (recent.length >= MAX_CODES_PER_HOUR) throw appError("DEMASIADOS_CODIGOS");
      for (const row of recent) {
        if (isOpen(row, now)) await ctx.db.patch(row._id, { usedAt: now });
      }
      await ctx.db.insert("sms_codes", {
        phone,
        codeHash: await hashCode(phone, newCode()),
        createdAt: now,
        expiresAt: now + CODE_TTL_MS,
        attempts: 0,
      });
    }
    const user = await userByPhone(ctx, phone);
    return {
      isNewUser: user === null,
      resendAfterMs: RESEND_AFTER_MS,
      ...(sms === "static" ? { demoCode: smsStaticCode() } : {}),
    };
  },
});

/**
 * Checks the code. Wrong codes are returned as values, not thrown, so the attempt counter
 * persists. A known phone gets a session; a new phone gets a sign-up token for the name step.
 */
export const verifyCode = mutation({
  args: { phone: v.string(), code: v.string(), deviceLabel: v.optional(v.string()) },
  handler: async (ctx, args) => {
    const now = Date.now();
    const phone = normalizePhone(args.phone);
    const row = isValidPhone(phone)
      ? await ctx.db
          .query("sms_codes")
          .withIndex("by_phone", (q) => q.eq("phone", phone))
          .order("desc")
          .first()
      : null;
    if (!row || !isOpen(row, now)) return { ok: false as const, reason: "CODIGO_VENCIDO" as const };

    const matches =
      isCodeShaped(args.code) && constantTimeEqual(await hashCode(phone, args.code), row.codeHash);
    if (!matches) {
      const attempts = row.attempts + 1;
      await ctx.db.patch(row._id, { attempts });
      if (attempts >= MAX_CODE_ATTEMPTS) return { ok: false as const, reason: "CODIGO_VENCIDO" as const };
      return {
        ok: false as const,
        reason: "CODIGO_INCORRECTO" as const,
        attemptsLeft: MAX_CODE_ATTEMPTS - attempts,
      };
    }

    const user = await userByPhone(ctx, phone);
    if (user) {
      await ctx.db.patch(row._id, { verifiedAt: now, usedAt: now });
      const sessionToken = await createSession(ctx, user._id, args.deviceLabel);
      return { ok: true as const, status: "signedIn" as const, sessionToken, user: publicUser(user) };
    }
    const signupToken = newSessionToken();
    await ctx.db.patch(row._id, { verifiedAt: now, signupTokenHash: await sha256Hex(signupToken) });
    return { ok: true as const, status: "needsName" as const, signupToken };
  },
});

/** Creates the account for a phone that just passed `verifyCode`, then signs it in. */
export const completeSignUp = mutation({
  args: { signupToken: v.string(), name: v.string(), deviceLabel: v.optional(v.string()) },
  handler: async (ctx, args) => {
    const name = args.name.trim();
    if (!name || name.length > 120) throw appError("DATOS_INVALIDOS");
    const now = Date.now();
    const tokenHash = await sha256Hex(args.signupToken);
    const row = args.signupToken
      ? await ctx.db
          .query("sms_codes")
          .withIndex("by_signup_token", (q) => q.eq("signupTokenHash", tokenHash))
          .unique()
      : null;
    if (!row || row.usedAt !== undefined || row.verifiedAt === undefined || row.verifiedAt + SIGNUP_TTL_MS <= now) {
      throw appError("CODIGO_VENCIDO");
    }
    if (await userByPhone(ctx, row.phone)) throw appError("TELEFONO_REGISTRADO");

    const userId = await ctx.db.insert("users", { phone: row.phone, name, createdAt: now });
    await ctx.db.patch(row._id, { usedAt: now });
    const tenantRows = await ctx.db
      .query("tenants")
      .withIndex("by_phone", (q) => q.eq("phone", row.phone))
      .collect();
    for (const tenant of tenantRows) {
      if (tenant.userId === undefined) await ctx.db.patch(tenant._id, { userId });
    }
    const sessionToken = await createSession(ctx, userId, args.deviceLabel);
    const user = (await ctx.db.get(userId))!;
    return { sessionToken, user: publicUser(user) };
  },
});

/**
 * The seeded demo cast for the app's "¿Con qué cuenta entras?" picker: landlords first, then
 * tenants, in seed order. Empty unless SMS runs in static mode, which prod never does: there anyone
 * who knows a phone can already sign in with the fixed code, so listing the cast reveals nothing a
 * demo viewer couldn't do. Only users with `seeded: true` are listed, never real sign-ups.
 */
export const demoAccounts = query({
  args: {},
  handler: async (ctx) => {
    if (smsMode() !== "static") return [];
    const users = await ctx.db
      .query("users")
      .withIndex("by_seeded", (q) => q.eq("seeded", true))
      .collect();
    const accounts = [];
    for (const user of users) {
      const collected = (
        await ctx.db
          .query("leases")
          .withIndex("by_landlord", (q) => q.eq("landlordId", user._id))
          .collect()
      ).filter((l) => l.status === "active").length;
      const paidUnits: string[] = [];
      const tenantRows = await ctx.db
        .query("tenants")
        .withIndex("by_user", (q) => q.eq("userId", user._id))
        .collect();
      for (const tenant of tenantRows) {
        const leases = await ctx.db
          .query("leases")
          .withIndex("by_tenant", (q) => q.eq("tenantId", tenant._id))
          .collect();
        for (const lease of leases) {
          if (lease.status !== "active") continue;
          const unit = await ctx.db.get(lease.unitId);
          if (unit) paidUnits.push(unit.label);
        }
      }
      const role: DemoRole = collected > 0 ? "arrendador" : paidUnits.length > 0 ? "inquilino" : "sin_rentas";
      const detail =
        role === "arrendador"
          ? `${demoRoleTitle(user.name, role)} · ${collected} ${collected === 1 ? "renta" : "rentas"}`
          : role === "inquilino"
            ? `${demoRoleTitle(user.name, role)} · ${paidUnits.join(", ")}`
            : "Sin rentas";
      accounts.push({ name: user.name, phone: user.phone, role, detail });
    }
    const order: Record<DemoRole, number> = { arrendador: 0, inquilino: 1, sin_rentas: 2 };
    // Array.prototype.sort is stable, so seed order (Ana first) holds within a role.
    return accounts.sort((a, b) => order[a.role] - order[b.role]);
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

/**
 * Called by the app on launch and when it returns to the foreground: queries can't write, so this is
 * what keeps a daily reader signed in. Writes at most once a day per session.
 */
export const renewSession = mutation({
  args: { sessionToken: v.string() },
  handler: async (ctx, { sessionToken }) => ({ expiresAt: await renewSessionFor(ctx, sessionToken) }),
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
    const sent = await ctx.db
      .query("invites")
      .withIndex("by_from", (q) => q.eq("fromUserId", user._id))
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
      // Invites the caller sent to a landlord: any at all keeps "Invitaciones enviadas" in Cuenta, and a
      // pending one (not answered, revoked or expired) keeps Inicio off the first-run choices.
      sentInvitesTotal: sent.length,
      sentInvitesPending: sent.filter((i) => i.status === "pending" && i.expiresAt > now).length,
      // The app shows "Simular pago" on pending requests while this deployment runs fake Pey.
      fakePey: peyMode() === "fake",
      // The server's date (Mexico City, or the demo date): the app's "today" for every date it shows or sends.
      today: await storedToday(ctx),
    };
  },
});

