import type { MutationCtx, QueryCtx } from "../_generated/server";
import { mexicoDate } from "./time";

export async function getState(ctx: QueryCtx, key: string): Promise<string | null> {
  const row = await ctx.db
    .query("app_state")
    .withIndex("by_key", (q) => q.eq("key", key))
    .unique();
  return row?.value ?? null;
}

export async function setState(ctx: MutationCtx, key: string, value: string): Promise<void> {
  const row = await ctx.db
    .query("app_state")
    .withIndex("by_key", (q) => q.eq("key", key))
    .unique();
  const updatedAt = Date.now();
  if (row) await ctx.db.patch(row._id, { value, updatedAt });
  else await ctx.db.insert("app_state", { key, value, updatedAt });
}

/** Stored "today" for queries; falls back to the clock before the first midnight run. */
export async function storedToday(ctx: QueryCtx): Promise<string> {
  return (await getState(ctx, "today")) ?? mexicoDate(Date.now());
}
