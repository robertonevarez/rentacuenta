"""convex/pey/actions.ts"""

from __future__ import annotations

from rc import v
from rc.lib.env import fake_autopay_seconds
from rc.lib.payments import concept_for_charge, guard_input_for
from rc.lib.pey.client import guarded_create_push, guarded_create_qr, pey_client_for
from rc.lib.pey.fake import FAKE_ACTIVATION_DELAY_MS, bank_account_activated_payload
from rc.runtime import internal_action


@internal_action("pey/actions:registerBankAccount", args={"bankAccountId": v.id("bank_accounts")})
def register_bank_account(ctx, args):
    bank_account_id = args["bankAccountId"]
    account = ctx.run_query("bankAccounts:getInternal", {"bankAccountId": bank_account_id})
    if not account or account["status"] != "REGISTERING":
        return None
    client = pey_client_for(account.get("mode"), now=ctx.now)
    try:
        result = client.register_bank_account(
            {
                "alias": account["alias"],
                "name": account["holderName"],
                "clabe": account["clabe"],
                "entity": account["entity"],
            }
        )
    except Exception as e:  # noqa: BLE001
        # Without this the row would stay "Registrando" until the stuck-registration sweep.
        result = {"ok": False, "httpStatus": 0, "type": "NETWORK_ERROR", "message": str(e)}
    if not result["ok"]:
        ctx.run_mutation(
            "bankAccounts:applyRegisterResult",
            {
                "bankAccountId": bank_account_id,
                "result": {"ok": False, "errorMessage": f"{result['type']}: {result['message']}"},
            },
        )
        return None
    ctx.run_mutation(
        "bankAccounts:applyRegisterResult",
        {
            "bankAccountId": bank_account_id,
            "result": {"ok": True, "peyBankAccountId": result["id"], "codiStatus": result["codiStatus"]},
        },
    )
    if client.mode == "fake" and result["codiStatus"] != "ACTIVE":
        import json

        body = json.dumps(
            bank_account_activated_payload(
                {
                    "peyBankAccountId": result["id"],
                    "holderName": account["holderName"],
                    "clabe": account["clabe"],
                    "entity": account["entity"],
                }
            )
        )
        ctx.scheduler.run_after(FAKE_ACTIVATION_DELAY_MS, "pey/fake:deliverWebhook", {"body": body})
    return None


def _pey_failure(error: dict) -> dict:
    """A 503 is always reported as SERVICE_UNAVAILABLE so the app can say "CoDi® no disponible"."""
    failure = {
        "failureCode": "SERVICE_UNAVAILABLE" if error["httpStatus"] == 503 else error["type"],
        "failureMessage": error["message"],
    }
    if error.get("requestId") is not None:
        failure["peyRequestId"] = error["requestId"]
    return failure


def _recheck_live_account(ctx, client, bank_account_id: str, pey_bank_account_id: str | None) -> dict | None:
    """Asks Pey for the live account's status right before a request, since a CLABE can fall to
    ERROR between polls. Returns the failure to record, or None when the account is ACTIVE."""
    if not pey_bank_account_id:
        return {"failureCode": "GUARD_ACCOUNT_NOT_ACTIVE"}
    result = client.get_bank_account(pey_bank_account_id)
    if result["ok"] and result["codiStatus"] == "ACTIVE":
        return None
    if result["ok"] or result["type"] == "BANK_ACCOUNT_NOT_FOUND":
        args = {
            "bankAccountId": bank_account_id,
            "codiStatus": result["codiStatus"] if result["ok"] else "ERROR",
        }
        message = result.get("errorMessage") if result["ok"] else f"{result['type']}: {result['message']}"
        if message is not None:
            args["errorMessage"] = message
        ctx.run_mutation("bankAccounts:applyStatus", args)
        return {"failureCode": "GUARD_ACCOUNT_NOT_ACTIVE"}
    return _pey_failure(result)


def _send(ctx, attempt_id: str, kind: str) -> None:
    """Order of operations: reload, recheck a live CLABE, guard again, call Pey, record the outcome."""
    data = ctx.run_query("pey/attempts:loadForSend", {"attemptId": attempt_id})
    if not data or data["attempt"]["status"] != "created" or data["attempt"]["kind"] != kind:
        return None
    attempt, charge, lease, account = data["attempt"], data["charge"], data["lease"], data["account"]

    def fail(failure: dict) -> None:
        ctx.run_mutation("pey/attempts:markFailed", {"attemptId": attempt_id, **failure})
        return None

    client = pey_client_for(account.get("mode"), now=ctx.now)
    if account.get("mode") == "live" and account["status"] == "ACTIVE":
        failure = _recheck_live_account(ctx, client, account["_id"], account.get("peyBankAccountId"))
        if failure:
            return fail(failure)
    guard = guard_input_for(
        {
            "kind": kind,
            "amountCentavos": attempt["amountCentavos"],
            "phone": attempt.get("phone"),
            "charge": charge,
            "lease": lease,
            "account": account,
            "hasPendingAttemptOfKind": data["hasPendingAttemptOfKind"],
            "allowList": data["allowList"],
        }
    )
    request = {
        "concept": concept_for_charge(charge, data["unitLabel"]),
        "expiration": attempt["expirationSeconds"],
        "numRef": attempt["numRef"],
        "bankAccountId": account.get("peyBankAccountId") or "",
        "metadata": {"chargeId": charge["_id"], "attemptId": attempt_id, "env": data["env"]},
    }

    if kind == "push":
        if not attempt.get("phone"):
            return fail({"failureCode": "GUARD_PHONE_NOT_ALLOWED"})
        result = guarded_create_push(client, {**guard, "kind": "push", "phone": attempt["phone"]}, request)
        if not result["ok"]:
            return fail({"failureCode": result["guard"]} if "guard" in result else _pey_failure(result))
        pending = {"peyTransactionId": result["transactionId"], "peyCodiId": result["codiId"]}
    else:
        result = guarded_create_qr(client, {**guard, "kind": "qr"}, request)
        if not result["ok"]:
            return fail({"failureCode": result["guard"]} if "guard" in result else _pey_failure(result))
        pending = {"peyQrId": result["id"], "qrString": result["qrString"]}

    marked = ctx.run_mutation("pey/attempts:markPending", {"attemptId": attempt_id, **pending})
    autopay = fake_autopay_seconds()
    if marked and client.mode == "fake" and autopay > 0:
        ctx.scheduler.run_after(autopay * 1000, "devtools:autopay", {"attemptId": attempt_id})
    return None


@internal_action("pey/actions:sendPush", args={"attemptId": v.id("payment_attempts")})
def send_push(ctx, args):
    """No automatic retry: retrying a push that Pey may have accepted could ask for the money twice."""
    return _send(ctx, args["attemptId"], "push")


@internal_action("pey/actions:createQr", args={"attemptId": v.id("payment_attempts")})
def create_qr(ctx, args):
    return _send(ctx, args["attemptId"], "qr")
