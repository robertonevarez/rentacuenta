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

/** Mutation variant that also refreshes `lastUsedAt` at most once a day. */
export async function requireUserForWrite(
  ctx: MutationCtx,
  sessionToken: string,
): Promise<Doc<"users">> {
  const found = await findSession(ctx, sessionToken);
  if (!found) throw appError("NO_AUTORIZADO");
  const now = Date.now();
  if (now - found.session.lastUsedAt > TOUCH_INTERVAL_MS) {
    await ctx.db.patch(found.session._id, { lastUsedAt: now });
  }
  return found.user;
}

export function assertOwned<T extends { landlordId: Doc<"users">["_id"] }>(
  doc: T | null,
  user: Doc<"users">,
): T {
  if (!doc || doc.landlordId !== user._id) throw appError("NO_ENCONTRADO");
  return doc;
}
