import { v } from "convex/values";
import { internalMutation, internalQuery } from "./_generated/server";
import { appError } from "./lib/errors";
import { isValidPhone, normalizePhone } from "./lib/validation";

export const add = internalMutation({
  args: { phone: v.string(), label: v.string() },
  handler: async (ctx, args) => {
    const phone = normalizePhone(args.phone);
    if (!isValidPhone(phone)) throw appError("TELEFONO_INVALIDO");
    const existing = await ctx.db
      .query("allowed_phones")
      .withIndex("by_phone", (q) => q.eq("phone", phone))
      .first();
    if (existing) {
      await ctx.db.patch(existing._id, { label: args.label });
      return existing._id;
    }
    return await ctx.db.insert("allowed_phones", { phone, label: args.label, addedAt: Date.now() });
  },
});

export const remove = internalMutation({
  args: { phone: v.string() },
  handler: async (ctx, args) => {
    const phone = normalizePhone(args.phone);
    const rows = await ctx.db
      .query("allowed_phones")
      .withIndex("by_phone", (q) => q.eq("phone", phone))
      .collect();
    for (const row of rows) await ctx.db.delete(row._id);
    return rows.length;
  },
});

export const list = internalQuery({
  args: {},
  handler: async (ctx) => {
    const rows = await ctx.db.query("allowed_phones").collect();
    return rows.map((r) => ({ phone: r.phone, label: r.label, addedAt: r.addedAt }));
  },
});
