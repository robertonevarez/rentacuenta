"""Port of convex/tenantLinks.ts."""

from __future__ import annotations

from rc import v
from rc.lib.auth import assert_owned, require_user, require_user_for_write
from rc.lib.crypto import new_url_token
from rc.lib.env import public_web_url
from rc.lib.links import revoke_lease_links
from rc.runtime import mutation, query


def _link_url(link: dict) -> dict:
    return {"token": link["token"], "url": f"{public_web_url()}/t/{link['token']}", "createdAt": link["createdAt"]}


@query("tenantLinks:getForLease", args={"sessionToken": v.string(), "leaseId": v.id("leases")})
def get_for_lease(ctx, args):
    user = require_user(ctx, args["sessionToken"])
    lease = assert_owned(ctx.db.get(args["leaseId"]), user)
    links = ctx.db.query("tenant_links").with_index("by_tenant", lease["tenantId"]).collect()
    active = next((l for l in links if l["leaseId"] == lease["_id"] and l.get("revokedAt") is None), None)
    return _link_url(active) if active else None


@mutation("tenantLinks:regenerate", args={"sessionToken": v.string(), "leaseId": v.id("leases")})
def regenerate(ctx, args):
    user = require_user_for_write(ctx, args["sessionToken"])
    lease = assert_owned(ctx.db.get(args["leaseId"]), user)
    now = ctx.now()
    revoke_lease_links(ctx, lease, now)
    link_id = ctx.db.insert(
        "tenant_links",
        {
            "tenantId": lease["tenantId"],
            "leaseId": lease["_id"],
            "token": new_url_token(),
            "createdByUserId": user["_id"],
            "createdAt": now,
        },
    )
    return _link_url(ctx.db.get(link_id))
