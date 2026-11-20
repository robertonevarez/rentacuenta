import type { Doc } from "../_generated/dataModel";
import type { MutationCtx } from "../_generated/server";

export type ShareLinkStatus = "active" | "expired" | "revoked";

/** Expiry is computed when read; nothing is written when a lender link passes its 30 days. */
export function shareLinkStatus(link: Doc<"share_links">, now: number): ShareLinkStatus {
  if (link.revokedAt !== undefined) return "revoked";
  return link.expiresAt <= now ? "expired" : "active";
}

/** Revokes the open tenant links of one lease; the tenant's links for other leases stay valid. */
export async function revokeLeaseLinks(ctx: MutationCtx, lease: Doc<"leases">, now = Date.now()): Promise<void> {
  const links = await ctx.db
    .query("tenant_links")
    .withIndex("by_tenant", (q) => q.eq("tenantId", lease.tenantId))
    .collect();
  for (const link of links) {
    if (link.leaseId === lease._id && link.revokedAt === undefined) {
      await ctx.db.patch(link._id, { revokedAt: now });
    }
  }
}
