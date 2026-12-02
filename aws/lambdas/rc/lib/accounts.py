"""Bank account status rules (convex/lib/accounts.ts). Accounts are dicts (bank_accounts documents)."""

from __future__ import annotations

import re

from .env import pey_mode
from .validation import PEY_TEST_CLABE


def is_fake_in_live(account: dict) -> bool:
    """A row registered with fake Pey while the deployment now runs live Pey never reached a bank:
    requests on it would go to the fake client and never arrive. It reads as ERROR everywhere
    (lists, lease guards, late marking) so the landlord adds the CLABE again."""
    return account.get("mode") == "fake" and pey_mode() == "live" and account.get("status") != "REGISTER_FAILED"


def account_status(account: dict) -> str:
    """The status clients and every rule see; use this instead of `account["status"]`."""
    return "ERROR" if is_fake_in_live(account) else account["status"]


def can_receive_payments(account: dict | None) -> bool:
    return account_status(account) == "ACTIVE" if account else False


def is_unusable(account: dict) -> bool:
    return account_status(account) in ("REGISTER_FAILED", "ERROR")


def is_test_clabe(account: dict) -> bool:
    return bool(account.get("isPeyTestAccount")) or account.get("clabe") == PEY_TEST_CLABE


# Register errors that say nothing about the CLABE itself: trying again may work.
NO_ANSWER_TYPES = frozenset(
    ["NETWORK_ERROR", "SERVICE_UNAVAILABLE", "REGISTER_TIMEOUT", "PEY_NOT_CONFIGURED", "INTERNAL_SERVER_ERROR"]
)


def account_failure_code(account: dict) -> str | None:
    """Why a REGISTER_FAILED or ERROR account can't be used, as a code the app explains in Spanish
    ("CLABE_RECHAZADA" | "SIN_RESPUESTA" | "MODO_PRUEBA"). Pey's raw text never leaves the server."""
    if is_fake_in_live(account):
        return "MODO_PRUEBA"
    if account.get("status") == "ERROR":
        return "CLABE_RECHAZADA"
    if account.get("status") != "REGISTER_FAILED":
        return None
    m = re.match(r"^([A-Z0-9_]+):", account.get("errorMessage") or "")
    kind = m.group(1) if m else None
    if kind and (kind in NO_ANSWER_TYPES or re.fullmatch(r"HTTP_5\d\d", kind)):
        return "SIN_RESPUESTA"
    return "CLABE_RECHAZADA"
