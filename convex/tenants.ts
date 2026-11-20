import { v } from "convex/values";
import type { Id } from "./_generated/dataModel";
import { mutation, query } from "./_generated/server";
import { assertOwned, requireUser, requireUserForWrite } from "./lib/auth";
import { appError } from "./lib/errors";
import { isValidPhone, normalizePhone } from "./lib/validation";

export const list = query({
  args: { sessionToken: v.string() },
  handler: async (ctx, { sessionToken }) => {
    const user = await requireUser(ctx, sessionToken);
    const tenants = await ctx.db
      .query("tenants")
      .withIndex("by_landlord", (q) => q.eq("landlordId", user._id))
      .collect();
    const leases = await ctx.db
      .query("leases")
      .withIndex("by_landlord", (q) => q.eq("landlordId", user._id))
      .collect();
    return tenants
      .map((t) => ({
        _id: t._id,
        name: t.name,
        phone: t.phone,
        hasAccount: t.userId !== undefined,
        activeLeaseIds: leases.filter((l) => l.tenantId === t._id && l.status === "active").map((l) => l._id),
        createdAt: t.createdAt,
      }))
      .sort((a, b) => a.name.localeCompare(b.name, "es"));
  },
});

/**
 * Edits the landlord's record of a tenant. A new celular is checked like `create`, and the row is
 * re-linked to the account with that celular (or to none), so the old number's owner stops seeing
 * this rental and the new one starts.
 */
export const update = mutation({
  args: { sessionToken: v.string(), tenantId: v.id("tenants"), name: v.optional(v.string()), phone: v.optional(v.string()) },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const tenant = assertOwned(await ctx.db.get(args.tenantId), user);
    const patch: { name?: string; phone?: string; userId?: Id<"users"> } = {};
    if (args.name !== undefined) {
      const name = args.name.trim();
      if (!name || name.length > 120) throw appError("DATOS_INVALIDOS");
      patch.name = name;
    }
    if (args.phone !== undefined) {
      const phone = normalizePhone(args.phone);
      if (!isValidPhone(phone)) throw appError("TELEFONO_INVALIDO");
      if (phone === user.phone) throw appError("TELEFONO_PROPIO");
      if (phone !== tenant.phone) {
        const samePhone = await ctx.db
          .query("tenants")
          .withIndex("by_phone", (q) => q.eq("phone", phone))
          .collect();
        if (samePhone.some((t) => t.landlordId === user._id)) throw appError("INQUILINO_EXISTE");
        const owner = await ctx.db
          .query("users")
          .withIndex("by_phone", (q) => q.eq("phone", phone))
          .unique();
        patch.phone = phone;
        patch.userId = owner?._id;
      }
    }
    await ctx.db.patch(tenant._id, patch);
    return null;
  },
});

export const create = mutation({
  args: { sessionToken: v.string(), name: v.string(), phone: v.string() },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const name = args.name.trim();
    const phone = normalizePhone(args.phone);
    if (!name || name.length > 120) throw appError("DATOS_INVALIDOS");
    if (!isValidPhone(phone)) throw appError("TELEFONO_INVALIDO");
    if (phone === user.phone) throw appError("TELEFONO_PROPIO");
    const samePhone = await ctx.db
      .query("tenants")
      .withIndex("by_phone", (q) => q.eq("phone", phone))
      .collect();
    if (samePhone.some((t) => t.landlordId === user._id)) throw appError("INQUILINO_EXISTE");
    const existingUser = await ctx.db
      .query("users")
      .withIndex("by_phone", (q) => q.eq("phone", phone))
      .unique();
    return await ctx.db.insert("tenants", {
      landlordId: user._id,
      name,
      phone,
      userId: existingUser?._id,
      createdAt: Date.now(),
    });
  },
});
