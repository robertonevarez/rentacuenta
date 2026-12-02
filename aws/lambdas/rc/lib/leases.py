"""Lease helpers (convex/lib/leases.ts)."""

from __future__ import annotations

from .accounts import is_test_clabe, is_unusable
from .auth import assert_owned
from .crypto import new_url_token
from .errors import app_error
from .links import revoke_lease_links
from .time import is_valid_date
from .validation import is_valid_centavos


def validate_terms(rent_centavos, due_day, start_date: str, end_date: str | None = None) -> None:
    if not is_valid_centavos(rent_centavos):
        raise app_error("DATOS_INVALIDOS")
    if isinstance(due_day, bool) or not isinstance(due_day, (int, float)) or int(due_day) != due_day or due_day < 1 or due_day > 31:
        raise app_error("DATOS_INVALIDOS")
    if not isinstance(start_date, str) or not is_valid_date(start_date):
        raise app_error("DATOS_INVALIDOS")
    if end_date is not None and (not is_valid_date(end_date) or end_date < start_date):
        raise app_error("DATOS_INVALIDOS")


def usable_account(ctx, user: dict, bank_account_id: str, rent_centavos: int) -> dict:
    """The caller's account for a lease with this rent. Pey's test CLABE only ever accepts 0.01 pesos
    for real, so a live test account can't back any other rent (fake accounts move no money and skip
    the rule, like the request guards)."""
    account = assert_owned(ctx.db.get(bank_account_id), user)
    if is_unusable(account):
        raise app_error("CUENTA_NO_VALIDA")
    if account.get("mode") == "live" and is_test_clabe(account) and rent_centavos != 1:
        raise app_error("CLABE_DE_PRUEBA")
    return account


def lease_allows_payment(lease: dict, charge: dict) -> bool:
    """The tenant may pay the charge: the lease is active, or ended with the charge due on or before
    its end date (decided 2026-11-20)."""
    if lease.get("status") == "active":
        return True
    end = lease.get("endDate")
    return end is not None and charge["dueDate"] <= end


def create_tenant_link(ctx, lease: dict, user_id: str) -> str:
    """Revokes the lease's open tenant link and inserts a new one. Returns the new link id."""
    now = ctx.now()
    revoke_lease_links(ctx, lease, now)
    return ctx.db.insert(
        "tenant_links",
        {
            "tenantId": lease["tenantId"],
            "leaseId": lease["_id"],
            "token": new_url_token(),
            "createdByUserId": user_id,
            "createdAt": now,
        },
    )
