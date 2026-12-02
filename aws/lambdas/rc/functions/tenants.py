"""Port of convex/tenants.ts."""

from __future__ import annotations

from rc import v
from rc.lib.auth import assert_owned, require_user, require_user_for_write
from rc.lib.errors import app_error
from rc.lib.validation import is_valid_phone, normalize_phone
from rc.runtime import mutation, query

from .units import es_key


@query("tenants:list", args={"sessionToken": v.string()})
def list_(ctx, args):
    user = require_user(ctx, args["sessionToken"])
    tenants = ctx.db.query("tenants").with_index("by_landlord", user["_id"]).collect()
    leases = ctx.db.query("leases").with_index("by_landlord", user["_id"]).collect()
    rows = [
        {
            "_id": t["_id"],
            "name": t["name"],
            "phone": t["phone"],
            "hasAccount": t.get("userId") is not None,
            "activeLeaseIds": [l["_id"] for l in leases if l["tenantId"] == t["_id"] and l["status"] == "active"],
            "createdAt": t["createdAt"],
        }
        for t in tenants
    ]
    rows.sort(key=lambda r: es_key(r["name"]))
    return rows


@mutation(
    "tenants:update",
    args={
        "sessionToken": v.string(),
        "tenantId": v.id("tenants"),
        "name": v.optional(v.string()),
        "phone": v.optional(v.string()),
    },
)
def update(ctx, args):
    """Edits the landlord's record of a tenant. A new celular is checked like `create`, and the row is
    re-linked to the account with that celular (or to none), so the old number's owner stops seeing
    this rental and the new one starts."""
    user = require_user_for_write(ctx, args["sessionToken"])
    tenant = assert_owned(ctx.db.get(args["tenantId"]), user)
    patch = {}
    if "name" in args:
        name = args["name"].strip()
        if not name or len(name) > 120:
            raise app_error("DATOS_INVALIDOS")
        patch["name"] = name
    if "phone" in args:
        phone = normalize_phone(args["phone"])
        if not is_valid_phone(phone):
            raise app_error("TELEFONO_INVALIDO")
        if phone == user["phone"]:
            raise app_error("TELEFONO_PROPIO")
        if phone != tenant["phone"]:
            same = ctx.db.query("tenants").with_index("by_phone", phone).collect()
            if any(t["landlordId"] == user["_id"] for t in same):
                raise app_error("INQUILINO_EXISTE")
            owner = ctx.db.query("users").with_index("by_phone", phone).unique()
            patch["phone"] = phone
            patch["userId"] = owner["_id"] if owner else None
    ctx.db.patch(tenant["_id"], patch)
    return None


@mutation("tenants:create", args={"sessionToken": v.string(), "name": v.string(), "phone": v.string()})
def create(ctx, args):
    user = require_user_for_write(ctx, args["sessionToken"])
    name = args["name"].strip()
    phone = normalize_phone(args["phone"])
    if not name or len(name) > 120:
        raise app_error("DATOS_INVALIDOS")
    if not is_valid_phone(phone):
        raise app_error("TELEFONO_INVALIDO")
    if phone == user["phone"]:
        raise app_error("TELEFONO_PROPIO")
    same = ctx.db.query("tenants").with_index("by_phone", phone).collect()
    if any(t["landlordId"] == user["_id"] for t in same):
        raise app_error("INQUILINO_EXISTE")
    existing = ctx.db.query("users").with_index("by_phone", phone).unique()
    doc = {"landlordId": user["_id"], "name": name, "phone": phone, "createdAt": ctx.now()}
    if existing:
        doc["userId"] = existing["_id"]
    return ctx.db.insert("tenants", doc)
