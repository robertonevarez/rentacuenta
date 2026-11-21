import type { Doc } from "../_generated/dataModel";
import type { MutationCtx, QueryCtx } from "../_generated/server";
import { sha256Hex } from "./crypto";
import { appError } from "./errors";

export const SESSION_TTL_MS = 180 * 86_400_000;
const TOUCH_INTERVAL_MS = 86_400_000;

async function findSession(ctx: QueryCtx, sessionToken: string) {
  if (!sessionToken) return null;
  const tokenHash = await sha256Hex(sessionToken);
  const session = await ctx.db
    .query("sessions")
    .withIndex("by_token_hash", (q) => q.eq("tokenHash", tokenHash))
    .unique();
  if (!session || session.expiresAt <= Date.now()) return null;
  const user = await ctx.db.get(session.userId);
  if (!user) return null;
  return { session, user };
}

export async function requireUser(ctx: QueryCtx, sessionToken: string): Promise<Doc<"users">> {
  const found = await findSession(ctx, sessionToken);
  if (!found) throw appError("NO_AUTORIZADO");
  return found.user;
}

/**
 * Sliding expiry: a session used again gets a fresh 180 days. Written at most once a day, so the
 * renewal costs one write per active day, not one per call.
 */
async function renewSession(ctx: MutationCtx, session: Doc<"sessions">, now: number): Promise<number> {
  if (now - session.lastUsedAt <= TOUCH_INTERVAL_MS) return session.expiresAt;
  const expiresAt = now + SESSION_TTL_MS;
  await ctx.db.patch(session._id, { lastUsedAt: now, expiresAt });
  return expiresAt;
}

/** Mutation variant that also renews the session (see renewSession). */
export async function requireUserForWrite(
  ctx: MutationCtx,
  sessionToken: string,
): Promise<Doc<"users">> {
  const found = await findSession(ctx, sessionToken);
  if (!found) throw appError("NO_AUTORIZADO");
  await renewSession(ctx, found.session, Date.now());
  return found.user;
}

/** Renews the session and returns its expiry; for app launches that only read. */
export async function renewSessionFor(ctx: MutationCtx, sessionToken: string): Promise<number> {
  const found = await findSession(ctx, sessionToken);
  if (!found) throw appError("NO_AUTORIZADO");
  return await renewSession(ctx, found.session, Date.now());
}

export function assertOwned<T extends { landlordId: Doc<"users">["_id"] }>(
  doc: T | null,
  user: Doc<"users">,
): T {
  if (!doc || doc.landlordId !== user._id) throw appError("NO_ENCONTRADO");
  return doc;
}
