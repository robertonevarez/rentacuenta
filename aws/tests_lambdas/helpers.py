"""Port of convex/test.helpers.ts. Imports of ported libs are lazy so this module loads early."""

from __future__ import annotations

import json
import secrets

from rc.testing import DEFAULT_ENV, TestBackend


def setup(env: dict | None = None, now_iso: str = "2026-11-20T18:00:00Z") -> TestBackend:
    return TestBackend(env=env, now_iso=now_iso)


def make_clabe(first17: str) -> str:
    from rc.lib.validation import clabe_check_digit

    return first17 + str(clabe_check_digit(first17))


def valid_clabe() -> str:
    return make_clabe("00218070000000000")


_phone_counter = 0


def next_phone() -> str:
    global _phone_counter
    _phone_counter += 1
    return "55" + str(10_000_000 + _phone_counter)[-8:]


def sign_up(t: TestBackend, phone: str | None = None, name: str = "Usuario Prueba") -> dict:
    phone = phone or next_phone()
    req = t.mutation("auth:requestCode", {"phone": phone})
    verified = t.mutation("auth:verifyCode", {"phone": phone, "code": req["demoCode"]})
    if not verified.get("ok") or verified.get("status") != "needsName":
        raise AssertionError(f"sign-up of {phone} did not reach the name step: {verified}")
    result = t.mutation("auth:completeSignUp", {"signupToken": verified["signupToken"], "name": name})
    return {**result, "phone": phone, "token": result["sessionToken"], "userId": result["user"]["_id"]}


def sign_in(t: TestBackend, phone: str) -> str:
    req = t.mutation("auth:requestCode", {"phone": phone})
    verified = t.mutation("auth:verifyCode", {"phone": phone, "code": req["demoCode"]})
    if not verified.get("ok") or verified.get("status") != "signedIn":
        raise AssertionError(f"sign-in of {phone} failed: {verified}")
    return verified["sessionToken"]


def landlord_with_lease(
    t: TestBackend,
    tenant_phone: str | None = None,
    rent_centavos: int = 1,
    due_day: int = 15,
    start_date: str = "2026-01-01",
) -> dict:
    """A landlord with an ACTIVE bank account, a unit, a tenant and a lease (see the TS helper)."""
    from rc.lib.charges import ensure_charge, lease_covers_period, lease_start_date_for
    from rc.lib.time import mexico_date, period_of

    landlord = sign_up(t, name="Roberto")
    bank_account_id = t.mutation(
        "bankAccounts:register",
        {"sessionToken": landlord["token"], "alias": "BBVA", "holderName": "Roberto Nevarez", "clabe": valid_clabe(), "entity": "PERSON"},
    )
    pey_bank_account_id = f"fake_ACCT{bank_account_id[-8:]}"
    t.run(lambda ctx: ctx.db.patch(bank_account_id, {"status": "ACTIVE", "peyBankAccountId": pey_bank_account_id}))
    unit_id = t.mutation("units:create", {"sessionToken": landlord["token"], "label": "Depto 3"})
    tenant_phone = tenant_phone or next_phone()
    tenant_id = t.mutation("tenants:create", {"sessionToken": landlord["token"], "name": "Ana López", "phone": tenant_phone})
    lease_id = t.mutation(
        "leases:create",
        {
            "sessionToken": landlord["token"],
            "unitId": unit_id,
            "tenantId": tenant_id,
            "bankAccountId": bank_account_id,
            "rentCentavos": rent_centavos,
            "dueDay": due_day,
            "startDate": lease_start_date_for(mexico_date(t.clock.ms), due_day),
        },
    )
    if start_date != "server":

        def backdate(ctx):
            ctx.db.patch(lease_id, {"startDate": start_date})
            lease = ctx.db.get(lease_id)
            period = period_of(mexico_date(ctx.now()))
            if lease_covers_period(lease, period):
                ensure_charge(ctx, lease, period)

        t.run(backdate)
    return {
        "landlord": landlord,
        "bankAccountId": bank_account_id,
        "peyBankAccountId": pey_bank_account_id,
        "unitId": unit_id,
        "tenantId": tenant_id,
        "tenantPhone": tenant_phone,
        "leaseId": lease_id,
    }


def charge_for_lease(t: TestBackend, lease_id: str) -> dict | None:
    rows = t.run(lambda ctx: ctx.db.query("charges").with_index("by_lease_period", lease_id).collect())
    return rows[-1] if rows else None


def post_webhook(t: TestBackend, payload, webhook_id: str | None = None, secret: str | None = None, now_ms: float | None = None):
    """Returns (status, json body) from the real webhook handler."""
    from rc.lib.pey.signature import signed_webhook_headers

    body = json.dumps(payload)
    headers = signed_webhook_headers(
        secret or DEFAULT_ENV["PEY_WEBHOOK_SECRET"],
        webhook_id or f"msg_{secrets.token_hex(6)}",
        body,
        now_ms if now_ms is not None else t.clock.ms,
    )
    return t.fetch_webhook(headers, body)
