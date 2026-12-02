"""convex/push.ts: device tokens and notification delivery. The APNs sender is injectable: tests
replace `make_apns_sender` in this module (or call rc.lib.apns.deliver_notification directly);
without APNS_* settings it returns None and the row is recorded as "fake"."""

from __future__ import annotations

from rc import v
from rc.lib.apns import apns_environment, deliver_notification, is_device_token, make_apns_sender
from rc.lib.auth import require_user_for_write
from rc.lib.env import app_env
from rc.lib.notifications import queue_notification
from rc.runtime import app_error, internal_action, internal_mutation, internal_query, mutation

push_environment = v.union(v.literal("development"), v.literal("production"))


@mutation("push:register", args={"sessionToken": v.string(), "token": v.string(), "environment": push_environment})
def register(ctx, args):
    """Saves this device's APNs token for the signed-in person. A token already saved moves to them
    (the phone changed hands or accounts), so a device only ever gets one person's notifications."""
    user = require_user_for_write(ctx, args["sessionToken"])
    token = args["token"].strip().lower()
    if not is_device_token(token):
        raise app_error("DATOS_INVALIDOS")
    now = ctx.now()
    existing = ctx.db.query("push_tokens").with_index("by_token", token).collect()
    keep, duplicates = (existing[0], existing[1:]) if existing else (None, [])
    for row in duplicates:
        ctx.db.delete(row["_id"])
    if keep:
        ctx.db.patch(keep["_id"], {"userId": user["_id"], "environment": args["environment"], "updatedAt": now})
    else:
        ctx.db.insert(
            "push_tokens",
            {
                "userId": user["_id"],
                "token": token,
                "environment": args["environment"],
                "createdAt": now,
                "updatedAt": now,
            },
        )
    return None


@mutation("push:unregister", args={"sessionToken": v.string(), "token": v.string()})
def unregister(ctx, args):
    """Forgets this device's token for the signed-in person (logout). Another person's row is left alone."""
    user = require_user_for_write(ctx, args["sessionToken"])
    token = args["token"].strip().lower()
    for row in ctx.db.query("push_tokens").with_index("by_token", token).collect():
        if row["userId"] == user["_id"]:
            ctx.db.delete(row["_id"])
    return None


@internal_query("push:loadDelivery", args={"notificationId": v.id("notifications"), "environment": push_environment})
def load_delivery(ctx, args):
    """What a delivery needs: the copy, the recipient's tokens for `environment`, and why it went stale."""
    notification = ctx.db.get(args["notificationId"])
    if not notification or notification["status"] != "queued":
        return None
    stale = None
    if notification.get("chargeId"):
        charge = ctx.db.get(notification["chargeId"])
        if not charge:
            stale = "charge_gone"
        elif notification["kind"] in ("due_tomorrow", "late") and charge["status"] == "paid":
            stale = "already_paid"
        elif notification.get("role") == "tenant":
            tenant = ctx.db.get(charge["tenantId"])
            lease = ctx.db.get(charge["leaseId"])
            if (tenant or {}).get("userId") != notification["userId"]:
                stale = "tenant_unlinked"
            elif notification["kind"] != "late" and (lease or {}).get("status") != "active":
                stale = "lease_ended"
    tokens = [
        t["token"]
        for t in ctx.db.query("push_tokens").with_index("by_user", notification["userId"]).collect()
        if t["environment"] == args["environment"]
    ]
    payload = {"title": notification["title"], "body": notification["body"], "kind": notification["kind"]}
    for key in ("chargeId", "role"):
        if notification.get(key) is not None:
            payload[key] = notification[key]
    return {"stale": stale, "tokens": tokens, "payload": payload}


@internal_mutation(
    "push:recordDelivery",
    args={
        "notificationId": v.id("notifications"),
        "status": v.union(v.literal("sent"), v.literal("fake"), v.literal("failed"), v.literal("skipped")),
        "detail": v.optional(v.string()),
        "tokenCount": v.optional(v.number()),
        "sentCount": v.optional(v.number()),
        "deadTokens": v.array(v.string()),
    },
)
def record_delivery(ctx, args):
    notification = ctx.db.get(args["notificationId"])
    if not notification:
        return None
    fields = {k: args[k] for k in ("status", "detail", "tokenCount", "sentCount") if args.get(k) is not None}
    ctx.db.patch(args["notificationId"], {**fields, "deliveredAt": ctx.now()})
    for token in args["deadTokens"]:
        for row in ctx.db.query("push_tokens").with_index("by_token", token).collect():
            if row["userId"] == notification["userId"]:
                ctx.db.delete(row["_id"])
    return None


@internal_action("push:deliver", args={"notificationId": v.id("notifications")})
def deliver(ctx, args):
    """Delivers a queued notification. Without the APNS_* settings nothing is sent and the row is
    marked "fake". Returns "missing" | "skipped" | "fake" | "failed" | "sent"."""
    return deliver_notification(ctx, args["notificationId"], make_apns_sender(), apns_environment())


@internal_mutation(
    "push:sendTest",
    args={
        "userId": v.optional(v.id("users")),
        "phone": v.optional(v.string()),
        "title": v.optional(v.string()),
        "body": v.optional(v.string()),
    },
)
def send_test(ctx, args):
    """Dev only: queues a test notification to every device of `userId` (or of the user with `phone`)."""
    if app_env() != "dev":
        raise RuntimeError("push:sendTest only runs on the dev deployment")
    phone = args.get("phone")
    if args.get("userId"):
        user = ctx.db.get(args["userId"])
    elif phone:
        user = ctx.db.query("users").with_index("by_phone", phone).first()
    else:
        user = None
    if not user:
        return {"notificationId": None, "reason": "user_not_found"}
    notification_id = queue_notification(
        ctx,
        {
            "kind": "test",
            "userId": user["_id"],
            "copy": {
                "title": args.get("title") or "Avisos activados",
                "body": args.get("body") or "Así te llegarán los avisos de rentacuenta.",
            },
        },
    )
    return {"notificationId": notification_id} if notification_id else {"notificationId": None, "reason": "no_tokens"}


@internal_query("push:recent", args={"userId": v.optional(v.id("users")), "limit": v.optional(v.number())})
def recent(ctx, args):
    """Internal only: the newest notifications (all, or one person's) with their delivery outcome."""
    user_id = args.get("userId")
    take = int(min(max(args["limit"] if args.get("limit") is not None else 20, 1), 100))
    if user_id:
        rows = ctx.db.query("notifications").with_index("by_user", user_id).order("desc").take(take)
        tokens = ctx.db.query("push_tokens").with_index("by_user", user_id).collect()
    else:
        rows = ctx.db.query("notifications").order("desc").take(take)
        tokens = []
    notifications = []
    for n in rows:
        row = {k: n[k] for k in ("_id", "kind", "title", "body", "status", "createdAt")}
        for k in ("role", "detail", "tokenCount", "sentCount", "deliverAt", "deliveredAt"):
            if n.get(k) is not None:
                row[k] = n[k]
        notifications.append(row)
    return {
        "devices": [
            {"environment": t["environment"], "updatedAt": t["updatedAt"], "tokenEnd": t["token"][-6:]} for t in tokens
        ],
        "notifications": notifications,
    }
