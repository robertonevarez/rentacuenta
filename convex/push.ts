import { v } from "convex/values";
import { internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import { internalAction, internalMutation, internalQuery, mutation } from "./_generated/server";
import { apnsConfig, deliverNotification, isDeviceToken, type ApnsSender } from "./lib/apns";
import { requireUserForWrite } from "./lib/auth";
import { appEnv } from "./lib/env";
import { appError } from "./lib/errors";
import { queueNotification } from "./lib/notifications";
import { pushEnvironment } from "./schema";

/**
 * Saves this device's APNs token for the signed-in person. A token already saved moves to them
 * (the phone changed hands or accounts), so a device only ever gets one person's notifications.
 */
export const register = mutation({
  args: { sessionToken: v.string(), token: v.string(), environment: pushEnvironment },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const token = args.token.trim().toLowerCase();
    if (!isDeviceToken(token)) throw appError("DATOS_INVALIDOS");
    const now = Date.now();
    const existing = await ctx.db
      .query("push_tokens")
      .withIndex("by_token", (q) => q.eq("token", token))
      .collect();
    const [keep, ...duplicates] = existing;
    for (const row of duplicates) await ctx.db.delete(row._id);
    if (keep) {
      await ctx.db.patch(keep._id, { userId: user._id, environment: args.environment, updatedAt: now });
    } else {
      await ctx.db.insert("push_tokens", {
        userId: user._id,
        token,
        environment: args.environment,
        createdAt: now,
        updatedAt: now,
      });
    }
    return null;
  },
});

/** Forgets this device's token for the signed-in person (logout). Another person's row is left alone. */
export const unregister = mutation({
  args: { sessionToken: v.string(), token: v.string() },
  handler: async (ctx, args) => {
    const user = await requireUserForWrite(ctx, args.sessionToken);
    const token = args.token.trim().toLowerCase();
    const rows = await ctx.db
      .query("push_tokens")
      .withIndex("by_token", (q) => q.eq("token", token))
      .collect();
    for (const row of rows) {
      if (row.userId === user._id) await ctx.db.delete(row._id);
    }
    return null;
  },
});

/** What a delivery needs: the copy, the recipient's tokens for `environment`, and why it went stale. */
export const loadDelivery = internalQuery({
  args: { notificationId: v.id("notifications"), environment: pushEnvironment },
  handler: async (ctx, { notificationId, environment }) => {
    const notification = await ctx.db.get(notificationId);
    if (!notification || notification.status !== "queued") return null;
    let stale: string | null = null;
    if (notification.chargeId) {
      const charge = await ctx.db.get(notification.chargeId);
      if (!charge) stale = "charge_gone";
      else if ((notification.kind === "due_tomorrow" || notification.kind === "late") && charge.status === "paid") {
        stale = "already_paid";
      } else if (notification.role === "tenant") {
        const [tenant, lease] = await Promise.all([ctx.db.get(charge.tenantId), ctx.db.get(charge.leaseId)]);
        if (tenant?.userId !== notification.userId) stale = "tenant_unlinked";
        else if (notification.kind !== "late" && lease?.status !== "active") stale = "lease_ended";
      }
    }
    const tokens = (
      await ctx.db
        .query("push_tokens")
        .withIndex("by_user", (q) => q.eq("userId", notification.userId))
        .collect()
    )
      .filter((t) => t.environment === environment)
      .map((t) => t.token);
    return {
      stale,
      tokens,
      payload: {
        title: notification.title,
        body: notification.body,
        kind: notification.kind,
        chargeId: notification.chargeId,
        role: notification.role,
      },
    };
  },
});

export const recordDelivery = internalMutation({
  args: {
    notificationId: v.id("notifications"),
    status: v.union(v.literal("sent"), v.literal("fake"), v.literal("failed"), v.literal("skipped")),
    detail: v.optional(v.string()),
    tokenCount: v.optional(v.number()),
    sentCount: v.optional(v.number()),
    deadTokens: v.array(v.string()),
  },
  handler: async (ctx, { notificationId, deadTokens, ...result }) => {
    const notification = await ctx.db.get(notificationId);
    if (!notification) return null;
    await ctx.db.patch(notificationId, { ...result, deliveredAt: Date.now() });
    for (const token of deadTokens) {
      const rows = await ctx.db
        .query("push_tokens")
        .withIndex("by_token", (q) => q.eq("token", token))
        .collect();
      for (const row of rows) {
        if (row.userId === notification.userId) await ctx.db.delete(row._id);
      }
    }
    return null;
  },
});

/**
 * Delivers a queued notification. APNs needs HTTP/2, so live sends cross into the Node action
 * `apns:send`; without the APNS_* settings nothing is sent and the row is marked "fake".
 */
export const deliver = internalAction({
  args: { notificationId: v.id("notifications") },
  handler: async (ctx, { notificationId }): Promise<string> => {
    const sender: ApnsSender | null = apnsConfig()
      ? async (tokens, payload) => await ctx.runAction(internal.apns.send, { tokens, payload })
      : null;
    return await deliverNotification(ctx, notificationId, sender);
  },
});

/**
 * Dev only: queues a test notification to every device of `userId` (or of the user with `phone`).
 * `npx convex run push:sendTest '{"phone":"5512345678"}'`, then `push:recent` to see the outcome.
 */
export const sendTest = internalMutation({
  args: {
    userId: v.optional(v.id("users")),
    phone: v.optional(v.string()),
    title: v.optional(v.string()),
    body: v.optional(v.string()),
  },
  handler: async (ctx, args): Promise<{ notificationId: Id<"notifications"> | null; reason?: string }> => {
    if (appEnv() !== "dev") throw new Error("push:sendTest only runs on the dev deployment");
    const phone = args.phone;
    const user = args.userId
      ? await ctx.db.get(args.userId)
      : phone
        ? await ctx.db
            .query("users")
            .withIndex("by_phone", (q) => q.eq("phone", phone))
            .first()
        : null;
    if (!user) return { notificationId: null, reason: "user_not_found" };
    const notificationId = await queueNotification(ctx, {
      kind: "test",
      userId: user._id,
      copy: { title: args.title ?? "Avisos activados", body: args.body ?? "Así te llegarán los avisos de rentacuenta." },
    });
    return notificationId ? { notificationId } : { notificationId: null, reason: "no_tokens" };
  },
});

/** Internal only: the newest notifications (all, or one person's) with their delivery outcome. */
export const recent = internalQuery({
  args: { userId: v.optional(v.id("users")), limit: v.optional(v.number()) },
  handler: async (ctx, { userId, limit }) => {
    const take = Math.min(Math.max(limit ?? 20, 1), 100);
    const rows = userId
      ? await ctx.db
          .query("notifications")
          .withIndex("by_user", (q) => q.eq("userId", userId))
          .order("desc")
          .take(take)
      : await ctx.db.query("notifications").order("desc").take(take);
    const tokens = userId
      ? await ctx.db
          .query("push_tokens")
          .withIndex("by_user", (q) => q.eq("userId", userId))
          .collect()
      : [];
    return {
      devices: tokens.map((t) => ({ environment: t.environment, updatedAt: t.updatedAt, tokenEnd: t.token.slice(-6) })),
      notifications: rows.map((n) => ({
        _id: n._id,
        kind: n.kind,
        role: n.role,
        title: n.title,
        body: n.body,
        status: n.status,
        detail: n.detail,
        tokenCount: n.tokenCount,
        sentCount: n.sentCount,
        createdAt: n.createdAt,
        deliverAt: n.deliverAt,
        deliveredAt: n.deliveredAt,
      })),
    };
  },
});
