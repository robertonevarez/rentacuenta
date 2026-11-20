import { v } from "convex/values";
import type { Id } from "./_generated/dataModel";
import { mutation, query } from "./_generated/server";
import { storedToday } from "./lib/appState";
import { requireUser, requireUserForWrite } from "./lib/auth";
import { newUrlToken } from "./lib/crypto";
import { publicWebUrl } from "./lib/env";
import { appError } from "./lib/errors";
import { shareLinkStatus } from "./lib/links";
import { scoreForUser } from "./lib/tenantScore";

export const SHARE_LINK_TTL_MS = 30 * 86_400_000;

/** Bump the version whenever the text changes; each link stores the version the tenant agreed to. */
export const SHARE_CONSENT_TEXT_VERSION = "2026-11-21";
export const SHARE_CONSENT_TEXT =
  "Autorizo que quien tenga este enlace vea mi nombre, mi puntaje de renta y mis pagos verificados con CoDi durante 30 días. No se comparten mi celular, mi dirección ni los datos de mi arrendador. Puedo desactivar el enlace cuando quiera.";

function reportUrl(token: string): string {
  return `${publicWebUrl()}/r/${token}`;
}

/** The consent text the app shows before `create`, and its version. */
export const consent = query({
  args: {},
  handler: async () => ({ version: SHARE_CONSENT_TEXT_VERSION, text: SHARE_CONSENT_TEXT }),
});

/**
 * "Compartir con un banco o una financiera": a 30-day lender link. The tenant consents every time;
 * a link is refused until at least one month counts toward the score.
 */
export const create = mutation({
  args: { sessionToken: v.string(), consent: v.boolean(), label: v.optional(v.string()) },
  handler: async (ctx, args): Promise<{ shareLinkId: Id<"share_links">; token: string; url: string; expiresAt: number }> => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    if (args.consent !== true) throw appError("CONSENTIMIENTO_REQUERIDO");
    const label = args.label?.trim() || undefined;
    if (label && label.length > 60) throw appError("DATOS_INVALIDOS");
    const { score } = await scoreForUser(ctx, user._id, await storedToday(ctx));
    if (score === null) throw appError("SIN_HISTORIAL");
    const now = Date.now();
    const token = newUrlToken();
    const expiresAt = now + SHARE_LINK_TTL_MS;
    const shareLinkId = await ctx.db.insert("share_links", {
      tenantUserId: user._id,
      token,
      label,
      consentAt: now,
      consentTextVersion: SHARE_CONSENT_TEXT_VERSION,
      createdAt: now,
      expiresAt,
      viewCount: 0,
    });
    return { shareLinkId, token, url: reportUrl(token), expiresAt };
  },
});

/** The signed-in tenant's lender links, newest first, with their computed status. */
export const listMine = query({
  args: { sessionToken: v.string() },
  handler: async (ctx, { sessionToken }) => {
    const user = await requireUser(ctx, sessionToken);
    const links = await ctx.db
      .query("share_links")
      .withIndex("by_tenant_user", (q) => q.eq("tenantUserId", user._id))
      .order("desc")
      .collect();
    const now = Date.now();
    return links.map((link) => ({
      _id: link._id,
      label: link.label,
      token: link.token,
      url: reportUrl(link.token),
      status: shareLinkStatus(link, now),
      createdAt: link.createdAt,
      expiresAt: link.expiresAt,
      revokedAt: link.revokedAt,
      viewCount: link.viewCount,
      lastViewedAt: link.lastViewedAt,
    }));
  },
});

/** Turns a lender link off for good. Revoking an already revoked link is a no-op. */
export const revoke = mutation({
  args: { sessionToken: v.string(), shareLinkId: v.id("share_links") },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const link = await ctx.db.get(args.shareLinkId);
    if (!link || link.tenantUserId !== user._id) throw appError("NO_ENCONTRADO");
    if (link.revokedAt === undefined) await ctx.db.patch(link._id, { revokedAt: Date.now() });
    return null;
  },
});
