import { v } from "convex/values";
import { mutation, query } from "./_generated/server";
import { assertOwned, requireUser, requireUserForWrite } from "./lib/auth";
import { appError } from "./lib/errors";

function cleanLabel(label: string): string {
  const trimmed = label.trim();
  if (!trimmed || trimmed.length > 80) throw appError("DATOS_INVALIDOS");
  return trimmed;
}

function cleanAddress(address: string | undefined): string | undefined {
  const trimmed = address?.trim();
  if (trimmed && trimmed.length > 300) throw appError("DATOS_INVALIDOS");
  return trimmed || undefined;
}

export const list = query({
  args: { sessionToken: v.string(), includeArchived: v.optional(v.boolean()) },
  handler: async (ctx, args) => {
    const user = await requireUser(ctx, args.sessionToken);
    const units = await ctx.db
      .query("units")
      .withIndex("by_landlord", (q) => q.eq("landlordId", user._id))
      .collect();
    const leases = await ctx.db
      .query("leases")
      .withIndex("by_landlord", (q) => q.eq("landlordId", user._id))
      .collect();
    return units
      .filter((u) => args.includeArchived || u.archivedAt === undefined)
      .map((u) => {
        const lease = leases.find((l) => l.unitId === u._id && l.status === "active");
        return {
          _id: u._id,
          label: u.label,
          address: u.address,
          archivedAt: u.archivedAt,
          activeLeaseId: lease?._id ?? null,
          createdAt: u.createdAt,
        };
      })
      .sort((a, b) => a.label.localeCompare(b.label, "es"));
  },
});

export const create = mutation({
  args: { sessionToken: v.string(), label: v.string(), address: v.optional(v.string()) },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    return await ctx.db.insert("units", {
      landlordId: user._id,
      label: cleanLabel(args.label),
      address: cleanAddress(args.address),
      createdAt: Date.now(),
    });
  },
});

export const update = mutation({
  args: {
    sessionToken: v.string(),
    unitId: v.id("units"),
    label: v.optional(v.string()),
    address: v.optional(v.string()),
  },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    assertOwned(await ctx.db.get(args.unitId), user);
    await ctx.db.patch(args.unitId, {
      ...(args.label !== undefined ? { label: cleanLabel(args.label) } : {}),
      ...(args.address !== undefined ? { address: cleanAddress(args.address) } : {}),
    });
    return null;
  },
});

export const archive = mutation({
  args: { sessionToken: v.string(), unitId: v.id("units") },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const unit = assertOwned(await ctx.db.get(args.unitId), user);
    const leases = await ctx.db
      .query("leases")
      .withIndex("by_landlord", (q) => q.eq("landlordId", user._id))
      .collect();
    if (leases.some((l) => l.unitId === unit._id && l.status === "active")) {
      throw appError("UNIDAD_OCUPADA");
    }
    if (unit.archivedAt === undefined) await ctx.db.patch(unit._id, { archivedAt: Date.now() });
    return null;
  },
});
