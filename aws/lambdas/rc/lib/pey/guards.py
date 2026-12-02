"""Money-safety guards (convex/pey/guards.ts). Never loosen them."""

from __future__ import annotations

import math

from ..validation import PEY_TEST_CLABE

MAX_AMOUNT_CENTAVOS = 10_000

GUARD_CODES = (
    "GUARD_AMOUNT_INVALID",
    "GUARD_OVER_CAP",
    "GUARD_TEST_CLABE_AMOUNT",
    "GUARD_ONE_CENTAVO_ONLY",
    "GUARD_PHONE_NOT_ALLOWED",
    "GUARD_ACCOUNT_NOT_ACTIVE",
    "GUARD_ACCOUNT_NOT_OWNED",
    "GUARD_CHARGE_PAID",
    "GUARD_PENDING_EXISTS",
)


def _is_positive_integer(n) -> bool:
    if isinstance(n, bool) or not isinstance(n, (int, float)):
        return False
    if isinstance(n, float) and (math.isnan(n) or math.isinf(n) or not n.is_integer()):
        return False
    return n > 0


def assert_sendable(input: dict) -> dict:
    """Every Pey payment request must pass this check, both in the mutation and right before the call.

    `input` (GuardInput): kind ("push"|"qr"), live (True when the request goes to live Pey: the
    amount cap, test-CLABE, one-centavo and allow-list rules protect real money, so fake requests
    skip them), amountCentavos, phone?, bankAccount {landlordId, status, clabe, isPeyTestAccount},
    lease {landlordId}, charge {status}, hasPendingAttemptOfKind, oneCentavoOnly, allowList.
    Returns {"ok": True} or {"ok": False, "code": GuardCode}."""

    def fail(code: str) -> dict:
        return {"ok": False, "code": code}

    amount = input["amountCentavos"]
    live = input["live"]
    if not _is_positive_integer(amount):
        return fail("GUARD_AMOUNT_INVALID")
    if live:
        if amount > MAX_AMOUNT_CENTAVOS:
            return fail("GUARD_OVER_CAP")
        account = input["bankAccount"]
        is_test_account = bool(account.get("isPeyTestAccount")) or account.get("clabe") == PEY_TEST_CLABE
        if is_test_account and amount != 1:
            return fail("GUARD_TEST_CLABE_AMOUNT")
        if input["oneCentavoOnly"] and amount != 1:
            return fail("GUARD_ONE_CENTAVO_ONLY")
    if input["charge"]["status"] == "paid":
        return fail("GUARD_CHARGE_PAID")
    if input["bankAccount"]["landlordId"] != input["lease"]["landlordId"]:
        return fail("GUARD_ACCOUNT_NOT_OWNED")
    if input["bankAccount"]["status"] != "ACTIVE":
        return fail("GUARD_ACCOUNT_NOT_ACTIVE")
    if input["kind"] == "push":
        phone = input.get("phone")
        if not phone:
            return fail("GUARD_PHONE_NOT_ALLOWED")
        if live and phone not in input["allowList"]:
            return fail("GUARD_PHONE_NOT_ALLOWED")
    if input["hasPendingAttemptOfKind"]:
        return fail("GUARD_PENDING_EXISTS")
    return {"ok": True}
