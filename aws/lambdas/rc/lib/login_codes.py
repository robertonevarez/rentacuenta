"""Invite-only sign-in (SMS_MODE=invite): one fixed code per invited phone, stored as a hash.

A fixed code never expires, so on top of the per-request limits in functions/auth.py each one allows
MAX_FAILURES wrong guesses in its whole life."""

from __future__ import annotations

from .crypto import constant_time_equal
from .sms_code import hash_code, is_code_shaped

MAX_FAILURES = 20


def check_login_code(ctx, phone: str, code: str) -> bool:
    invite = ctx.db.query("login_codes").with_index("by_phone", phone).first()
    if not invite or invite["failures"] >= MAX_FAILURES:
        return False
    # No transactions: claiming a numbered slot keeps parallel requests from all guessing on one count.
    tries = invite["tries"]
    if not ctx.db.claim(f"login-code:{invite['_id']}:{tries}"):
        return False
    matches = is_code_shaped(code) and constant_time_equal(hash_code(phone, code), invite["codeHash"])
    ctx.db.patch(invite["_id"], {"tries": tries + 1, "failures": invite["failures"] + (0 if matches else 1)})
    return matches
