"""convex/allowList.ts: phones allowed to receive real Pey requests (internal only)."""

from __future__ import annotations

from rc import v
from rc.lib.errors import app_error
from rc.lib.validation import is_valid_phone, normalize_phone
from rc.runtime import internal_mutation, internal_query


@internal_mutation("allowList:add", args={"phone": v.string(), "label": v.string()})
def add(ctx, args):
    phone = normalize_phone(args["phone"])
    if not is_valid_phone(phone):
        raise app_error("TELEFONO_INVALIDO")
    existing = ctx.db.query("allowed_phones").with_index("by_phone", phone).first()
    if existing:
        ctx.db.patch(existing["_id"], {"label": args["label"]})
        return existing["_id"]
    return ctx.db.insert("allowed_phones", {"phone": phone, "label": args["label"], "addedAt": ctx.now()})


@internal_mutation("allowList:remove", args={"phone": v.string()})
def remove(ctx, args):
    phone = normalize_phone(args["phone"])
    rows = ctx.db.query("allowed_phones").with_index("by_phone", phone).collect()
    for row in rows:
        ctx.db.delete(row["_id"])
    return len(rows)


@internal_query("allowList:list", args={})
def list(ctx, args):
    return [{"phone": r["phone"], "label": r["label"], "addedAt": r["addedAt"]} for r in ctx.db.query("allowed_phones").collect()]
