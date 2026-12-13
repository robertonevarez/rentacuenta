"""Port of convex/bankAccounts.ts."""

from __future__ import annotations

import re

from rc import v
from rc.lib.accounts import account_failure_code, account_status, is_unusable
from rc.lib.auth import require_user, require_user_for_write
from rc.lib.env import pey_mode
from rc.lib.errors import app_error
from rc.lib.pey.client import pey_client_for
from rc.lib.validation import PEY_TEST_CLABE, is_valid_clabe
from rc.runtime import internal_action, internal_mutation, internal_query, mutation, query

REGISTER_TIMEOUT_MS = 10 * 60_000

ENTITY = v.union(v.literal("PERSON"), v.literal("BUSINESS"))
PEY_CODI_STATUS = v.union(v.literal("PENDING"), v.literal("PROCESSING"), v.literal("ACTIVE"), v.literal("ERROR"))


def _project_account(account: dict, active_lease_count: int) -> dict:
    """Pey's raw error text stays on the server; clients explain each status, and `failureCode` when
    the account can't be used, in Spanish. `activeLeaseCount` lets the app alert only about the
    accounts active rentals pay into."""
    row = {
        "_id": account["_id"],
        "alias": account["alias"],
        "holderName": account["holderName"],
        "entity": account["entity"],
        "clabe": account["clabe"],
        "status": account_status(account),
        "activeLeaseCount": active_lease_count,
        "isPeyTestAccount": account["isPeyTestAccount"],
        "mode": account["mode"],
        "createdAt": account["createdAt"],
    }
    failure = account_failure_code(account)
    if failure is not None:
        row["failureCode"] = failure
    for key in ("activatedAt", "lastCheckedAt"):
        if account.get(key) is not None:
            row[key] = account[key]
    return row


@query("bankAccounts:listMine", args={"sessionToken": v.string()})
def list_mine(ctx, args):
    user = require_user(ctx, args["sessionToken"])
    rows = ctx.db.query("bank_accounts").with_index("by_landlord", user["_id"]).order("desc").collect()
    leases = ctx.db.query("leases").with_index("by_landlord", user["_id"]).collect()
    in_use: dict[str, int] = {}
    for lease in leases:
        if lease["status"] == "active":
            in_use[lease["bankAccountId"]] = in_use.get(lease["bankAccountId"], 0) + 1
    return [_project_account(row, in_use.get(row["_id"], 0)) for row in rows]


@mutation(
    "bankAccounts:register",
    args={
        "sessionToken": v.string(),
        "alias": v.string(),
        "holderName": v.string(),
        "clabe": v.string(),
        "entity": ENTITY,
    },
)
def register(ctx, args):
    user = require_user_for_write(ctx, args["sessionToken"])
    alias = args["alias"].strip()
    holder_name = args["holderName"].strip()
    clabe = re.sub(r"\s+", "", args["clabe"])
    if not alias or len(alias) > 255 or not holder_name or len(holder_name) > 255:
        raise app_error("DATOS_INVALIDOS")
    if not is_valid_clabe(clabe):
        raise app_error("CLABE_INVALIDA")
    mine = ctx.db.query("bank_accounts").with_index("by_landlord", user["_id"]).collect()
    # A failed or rejected copy can be added again; that is how the landlord retries.
    if any(a["clabe"] == clabe and not is_unusable(a) for a in mine):
        raise app_error("CLABE_REPETIDA")
    bank_account_id = ctx.db.insert(
        "bank_accounts",
        {
            "landlordId": user["_id"],
            "alias": alias,
            "holderName": holder_name,
            "entity": args["entity"],
            "clabe": clabe,
            "status": "REGISTERING",
            "isPeyTestAccount": clabe == PEY_TEST_CLABE,
            "mode": pey_mode(),
            "createdAt": ctx.now(),
        },
    )
    ctx.scheduler.run_after(0, "pey/actions:registerBankAccount", {"bankAccountId": bank_account_id})
    return bank_account_id


@internal_query("bankAccounts:getInternal", args={"bankAccountId": v.id("bank_accounts")})
def get_internal(ctx, args):
    return ctx.db.get(args["bankAccountId"])


@internal_mutation(
    "bankAccounts:applyRegisterResult",
    args={
        "bankAccountId": v.id("bank_accounts"),
        "result": v.union(
            v.object({"ok": v.literal(True), "peyBankAccountId": v.string(), "codiStatus": PEY_CODI_STATUS}),
            v.object({"ok": v.literal(False), "errorMessage": v.string()}),
        ),
    },
)
def apply_register_result(ctx, args):
    account = ctx.db.get(args["bankAccountId"])
    if not account or account["status"] != "REGISTERING":
        return None
    result = args["result"]
    now = ctx.now()
    if result["ok"]:
        patch = {"peyBankAccountId": result["peyBankAccountId"], "status": result["codiStatus"], "lastCheckedAt": now}
        if result["codiStatus"] == "ACTIVE":
            patch["activatedAt"] = now
        ctx.db.patch(args["bankAccountId"], patch)
    else:
        ctx.db.patch(
            args["bankAccountId"],
            {"status": "REGISTER_FAILED", "errorMessage": result["errorMessage"], "lastCheckedAt": now},
        )
    return None


@internal_mutation(
    "bankAccounts:applyStatus",
    args={
        "bankAccountId": v.id("bank_accounts"),
        "codiStatus": PEY_CODI_STATUS,
        "errorMessage": v.optional(v.string()),
    },
)
def apply_status(ctx, args):
    """Applies a polled Pey status. PENDING/PROCESSING rows take any status; an ACTIVE row can only
    fall to ERROR (CoDi® stopped accepting it). ERROR is terminal."""
    account = ctx.db.get(args["bankAccountId"])
    if not account:
        return False
    codi_status = args["codiStatus"]
    movable = (
        account["status"] in ("PENDING", "PROCESSING")
        or (account["status"] == "ACTIVE" and codi_status == "ERROR")
    )
    if not movable:
        return False
    now = ctx.now()
    patch = {
        "status": codi_status,
        "lastCheckedAt": now,
        "errorMessage": (args.get("errorMessage") or "Error de registro en CoDi®") if codi_status == "ERROR" else None,
    }
    if codi_status == "ACTIVE":
        patch["activatedAt"] = now
    ctx.db.patch(args["bankAccountId"], patch)
    return account["status"] != codi_status


@internal_query("bankAccounts:listPendingForPoll", args={})
def list_pending_for_poll(ctx, args):
    pending = ctx.db.query("bank_accounts").with_index("by_status", "PENDING").collect()
    processing = ctx.db.query("bank_accounts").with_index("by_status", "PROCESSING").collect()
    # Live ACTIVE accounts that active leases pay into are rechecked, since Pey sends no webhook
    # when one falls to ERROR. Fake accounts never fall, so they are left alone.
    leases = ctx.db.query("leases").with_index("by_status", "active").collect()
    in_use = []
    seen = set()
    for lease in leases:
        account_id = lease["bankAccountId"]
        if account_id in seen:
            continue
        seen.add(account_id)
        account = ctx.db.get(account_id)
        if account and account["status"] == "ACTIVE" and account.get("mode") == "live":
            in_use.append(account)
    rows = []
    for a in [*pending, *processing, *in_use]:
        row = {"_id": a["_id"], "mode": a["mode"]}
        if a.get("peyBankAccountId") is not None:
            row["peyBankAccountId"] = a["peyBankAccountId"]
        rows.append(row)
    return rows


@internal_mutation("bankAccounts:failStuckRegistering", args={})
def fail_stuck_registering(ctx, args):
    """A REGISTERING row whose registration action never reported back is failed so it doesn't hang.
    Runs every 10 minutes on its own cron (the REGISTERING index is almost always empty) and before
    each 3-hourly poll."""
    now = ctx.now()
    registering = ctx.db.query("bank_accounts").with_index("by_status", "REGISTERING").collect()
    failed = 0
    for account in registering:
        if account.get("peyBankAccountId") or account["createdAt"] > now - REGISTER_TIMEOUT_MS:
            continue
        ctx.db.patch(
            account["_id"],
            {
                "status": "REGISTER_FAILED",
                "errorMessage": "REGISTER_TIMEOUT: no response from the registration call",
                "lastCheckedAt": now,
            },
        )
        failed += 1
    return failed


@internal_action("bankAccounts:pollPending", args={})
def poll_pending(ctx, args):
    ctx.run_mutation("bankAccounts:failStuckRegistering", {})
    accounts = ctx.run_query("bankAccounts:listPendingForPoll", {})
    checked = 0
    for account in accounts:
        if not account.get("peyBankAccountId"):
            continue
        result = pey_client_for(account["mode"], ctx.now).get_bank_account(account["peyBankAccountId"])
        if result["ok"]:
            apply = {"bankAccountId": account["_id"], "codiStatus": result["codiStatus"]}
            if result.get("errorMessage") is not None:
                apply["errorMessage"] = result["errorMessage"]
            ctx.run_mutation("bankAccounts:applyStatus", apply)
            checked += 1
        elif result["type"] == "BANK_ACCOUNT_NOT_FOUND":
            ctx.run_mutation(
                "bankAccounts:applyStatus",
                {
                    "bankAccountId": account["_id"],
                    "codiStatus": "ERROR",
                    "errorMessage": f"{result['type']}: {result['message']}",
                },
            )
            checked += 1
        else:
            print(f"Bank account poll failed for {account['_id']}: {result['type']}")
    return {"checked": checked, "total": len(accounts)}
