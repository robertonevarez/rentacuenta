"""convex/shareLinks.ts: lender links."""

from __future__ import annotations

from rc import v
from rc.functions.score import score_for_user
from rc.lib.app_state import stored_today
from rc.lib.auth import require_user, require_user_for_write
from rc.lib.crypto import new_url_token
from rc.lib.env import public_web_url
from rc.lib.links import share_link_status
from rc.runtime import app_error, mutation, query

SHARE_LINK_TTL_MS = 30 * 86_400_000

# Bump the version whenever the text changes; each link stores the version the tenant agreed to.
SHARE_CONSENT_TEXT_VERSION = "2026-11-21"
SHARE_CONSENT_TEXT = (
    "Autorizo que quien tenga este enlace vea mi nombre, mi puntaje de renta y mis pagos verificados con CoDi® "
    "durante 30 días. No se comparten mi celular, mi dirección ni los datos de mi arrendador. "
    "Puedo desactivar el enlace cuando quiera."
)


def report_url(token: str) -> str:
    return f"{public_web_url()}/r/{token}"


@query("shareLinks:consent", args={})
def consent(ctx, args):
    """The consent text the app shows before `create`, and its version."""
    return {"version": SHARE_CONSENT_TEXT_VERSION, "text": SHARE_CONSENT_TEXT}


@mutation(
    "shareLinks:create",
    args={"sessionToken": v.string(), "consent": v.boolean(), "label": v.optional(v.string())},
)
def create(ctx, args):
    """"Compartir con un banco o una financiera": a 30-day lender link. The tenant consents every
    time; a link is refused until at least one month counts toward the score."""
    user = require_user_for_write(ctx, args["sessionToken"])
    if args["consent"] is not True:
        raise app_error("CONSENTIMIENTO_REQUERIDO")
    label = (args.get("label") or "").strip() or None
    if label and len(label) > 60:
        raise app_error("DATOS_INVALIDOS")
    score = score_for_user(ctx, user["_id"], stored_today(ctx))["score"]
    if score is None:
        raise app_error("SIN_HISTORIAL")
    now = ctx.now()
    token = new_url_token()
    expires_at = now + SHARE_LINK_TTL_MS
    doc = {
        "tenantUserId": user["_id"],
        "token": token,
        "consentAt": now,
        "consentTextVersion": SHARE_CONSENT_TEXT_VERSION,
        "createdAt": now,
        "expiresAt": expires_at,
        "viewCount": 0,
    }
    if label:
        doc["label"] = label
    share_link_id = ctx.db.insert("share_links", doc)
    return {"shareLinkId": share_link_id, "token": token, "url": report_url(token), "expiresAt": expires_at}


@query("shareLinks:listMine", args={"sessionToken": v.string()})
def list_mine(ctx, args):
    """The signed-in tenant's lender links, newest first, with their computed status."""
    user = require_user(ctx, args["sessionToken"])
    links = ctx.db.query("share_links").with_index("by_tenant_user", user["_id"]).order("desc").collect()
    now = ctx.now()
    out = []
    for link in links:
        row = {
            "_id": link["_id"],
            "token": link["token"],
            "url": report_url(link["token"]),
            "status": share_link_status(link, now),
            "createdAt": link["createdAt"],
            "expiresAt": link["expiresAt"],
            "viewCount": link["viewCount"],
        }
        for key in ("label", "revokedAt", "lastViewedAt"):
            if link.get(key) is not None:
                row[key] = link[key]
        out.append(row)
    return out


@mutation("shareLinks:revoke", args={"sessionToken": v.string(), "shareLinkId": v.id("share_links")})
def revoke(ctx, args):
    """Turns a lender link off for good. Revoking an already revoked link is a no-op."""
    user = require_user_for_write(ctx, args["sessionToken"])
    link = ctx.db.get(args["shareLinkId"])
    if not link or link["tenantUserId"] != user["_id"]:
        raise app_error("NO_ENCONTRADO")
    if link.get("revokedAt") is None:
        ctx.db.patch(link["_id"], {"revokedAt": ctx.now()})
    return None
