"""Payment request helpers (convex/lib/payments.ts). Documents are dicts; GuardInput and the
request object keep the TS keys."""

from __future__ import annotations

import re

from .accounts import account_status
from .env import one_centavo_only, push_expiration_seconds
from .errors import app_error
from .pey.guards import assert_sendable

QR_EXPIRATION_SECONDS = 600

SHORT_MONTHS = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]
MONTHS = [
    "enero", "febrero", "marzo", "abril", "mayo", "junio",
    "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre",
]
MAX_CONCEPT_LENGTH = 40


def _month_index(period: str) -> int:
    return int(period[5:7]) - 1


def concept_for(period: str, unit_label: str, label: str = "Renta") -> str:
    """CoDi® concept shown in the payer's bank app, e.g. "Renta nov 2026 Depto 3", or for an extra
    its label instead of "Renta" ("Agua nov 2026 Depto 3")."""
    i = _month_index(period)
    month = SHORT_MONTHS[i] if 0 <= i < 12 else ""
    concept = re.sub(r"\s+", " ", f"{label} {month} {period[:4]} {unit_label.strip()}").strip()
    return concept[:MAX_CONCEPT_LENGTH].strip()


def concept_for_charge(charge: dict, unit_label: str) -> str:
    """`concept_for` of a stored charge, rent or extra."""
    label = (charge.get("label") or "Cobro") if charge.get("kind") == "extra" else "Renta"
    return concept_for(charge["period"], unit_label, label)


def month_name(period: str) -> str:
    """"2026-11" -> "noviembre"."""
    i = _month_index(period)
    return MONTHS[i] if 0 <= i < 12 else ""


def period_label(period: str) -> str:
    """"2026-11" -> "noviembre 2026"."""
    return f"{month_name(period)} {period[:4]}".strip()


def is_open_attempt(attempt: dict, now: float) -> bool:
    """Still in flight: created (the Pey action has not reported back) or pending and not yet expired."""
    if attempt["status"] == "created":
        return True
    return attempt["status"] == "pending" and (attempt.get("expiresAt") is None or attempt["expiresAt"] > now)


def open_attempt(ctx, charge_id: str, kind: str, now: float, exclude_id: str | None = None) -> dict | None:
    """The newest open attempt of `kind` for the charge, ignoring `exclude_id`."""
    attempts = ctx.db.query("payment_attempts").with_index("by_charge", charge_id).order("desc").collect()
    for a in attempts:
        if a["_id"] != exclude_id and a["kind"] == kind and is_open_attempt(a, now):
            return a
    return None


def latest_attempt_of(ctx, charge_id: str) -> dict | None:
    """What charge lists show about the newest request: {_id, kind, status, expiresAt?}."""
    attempt = ctx.db.query("payment_attempts").with_index("by_charge", charge_id).order("desc").first()
    if not attempt:
        return None
    out = {"_id": attempt["_id"], "kind": attempt["kind"], "status": attempt["status"]}
    if attempt.get("expiresAt") is not None:
        out["expiresAt"] = attempt["expiresAt"]
    return out


def allow_list_phones(ctx) -> list[str]:
    return [r["phone"] for r in ctx.db.query("allowed_phones").collect()]


def guard_input_for(input: dict) -> dict:
    """Builds a GuardInput. `input`: kind, amountCentavos, phone?, charge, lease, account,
    hasPendingAttemptOfKind, allowList."""
    account = input["account"]
    return {
        "kind": input["kind"],
        "live": account.get("mode") == "live",
        "amountCentavos": input["amountCentavos"],
        "phone": input.get("phone"),
        "bankAccount": {
            "landlordId": account["landlordId"],
            "status": account_status(account),
            "clabe": account["clabe"],
            "isPeyTestAccount": account.get("isPeyTestAccount", False),
        },
        "lease": {"landlordId": input["lease"]["landlordId"]},
        "charge": {"status": input["charge"]["status"]},
        "hasPendingAttemptOfKind": input["hasPendingAttemptOfKind"],
        "oneCentavoOnly": one_centavo_only(),
        "allowList": input["allowList"],
    }


GUARD_ERRORS = {
    "GUARD_AMOUNT_INVALID": "MONTO_NO_PERMITIDO",
    "GUARD_OVER_CAP": "MONTO_NO_PERMITIDO",
    "GUARD_TEST_CLABE_AMOUNT": "MONTO_NO_PERMITIDO",
    "GUARD_ONE_CENTAVO_ONLY": "MONTO_NO_PERMITIDO",
    "GUARD_PHONE_NOT_ALLOWED": "CELULAR_NO_PERMITIDO",
    "GUARD_ACCOUNT_NOT_ACTIVE": "CUENTA_NO_VALIDA",
    "GUARD_ACCOUNT_NOT_OWNED": "CUENTA_NO_VALIDA",
    "GUARD_CHARGE_PAID": "YA_PAGADO",
    "GUARD_PENDING_EXISTS": "SOLICITUD_PENDIENTE",
}


def charge_context(ctx, charge: dict) -> tuple[dict, dict]:
    """(lease, account) of the charge, or NO_ENCONTRADO when either is gone."""
    lease = ctx.db.get(charge["leaseId"])
    account = ctx.db.get(lease["bankAccountId"]) if lease else None
    if not lease or not account:
        raise app_error("NO_ENCONTRADO")
    return lease, account


def assert_can_see_charge(ctx, charge: dict | None, user: dict) -> tuple[dict, dict | None]:
    """(charge, tenant) when `user` is the charge's landlord or the user linked to its tenant;
    anyone else gets NO_ENCONTRADO."""
    tenant = ctx.db.get(charge["tenantId"]) if charge else None
    if not charge or (charge["landlordId"] != user["_id"] and (tenant or {}).get("userId") != user["_id"]):
        raise app_error("NO_ENCONTRADO")
    return charge, tenant


def request_payment(ctx, request: dict, on_refusal: str) -> dict:
    """Runs the guards, inserts a `created` attempt and schedules the Pey action. A refusal throws
    the matching app error (on_refusal "throw", for people) or is stored as a failed attempt and
    nothing is sent ("record", for the 08:07 job). Returns {"attemptId", "refused"?}.

    `request`: charge, lease, account, kind ("push"|"qr"), phone?, initiatedBy, initiatedByUserId?."""
    charge, kind = request["charge"], request["kind"]
    now = ctx.now()
    pending = open_attempt(ctx, charge["_id"], kind, now)
    result = assert_sendable(
        guard_input_for(
            {
                **request,
                "amountCentavos": charge["amountCentavos"],
                "hasPendingAttemptOfKind": pending is not None,
                "allowList": allow_list_phones(ctx),
            }
        )
    )
    if not result["ok"] and on_refusal == "throw":
        raise app_error(GUARD_ERRORS[result["code"]])
    doc = {
        "chargeId": charge["_id"],
        "kind": kind,
        "initiatedBy": request["initiatedBy"],
        "amountCentavos": charge["amountCentavos"],
        "numRef": charge["numRef"],
        "status": "created" if result["ok"] else "failed",
        "expirationSeconds": push_expiration_seconds() if kind == "push" else QR_EXPIRATION_SECONDS,
        "mode": request["account"]["mode"],
        "createdAt": now,
    }
    if request.get("initiatedByUserId") is not None:
        doc["initiatedByUserId"] = request["initiatedByUserId"]
    if kind == "push" and request.get("phone") is not None:
        doc["phone"] = request["phone"]
    if not result["ok"]:
        doc["failureCode"] = result["code"]
    attempt_id = ctx.db.insert("payment_attempts", doc)
    if not result["ok"]:
        return {"attemptId": attempt_id, "refused": result["code"]}
    ctx.scheduler.run_after(
        0,
        "pey/actions:sendPush" if kind == "push" else "pey/actions:createQr",
        {"attemptId": attempt_id},
    )
    return {"attemptId": attempt_id}
