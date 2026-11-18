import { v } from "convex/values";
import type { Doc } from "./_generated/dataModel";
import { mutation, query } from "./_generated/server";
import { assertOwned, requireUser, requireUserForWrite } from "./lib/auth";
import { newUrlToken } from "./lib/crypto";
import { publicWebUrl } from "./lib/env";

function linkUrl(link: Doc<"tenant_links">) {
  return { token: link.token, url: `${publicWebUrl()}/t/${link.token}`, createdAt: link.createdAt };
}

export const getForLease = query({
  args: { sessionToken: v.string(), leaseId: v.id("leases") },
  handler: async (ctx, args) => {
    const user = await requireUser(ctx, args.sessionToken);
    const lease = assertOwned(await ctx.db.get(args.leaseId), user);
    const links = await ctx.db
      .query("tenant_links")
      .withIndex("by_tenant", (q) => q.eq("tenantId", lease.tenantId))
      .collect();
    const active = links.find((l) => l.leaseId === lease._id && l.revokedAt === undefined);
    return active ? linkUrl(active) : null;
  },
});

export const regenerate = mutation({
  args: { sessionToken: v.string(), leaseId: v.id("leases") },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const lease = assertOwned(await ctx.db.get(args.leaseId), user);
    const now = Date.now();
    const links = await ctx.db
      .query("tenant_links")
      .withIndex("by_tenant", (q) => q.eq("tenantId", lease.tenantId))
      .collect();
    for (const link of links) {
      if (link.revokedAt === undefined) await ctx.db.patch(link._id, { revokedAt: now });
    }
    const linkId = await ctx.db.insert("tenant_links", {
      tenantId: lease.tenantId,
      leaseId: lease._id,
      token: newUrlToken(),
      createdByUserId: user._id,
      createdAt: now,
    });
    return linkUrl((await ctx.db.get(linkId))!);
  },
});
