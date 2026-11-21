import { v } from "convex/values";
import type { Doc, Id } from "./_generated/dataModel";
import { mutation, query, type QueryCtx } from "./_generated/server";
import { storedToday } from "./lib/appState";
import { requireUser, requireUserForWrite } from "./lib/auth";
import { ensureCharge, leaseCoversPeriod, leaseStartDateFor } from "./lib/charges";
import { newUrlToken } from "./lib/crypto";
import { publicWebUrl } from "./lib/env";
import { appError } from "./lib/errors";
import { createTenantLink, usableAccount, validateTerms } from "./lib/leases";
import { firstName } from "./lib/names";
import { addDays, periodOf } from "./lib/time";
import { isValidPhone, normalizePhone } from "./lib/validation";

/** A tenant invites their landlord by celular; the landlord accepts in the app (docs/architecture.md section 3). */

export const INVITE_TTL_MS = 14 * 86_400_000;
const MAX_START_DAYS_AHEAD = 366;

type InviteStatus = Doc<"invites">["status"];

/** Expiry is computed when read; the midnight job writes it later. */
export function inviteStatus(invite: Doc<"invites">, now: number): InviteStatus {
  return invite.status === "pending" && invite.expiresAt <= now ? "expired" : invite.status;
}

function inviteUrl(token: string): string {
  return `${publicWebUrl()}/i/${token}`;
}

function cleanText(text: string | undefined, max: number): string | undefined {
  const trimmed = text?.trim();
  if (trimmed && trimmed.length > max) throw appError("DATOS_INVALIDOS");
  return trimmed || undefined;
}

/**
 * "Invitar a mi arrendador". The start date must be one a lease could start on today (see
 * leaseStartDateFor) or later, up to a year ahead; acceptance moves it forward if it has passed.
 */
export const create = mutation({
  args: {
    sessionToken: v.string(),
    landlordPhone: v.string(),
    landlordName: v.optional(v.string()),
    unitLabel: v.string(),
    rentCentavos: v.number(),
    dueDay: v.number(),
    startDate: v.string(),
  },
  handler: async (ctx, args): Promise<{ inviteId: Id<"invites">; token: string; url: string; expiresAt: number }> => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const landlordPhone = normalizePhone(args.landlordPhone);
    if (!isValidPhone(landlordPhone)) throw appError("TELEFONO_INVALIDO");
    if (landlordPhone === user.phone) throw appError("TELEFONO_PROPIO");
    const landlordName = cleanText(args.landlordName, 120);
    const unitLabel = cleanText(args.unitLabel, 80);
    if (!unitLabel) throw appError("DATOS_INVALIDOS");
    validateTerms(args.rentCentavos, args.dueDay, args.startDate);
    const today = await storedToday(ctx);
    if (args.startDate < leaseStartDateFor(today, args.dueDay) || args.startDate > addDays(today, MAX_START_DAYS_AHEAD)) {
      throw appError("DATOS_INVALIDOS");
    }
    const now = Date.now();
    const token = newUrlToken();
    const expiresAt = now + INVITE_TTL_MS;
    const inviteId = await ctx.db.insert("invites", {
      fromUserId: user._id,
      landlordPhone,
      landlordName,
      unitLabel,
      rentCentavos: args.rentCentavos,
      dueDay: args.dueDay,
      startDate: args.startDate,
      token,
      status: "pending",
      createdAt: now,
      expiresAt,
    });
    return { inviteId, token, url: inviteUrl(token), expiresAt };
  },
});

/** Invites the signed-in tenant sent, newest first. */
export const listMine = query({
  args: { sessionToken: v.string() },
  handler: async (ctx, { sessionToken }) => {
    const user = await requireUser(ctx, sessionToken);
    const invites = await ctx.db
      .query("invites")
      .withIndex("by_from", (q) => q.eq("fromUserId", user._id))
      .order("desc")
      .collect();
    const now = Date.now();
    return invites.map((invite) => ({
      _id: invite._id,
      landlordPhone: invite.landlordPhone,
      landlordName: invite.landlordName,
      unitLabel: invite.unitLabel,
      rentCentavos: invite.rentCentavos,
      dueDay: invite.dueDay,
      startDate: invite.startDate,
      status: inviteStatus(invite, now),
      token: invite.token,
      url: inviteUrl(invite.token),
      createdAt: invite.createdAt,
      expiresAt: invite.expiresAt,
      respondedAt: invite.respondedAt,
    }));
  },
});

/** Pending, unexpired invites to the signed-in person's celular, newest first. */
export const listForMe = query({
  args: { sessionToken: v.string() },
  handler: async (ctx, { sessionToken }) => {
    const user = await requireUser(ctx, sessionToken);
    const invites = await ctx.db
      .query("invites")
      .withIndex("by_landlord_phone", (q) => q.eq("landlordPhone", user.phone).eq("status", "pending"))
      .collect();
    const now = Date.now();
    const open = invites.filter((i) => inviteStatus(i, now) === "pending").sort((a, b) => b.createdAt - a.createdAt);
    return await Promise.all(
      open.map(async (invite) => {
        const from = await ctx.db.get(invite.fromUserId);
        return {
          _id: invite._id,
          fromName: from?.name ?? "",
          fromPhone: from?.phone ?? "",
          unitLabel: invite.unitLabel,
          rentCentavos: invite.rentCentavos,
          dueDay: invite.dueDay,
          startDate: invite.startDate,
          createdAt: invite.createdAt,
          expiresAt: invite.expiresAt,
        };
      }),
    );
  },
});

/** The invite when it is addressed to `user` and still pending. */
async function openInviteFor(ctx: QueryCtx, inviteId: Id<"invites">, user: Doc<"users">) {
  const invite = await ctx.db.get(inviteId);
  if (!invite || invite.landlordPhone !== user.phone) throw appError("NO_ENCONTRADO");
  if (inviteStatus(invite, Date.now()) !== "pending") throw appError("INVITACION_NO_DISPONIBLE");
  return invite;
}

/**
 * The landlord accepts: in one transaction it creates the unit, the tenant row (or reuses the
 * landlord's row with the inviter's celular) linked to the inviter, the lease, its tenant link and
 * this month's charge when the lease covers it. The start date follows leases.create: never before
 * the earliest start allowed today.
 */
export const accept = mutation({
  args: { sessionToken: v.string(), inviteId: v.id("invites"), bankAccountId: v.id("bank_accounts") },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const invite = await openInviteFor(ctx, args.inviteId, user);
    const inviter = await ctx.db.get(invite.fromUserId);
    if (!inviter) throw appError("INVITACION_NO_DISPONIBLE");
    if (inviter.phone === user.phone) throw appError("TELEFONO_PROPIO");
    await usableAccount(ctx, user, args.bankAccountId, invite.rentCentavos);
    const today = await storedToday(ctx);
    const earliest = leaseStartDateFor(today, invite.dueDay);
    const startDate = invite.startDate > earliest ? invite.startDate : earliest;
    validateTerms(invite.rentCentavos, invite.dueDay, startDate);

    const now = Date.now();
    const unitId = await ctx.db.insert("units", { landlordId: user._id, label: invite.unitLabel, createdAt: now });
    const existing = (
      await ctx.db
        .query("tenants")
        .withIndex("by_phone", (q) => q.eq("phone", inviter.phone))
        .collect()
    ).find((t) => t.landlordId === user._id);
    let tenantId: Id<"tenants">;
    if (existing) {
      tenantId = existing._id;
      if (existing.userId !== inviter._id) await ctx.db.patch(existing._id, { userId: inviter._id });
    } else {
      tenantId = await ctx.db.insert("tenants", {
        landlordId: user._id,
        name: inviter.name,
        phone: inviter.phone,
        userId: inviter._id,
        createdAt: now,
      });
    }
    const leaseId = await ctx.db.insert("leases", {
      landlordId: user._id,
      unitId,
      tenantId,
      bankAccountId: args.bankAccountId,
      rentCentavos: invite.rentCentavos,
      dueDay: invite.dueDay,
      startDate,
      status: "active",
      createdFrom: "invite",
    });
    const lease = (await ctx.db.get(leaseId))!;
    await createTenantLink(ctx, lease, user._id);
    const period = periodOf(today);
    if (leaseCoversPeriod(lease, period)) await ensureCharge(ctx, lease, period);
    await ctx.db.patch(invite._id, {
      status: "accepted",
      acceptedByUserId: user._id,
      leaseId,
      respondedAt: now,
    });
    return { leaseId, unitId, tenantId };
  },
});

export const decline = mutation({
  args: { sessionToken: v.string(), inviteId: v.id("invites") },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const invite = await openInviteFor(ctx, args.inviteId, user);
    await ctx.db.patch(invite._id, { status: "declined", respondedAt: Date.now() });
    return null;
  },
});

/** The tenant withdraws a pending invite. Revoking an already revoked invite is a no-op. */
export const revoke = mutation({
  args: { sessionToken: v.string(), inviteId: v.id("invites") },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const invite = await ctx.db.get(args.inviteId);
    if (!invite || invite.fromUserId !== user._id) throw appError("NO_ENCONTRADO");
    const status = inviteStatus(invite, Date.now());
    if (status === "revoked") return null;
    if (status !== "pending") throw appError("INVITACION_NO_DISPONIBLE");
    await ctx.db.patch(invite._id, { status: "revoked", respondedAt: Date.now() });
    return null;
  },
});

/**
 * `/i/[token]`: who invited and for which property. Unknown, revoked and expired invites all read
 * `{ status: "unavailable" }`.
 */
export const getPublic = query({
  args: { token: v.string() },
  handler: async (ctx, { token }) => {
    const invite = token
      ? await ctx.db
          .query("invites")
          .withIndex("by_token", (q) => q.eq("token", token))
          .unique()
      : null;
    const status = invite ? inviteStatus(invite, Date.now()) : null;
    if (!invite || status === null || status === "revoked" || status === "expired") {
      return { status: "unavailable" as const };
    }
    const from = await ctx.db.get(invite.fromUserId);
    return {
      status,
      fromFirstName: firstName(from?.name),
      unitLabel: invite.unitLabel,
      expiresAt: invite.expiresAt,
    };
  },
});
