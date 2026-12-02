"""Port of convex/leases.ts."""

from __future__ import annotations

from rc import v
from rc.lib.accounts import account_status, is_test_clabe
from rc.lib.app_state import stored_today
from rc.lib.auth import assert_owned, require_user, require_user_for_write
from rc.lib.charges import (
    ensure_charge,
    lease_covers_period,
    lease_start_date_for,
    remove_charges_after_end,
    sync_current_charge,
)
from rc.lib.errors import app_error
from rc.lib.leases import create_tenant_link, usable_account, validate_terms
from rc.lib.links import revoke_lease_links
from rc.lib.time import is_valid_date, period_of
from rc.runtime import mutation, query


def _project_lease(ctx, lease: dict) -> dict:
    unit = ctx.db.get(lease["unitId"])
    tenant = ctx.db.get(lease["tenantId"])
    account = ctx.db.get(lease["bankAccountId"])
    row = {
        "_id": lease["_id"],
        "unitId": lease["unitId"],
        "unitLabel": unit["label"] if unit else "",
        "tenantId": lease["tenantId"],
        "tenantName": tenant["name"] if tenant else "",
        "tenantPhone": tenant["phone"] if tenant else "",
        "bankAccountId": lease["bankAccountId"],
        "bankAccountAlias": account["alias"] if account else "",
        "bankAccountStatus": account_status(account) if account else "ERROR",
        "rentCentavos": lease["rentCentavos"],
        "dueDay": lease["dueDay"],
        "startDate": lease["startDate"],
        "status": lease["status"],
        "createdFrom": lease["createdFrom"],
    }
    if lease.get("endDate") is not None:
        row["endDate"] = lease["endDate"]
    return row


@query("leases:list", args={"sessionToken": v.string()})
def list_(ctx, args):
    user = require_user(ctx, args["sessionToken"])
    leases = ctx.db.query("leases").with_index("by_landlord", user["_id"]).collect()
    return [_project_lease(ctx, l) for l in leases]


@query("leases:getForLandlord", args={"sessionToken": v.string(), "leaseId": v.id("leases")})
def get_for_landlord(ctx, args):
    user = require_user(ctx, args["sessionToken"])
    lease = assert_owned(ctx.db.get(args["leaseId"]), user)
    return _project_lease(ctx, lease)


@mutation(
    "leases:create",
    args={
        "sessionToken": v.string(),
        "unitId": v.id("units"),
        "tenantId": v.id("tenants"),
        "bankAccountId": v.id("bank_accounts"),
        "rentCentavos": v.number(),
        "dueDay": v.number(),
        "startDate": v.string(),
        "endDate": v.optional(v.string()),
    },
)
def create(ctx, args):
    user = require_user_for_write(ctx, args["sessionToken"])
    unit = assert_owned(ctx.db.get(args["unitId"]), user)
    if unit.get("archivedAt") is not None:
        raise app_error("DATOS_INVALIDOS")
    assert_owned(ctx.db.get(args["tenantId"]), user)
    usable_account(ctx, user, args["bankAccountId"], args["rentCentavos"])
    validate_terms(args["rentCentavos"], args["dueDay"], args["startDate"], args.get("endDate"))
    today = stored_today(ctx)
    if args["startDate"] != lease_start_date_for(today, args["dueDay"]):
        raise app_error("DATOS_INVALIDOS")
    mine = ctx.db.query("leases").with_index("by_landlord", user["_id"]).collect()
    if any(l["unitId"] == unit["_id"] and l["status"] == "active" for l in mine):
        raise app_error("UNIDAD_OCUPADA")
    doc = {
        "landlordId": user["_id"],
        "unitId": args["unitId"],
        "tenantId": args["tenantId"],
        "bankAccountId": args["bankAccountId"],
        "rentCentavos": args["rentCentavos"],
        "dueDay": args["dueDay"],
        "startDate": args["startDate"],
        "status": "active",
        "createdFrom": "landlord",
    }
    if args.get("endDate") is not None:
        doc["endDate"] = args["endDate"]
    lease_id = ctx.db.insert("leases", doc)
    lease = ctx.db.get(lease_id)
    create_tenant_link(ctx, lease, user["_id"])
    period = period_of(today)
    if lease_covers_period(lease, period):
        ensure_charge(ctx, lease, period)
    return lease_id


@mutation(
    "leases:update",
    args={
        "sessionToken": v.string(),
        "leaseId": v.id("leases"),
        "rentCentavos": v.optional(v.number()),
        "dueDay": v.optional(v.number()),
        "bankAccountId": v.optional(v.id("bank_accounts")),
        "endDate": v.optional(v.string()),
    },
)
def update(ctx, args):
    user = require_user_for_write(ctx, args["sessionToken"])
    lease = assert_owned(ctx.db.get(args["leaseId"]), user)
    if lease["status"] != "active":
        raise app_error("DATOS_INVALIDOS")

    def pick(key):
        return args[key] if args.get(key) is not None else lease.get(key)

    nxt = {
        "rentCentavos": pick("rentCentavos"),
        "dueDay": pick("dueDay"),
        "endDate": pick("endDate"),
        "bankAccountId": pick("bankAccountId"),
    }
    validate_terms(nxt["rentCentavos"], nxt["dueDay"], lease["startDate"], nxt["endDate"])
    # The current account is rechecked only for the test-CLABE rent rule; one that has since failed
    # stays allowed so the landlord can still change the rent or end date.
    if args.get("bankAccountId"):
        usable_account(ctx, user, nxt["bankAccountId"], nxt["rentCentavos"])
    elif nxt["rentCentavos"] != lease["rentCentavos"]:
        account = ctx.db.get(lease["bankAccountId"])
        if account and account.get("mode") == "live" and is_test_clabe(account) and nxt["rentCentavos"] != 1:
            raise app_error("CLABE_DE_PRUEBA")
    ctx.db.patch(lease["_id"], nxt)
    updated = ctx.db.get(lease["_id"])
    if nxt["endDate"] != lease.get("endDate"):
        remove_charges_after_end(ctx, updated)
    if (
        nxt["rentCentavos"] != lease["rentCentavos"]
        or nxt["dueDay"] != lease["dueDay"]
        or nxt["bankAccountId"] != lease["bankAccountId"]
        or nxt["endDate"] != lease.get("endDate")
    ):
        sync_current_charge(ctx, updated, stored_today(ctx))
    return None


@mutation("leases:end", args={"sessionToken": v.string(), "leaseId": v.id("leases"), "endDate": v.optional(v.string())})
def end(ctx, args):
    """An end date in the future keeps the lease active until the midnight job passes it, so the
    months before it are still charged; an end date today or earlier ends it now."""
    user = require_user_for_write(ctx, args["sessionToken"])
    lease = assert_owned(ctx.db.get(args["leaseId"]), user)
    today = stored_today(ctx)
    end_date = args["endDate"] if args.get("endDate") is not None else today
    if not is_valid_date(end_date) or end_date < lease["startDate"]:
        raise app_error("DATOS_INVALIDOS")
    ends_now = end_date <= today
    ctx.db.patch(lease["_id"], {"status": "ended", "endDate": end_date} if ends_now else {"endDate": end_date})
    remove_charges_after_end(ctx, ctx.db.get(lease["_id"]))
    if ends_now:
        revoke_lease_links(ctx, lease)
    return None
