import { v } from "convex/values";
import { mutation, query } from "./_generated/server";
import { requireUser, requireUserForWrite } from "./lib/auth";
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

export const create = mutation({
  args: { sessionToken: v.string(), name: v.string(), phone: v.string() },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const name = args.name.trim();
    const phone = normalizePhone(args.phone);
    if (!name || name.length > 120) throw appError("DATOS_INVALIDOS");
    if (!isValidPhone(phone)) throw appError("TELEFONO_INVALIDO");
    if (phone === user.phone) throw appError("DATOS_INVALIDOS");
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
