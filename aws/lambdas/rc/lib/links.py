"""Share and tenant link helpers (convex/lib/links.ts)."""

from __future__ import annotations


def share_link_status(link: dict, now: float) -> str:
    """"active" | "expired" | "revoked". Expiry is computed when read; nothing is written when a
    lender link passes its 30 days."""
    if link.get("revokedAt") is not None:
        return "revoked"
    return "expired" if link["expiresAt"] <= now else "active"


def revoke_lease_links(ctx, lease: dict, now: float | None = None) -> None:
    """Revokes the open tenant links of one lease; the tenant's links for other leases stay valid."""
    if now is None:
        now = ctx.now()
    links = ctx.db.query("tenant_links").with_index("by_tenant", lease["tenantId"]).collect()
    for link in links:
        if link["leaseId"] == lease["_id"] and link.get("revokedAt") is None:
            ctx.db.patch(link["_id"], {"revokedAt": now})
