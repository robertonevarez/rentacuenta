"""convex/pey/webhook.ts

Convex ran this mutation in one transaction, which made "seen this webhook / transaction already?"
race-free. DynamoDB has no transactions, so exactly-once is built on `ctx.db.claim`:
  * "webhook:<id>"           one processing per Standard Webhooks id (Pey retries with the same id)
  * "payment:<transaction>"  one payments row per Pey transaction, even under different webhook ids
  * "charge-paid:<chargeId>" one payment may mark a charge paid; a concurrent second one is stored
                             as a duplicate_payment, never paid twice
The stored outcomes are the same as in Convex.
"""

from __future__ import annotations

import json
import math
from typing import Any, Callable

from rc import v
from rc.lib.env import app_env
from rc.lib.notifications import notify_payment_received
from rc.lib.time import days_between, mexico_date
from rc.runtime import internal_mutation


def _str(value: Any) -> str | None:
    return value if isinstance(value, str) and len(value) > 0 else None


def _number(value: Any) -> float:
    """JavaScript's Number(): NaN when it does not parse."""
    if isinstance(value, bool):
        return float(value)
    if isinstance(value, (int, float)):
        return float(value)
    if value is None:
        return 0.0
    if isinstance(value, str):
        text = value.strip()
        if text == "":
            return 0.0
        try:
            return float(text)
        except ValueError:
            return math.nan
    return math.nan


def _is_finite(x: float) -> bool:
    return not (math.isnan(x) or math.isinf(x))


def _external_metadata(payload: dict) -> dict:
    metadata = payload.get("metadata")
    if isinstance(metadata, dict):
        ext = metadata.get("externalMetadata")
        if isinstance(ext, dict):
            return ext
    return {}


def _charge_account_pey_id(ctx, charge: dict) -> str | None:
    lease = ctx.db.get(charge["leaseId"])
    account = ctx.db.get(lease["bankAccountId"]) if lease else None
    return account.get("peyBankAccountId") if account else None


def _match_by_num_ref(ctx, num_ref: str, bank_account_pey_id: str | None) -> dict | None:
    candidates = ctx.db.query("charges").with_index("by_num_ref", num_ref).collect()
    filtered = [
        c for c in candidates if not bank_account_pey_id or _charge_account_pey_id(ctx, c) == bank_account_pey_id
    ]
    filtered.sort(key=lambda c: c["dueDate"], reverse=True)  # newest due first...
    filtered.sort(key=lambda c: c["status"] == "paid")  # ...unpaid before paid (stable)
    return filtered[0] if filtered else None


def _handle_payment(ctx, payload: dict, type_: str, record: Callable[..., str]) -> str:
    transaction_id = _str(payload.get("transactionId"))
    if not transaction_id:
        record("error")
        return "error"
    existing = ctx.db.query("payments").with_index("by_pey_tx", transaction_id).first()
    if existing:
        record("duplicate_event", peyTransactionId=transaction_id)
        return "duplicate_event"
    ext = _external_metadata(payload)
    event_env = _str(ext.get("env"))
    if event_env and event_env != app_env():
        record("other_env", peyTransactionId=transaction_id)
        return "other_env"
    raw_amount = _number(payload.get("amount")) * 100
    amount_centavos = math.floor(raw_amount + 0.5) if _is_finite(raw_amount) else math.nan
    if not _is_finite(amount_centavos) or amount_centavos <= 0:
        record("error", peyTransactionId=transaction_id)
        return "error"
    amount_centavos = int(amount_centavos)

    bank_account_pey_id = _str(payload.get("bankAccountId"))
    attempt: dict | None
    if type_ == "codi.pn.payment_received":
        attempt = ctx.db.query("payment_attempts").with_index("by_pey_tx", transaction_id).first()
    else:
        qr_id = _str(payload.get("codiQrId"))
        attempt = ctx.db.query("payment_attempts").with_index("by_pey_qr", qr_id).first() if qr_id else None

    matched_by = "none"
    charge: dict | None = None
    if attempt:
        charge = ctx.db.get(attempt["chargeId"])
        if charge:
            matched_by = "pey_id"
    num_ref = _str(payload.get("numRef"))
    if not charge and num_ref:
        charge = _match_by_num_ref(ctx, num_ref, bank_account_pey_id)
        if charge:
            matched_by = "num_ref"

    meta_attempt_id = _str(ext.get("attemptId"))
    if charge and meta_attempt_id:
        normalized = ctx.db.normalize_id("payment_attempts", meta_attempt_id)
        if attempt and normalized != attempt["_id"]:
            print(f"webhook attemptId mismatch: {meta_attempt_id} vs {attempt['_id']}")
        elif not attempt and normalized:
            from_meta = ctx.db.get(normalized)
            if from_meta and from_meta["chargeId"] == charge["_id"]:
                attempt = from_meta

    date_paid_seconds = _number(payload.get("datePaid"))
    date_paid = date_paid_seconds * 1000 if _is_finite(date_paid_seconds) and date_paid_seconds > 0 else ctx.now()
    if float(date_paid).is_integer():
        date_paid = int(date_paid)

    # From here on money moves: take the transaction's claim first, so a concurrent delivery of the
    # same transaction (under another webhook id, or a retry racing the first) cannot insert a
    # second payments row or mark the charge paid twice.
    if not ctx.db.claim(f"payment:{transaction_id}"):
        record("duplicate_event", peyTransactionId=transaction_id)
        return "duplicate_event"

    is_duplicate = False
    if charge:
        fresh = ctx.db.get(charge["_id"]) or charge  # re-read: it may have been paid meanwhile
        charge = fresh
        is_duplicate = charge["status"] == "paid"
    amount_mismatch = bool(charge and not is_duplicate and amount_centavos < charge["amountCentavos"])
    if charge and not is_duplicate and not amount_mismatch:
        # Only the payment that wins this claim may mark the charge paid; the other one is stored
        # as a duplicate_payment (nothing is lost: the payments row keeps the money's trace).
        if not ctx.db.claim(f"charge-paid:{charge['_id']}"):
            is_duplicate = True
    outcome = "unmatched" if not charge else "duplicate_payment" if is_duplicate else "matched"

    event_id = record(outcome, peyTransactionId=transaction_id)
    metadata = payload.get("metadata")
    payment = {
        "peyTransactionId": transaction_id,
        "type": type_,
        "amountCentavos": amount_centavos,
        "datePaid": date_paid,
        "matchedBy": matched_by,
        "isDuplicate": is_duplicate,
        "amountMismatch": amount_mismatch,
        "webhookEventId": event_id,
    }
    if charge:
        payment["chargeId"] = charge["_id"]
    if attempt:
        payment["attemptId"] = attempt["_id"]
    tracking_key = _str(metadata.get("trackingKey")) if isinstance(metadata, dict) else None
    if tracking_key:
        payment["trackingKey"] = tracking_key
    if bank_account_pey_id:
        payment["bankAccountPeyId"] = bank_account_pey_id
    payment_id = ctx.db.insert("payments", payment)
    ctx.db.patch(event_id, {"paymentId": payment_id})

    if charge and not is_duplicate and not amount_mismatch:
        if attempt and attempt["status"] != "paid":
            ctx.db.patch(attempt["_id"], {"status": "paid", "paidAt": date_paid})
        paid_date = mexico_date(date_paid)
        ctx.db.patch(
            charge["_id"],
            {
                "status": "paid",
                "paidVia": "codi",
                "paidAt": date_paid,
                "paidDate": paid_date,
                "daysLate": max(0, days_between(charge["dueDate"], paid_date)),
                "paidPaymentId": payment_id,
            },
        )
        notify_payment_received(ctx, charge)
    return outcome


@internal_mutation(
    "pey/webhook:process",
    args={"webhookId": v.string(), "rawBody": v.string(), "simulated": v.boolean()},
)
def process(ctx, args):
    webhook_id, raw_body, simulated = args["webhookId"], args["rawBody"], args["simulated"]
    if ctx.db.query("webhook_events").with_index("by_webhook_id", webhook_id).first():
        return {"outcome": "duplicate_event"}
    # Pey retries with the same id, possibly while the first delivery is still being processed.
    if not ctx.db.claim(f"webhook:{webhook_id}"):
        return {"outcome": "duplicate_event"}

    parsed = json.loads(raw_body)
    payload = parsed if isinstance(parsed, dict) else {}
    type_ = _str(payload.get("type")) or "unknown"

    def record(outcome: str, **extra) -> str:
        return ctx.db.insert(
            "webhook_events",
            {
                "webhookId": webhook_id,
                "type": type_,
                "receivedAt": ctx.now(),
                "rawBody": raw_body,
                "outcome": outcome,
                "simulated": simulated,
                **extra,
            },
        )

    try:
        return {"outcome": _process_payload(ctx, payload, type_, record)}
    except Exception:
        # The webhook id is claimed, so a retry would be answered as a duplicate: keep at least
        # an auditable trace (raw body included) of the event that failed.
        try:
            if not ctx.db.query("webhook_events").with_index("by_webhook_id", webhook_id).first():
                record("error")
        except Exception:  # noqa: BLE001 - the original error is the one worth raising
            pass
        raise


def _process_payload(ctx, payload: dict, type_: str, record) -> str:
    if type_ in ("codi.pn.payment_received", "codi.qr.payment_received"):
        return _handle_payment(ctx, payload, type_, record)
    if type_ == "bank.account.updated":
        pey_id = _str(payload.get("bankAccountId"))
        account = ctx.db.query("bank_accounts").with_index("by_pey_id", pey_id).first() if pey_id else None
        if not account:
            record("ignored")
            return "ignored"
        codi_status = _str(payload.get("codiStatus"))
        in_progress = account["status"] in ("PENDING", "PROCESSING")
        if codi_status == "ACTIVE" and in_progress:
            ctx.db.patch(account["_id"], {"status": "ACTIVE", "activatedAt": ctx.now(), "errorMessage": None})
        elif codi_status == "ERROR" and (in_progress or account["status"] == "ACTIVE"):
            ctx.db.patch(
                account["_id"],
                {
                    "status": "ERROR",
                    "errorMessage": _str(payload.get("errorMessage")) or "Error de registro en CoDi®",
                    "lastCheckedAt": ctx.now(),
                },
            )
        record("bank_account_updated")
        return "bank_account_updated"
    record("ignored")
    return "ignored"
