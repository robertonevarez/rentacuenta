"""Port of convex/units.ts."""

from __future__ import annotations

import unicodedata

from rc import v
from rc.lib.auth import assert_owned, require_user, require_user_for_write
from rc.lib.errors import app_error
from rc.runtime import mutation, query


def es_key(text: str) -> tuple:
    """Approximates `localeCompare(b, "es")`: accents and case rank below letter differences."""
    base = "".join(c for c in unicodedata.normalize("NFD", text) if not unicodedata.combining(c)).casefold()
    return (base, text.casefold(), text)


def _clean_label(label: str) -> str:
    trimmed = label.strip()
    if not trimmed or len(trimmed) > 80:
        raise app_error("DATOS_INVALIDOS")
    return trimmed


def _clean_address(address: str | None) -> str | None:
    trimmed = address.strip() if address is not None else None
    if trimmed and len(trimmed) > 300:
        raise app_error("DATOS_INVALIDOS")
    return trimmed or None


@query("units:list", args={"sessionToken": v.string(), "includeArchived": v.optional(v.boolean())})
def list_(ctx, args):
    user = require_user(ctx, args["sessionToken"])
    units = ctx.db.query("units").with_index("by_landlord", user["_id"]).collect()
    leases = ctx.db.query("leases").with_index("by_landlord", user["_id"]).collect()
    out = []
    for u in units:
        if not (args.get("includeArchived") or u.get("archivedAt") is None):
            continue
        lease = next((l for l in leases if l["unitId"] == u["_id"] and l["status"] == "active"), None)
        row = {
            "_id": u["_id"],
            "label": u["label"],
            "activeLeaseId": lease["_id"] if lease else None,
            "createdAt": u["createdAt"],
        }
        if u.get("address") is not None:
            row["address"] = u["address"]
        if u.get("archivedAt") is not None:
            row["archivedAt"] = u["archivedAt"]
        out.append(row)
    out.sort(key=lambda r: es_key(r["label"]))
    return out


@mutation("units:create", args={"sessionToken": v.string(), "label": v.string(), "address": v.optional(v.string())})
def create(ctx, args):
    user = require_user_for_write(ctx, args["sessionToken"])
    doc = {"landlordId": user["_id"], "label": _clean_label(args["label"]), "createdAt": ctx.now()}
    address = _clean_address(args.get("address"))
    if address is not None:
        doc["address"] = address
    return ctx.db.insert("units", doc)


@mutation(
    "units:update",
    args={
        "sessionToken": v.string(),
        "unitId": v.id("units"),
        "label": v.optional(v.string()),
        "address": v.optional(v.string()),
    },
)
def update(ctx, args):
    user = require_user_for_write(ctx, args["sessionToken"])
    assert_owned(ctx.db.get(args["unitId"]), user)
    patch = {}
    if "label" in args:
        patch["label"] = _clean_label(args["label"])
    if "address" in args:
        patch["address"] = _clean_address(args["address"])  # None clears it, like undefined
    ctx.db.patch(args["unitId"], patch)
    return None


@mutation("units:archive", args={"sessionToken": v.string(), "unitId": v.id("units")})
def archive(ctx, args):
    user = require_user_for_write(ctx, args["sessionToken"])
    unit = assert_owned(ctx.db.get(args["unitId"]), user)
    leases = ctx.db.query("leases").with_index("by_landlord", user["_id"]).collect()
    if any(l["unitId"] == unit["_id"] and l["status"] == "active" for l in leases):
        raise app_error("UNIDAD_OCUPADA")
    if unit.get("archivedAt") is None:
        ctx.db.patch(unit["_id"], {"archivedAt": ctx.now()})
    return None
