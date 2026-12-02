"""Admin of invite-only sign-in (internal only, run through the worker by scripts/admin.py)."""

from __future__ import annotations

from rc import v
from rc.lib.errors import app_error
from rc.lib.login_codes import MAX_FAILURES
from rc.lib.sms_code import hash_code, is_code_shaped
from rc.lib.validation import is_valid_phone, normalize_phone
from rc.runtime import internal_mutation, internal_query

_SEQUENCES = ("01234567890", "09876543210")


def is_weak_code(code: str) -> bool:
    return len(set(code)) < 3 or any(code in s for s in _SEQUENCES)


def _phone(args) -> str:
    phone = normalize_phone(args["phone"])
    if not is_valid_phone(phone):
        raise app_error("TELEFONO_INVALIDO")
    return phone


def _revoke(ctx, phone: str) -> int:
    """Deletes the phone's code and signs it out."""
    rows = ctx.db.query("login_codes").with_index("by_phone", phone).collect()
    for row in rows:
        ctx.db.delete(row["_id"])
    user = ctx.db.query("users").with_index("by_phone", phone).unique()
    if user:
        for session in ctx.db.query("sessions").with_index("by_user", user["_id"]).collect():
            ctx.db.delete(session["_id"])
    return len(rows)


@internal_mutation("loginCodes:set", args={"phone": v.string(), "code": v.string(), "label": v.string()})
def set_code(ctx, args):
    phone = _phone(args)
    if not is_code_shaped(args["code"]) or is_weak_code(args["code"]):
        raise app_error("DATOS_INVALIDOS")
    _revoke(ctx, phone)
    ctx.db.insert(
        "login_codes",
        {
            "phone": phone,
            "label": args["label"],
            "codeHash": hash_code(phone, args["code"]),
            "tries": 0,
            "failures": 0,
            "addedAt": ctx.now(),
        },
    )
    return None


@internal_mutation("loginCodes:remove", args={"phone": v.string()})
def remove(ctx, args):
    return _revoke(ctx, _phone(args))


@internal_query("loginCodes:list", args={})
def list_codes(ctx, args):
    return [
        {"phone": r["phone"], "label": r["label"], "locked": r["failures"] >= MAX_FAILURES, "failures": r["failures"]}
        for r in ctx.db.query("login_codes").collect()
    ]
