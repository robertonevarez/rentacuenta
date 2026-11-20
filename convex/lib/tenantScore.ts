import type { Id } from "../_generated/dataModel";
import type { QueryCtx } from "../_generated/server";
import { computeScore } from "./score";

/**
 * The score of one tenant user: every charge of every tenant row linked to the user, across
 * landlords and including ended leases. Only score.mine and reports.* may import this module.
 */
export async function scoreForUser(ctx: QueryCtx, userId: Id<"users">, today: string) {
  const tenantRows = await ctx.db
    .query("tenants")
    .withIndex("by_user", (q) => q.eq("userId", userId))
    .collect();
  const charges = [];
  for (const tenant of tenantRows) {
    charges.push(
      ...(await ctx.db
        .query("charges")
        .withIndex("by_tenant", (q) => q.eq("tenantId", tenant._id))
        .collect()),
    );
  }
  return { hasRentals: tenantRows.length > 0, ...computeScore(charges, today) };
}
