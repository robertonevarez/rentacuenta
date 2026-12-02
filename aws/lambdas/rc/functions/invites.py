"""Port of convex/invites.ts. A tenant invites their landlord by celular; the landlord accepts in
the app (docs/architecture.md section 3)."""

from __future__ import annotations

from rc import v
from rc.lib.app_state import stored_today
from rc.lib.auth import require_user, require_user_for_write
from rc.lib.charges import ensure_charge, lease_covers_period, lease_start_date_for
from rc.lib.crypto import new_url_token
from rc.lib.env import public_web_url
from rc.lib.errors import app_error
from rc.lib.leases import create_tenant_link, usable_account, validate_terms
from rc.lib.names import first_name
from rc.lib.time import add_days, period_of
from rc.lib.validation import is_valid_phone, normalize_phone
from rc.runtime import mutation, query

INVITE_TTL_MS = 14 * 86_400_000
MAX_START_DAYS_AHEAD = 366


def invite_status(invite: dict, now: float) -> str:
    """Expiry is computed when read; the midnight job writes it later."""
    return "expired" if invite["status"] == "pending" and invite["expiresAt"] <= now else invite["status"]


def _invite_url(token: str) -> str:
    return f"{public_web_url()}/i/{token}"


def _clean_text(text: str | None, max_len: int) -> str | None:
    trimmed = text.strip() if text is not None else None
    if trimmed and len(trimmed) > max_len:
        raise app_error("DATOS_INVALIDOS")
    return trimmed or None


@mutation(
    "invites:create",
    args={
        "sessionToken": v.string(),
        "landlordPhone": v.string(),
        "landlordName": v.optional(v.string()),
        "unitLabel": v.string(),
        "rentCentavos": v.number(),
        "dueDay": v.number(),
        "startDate": v.string(),
    },
)
def create(ctx, args):
    """"Invitar a mi arrendador". The start date must be one a lease could start on today (see
    lease_start_date_for) or later, up to a year ahead; acceptance moves it forward if it has passed."""
    user = require_user_for_write(ctx, args["sessionToken"])
    landlord_phone = normalize_phone(args["landlordPhone"])
    if not is_valid_phone(landlord_phone):
        raise app_error("TELEFONO_INVALIDO")
    if landlord_phone == user["phone"]:
        raise app_error("TELEFONO_PROPIO")
    landlord_name = _clean_text(args.get("landlordName"), 120)
    unit_label = _clean_text(args["unitLabel"], 80)
    if not unit_label:
        raise app_error("DATOS_INVALIDOS")
    validate_terms(args["rentCentavos"], args["dueDay"], args["startDate"])
    today = stored_today(ctx)
    if args["startDate"] < lease_start_date_for(today, args["dueDay"]) or args["startDate"] > add_days(today, MAX_START_DAYS_AHEAD):
        raise app_error("DATOS_INVALIDOS")
    now = ctx.now()
    token = new_url_token()
    expires_at = now + INVITE_TTL_MS
    doc = {
        "fromUserId": user["_id"],
        "landlordPhone": landlord_phone,
        "unitLabel": unit_label,
        "rentCentavos": args["rentCentavos"],
        "dueDay": args["dueDay"],
        "startDate": args["startDate"],
        "token": token,
        "status": "pending",
        "createdAt": now,
        "expiresAt": expires_at,
    }
    if landlord_name is not None:
        doc["landlordName"] = landlord_name
    invite_id = ctx.db.insert("invites", doc)
    return {"inviteId": invite_id, "token": token, "url": _invite_url(token), "expiresAt": expires_at}


@query("invites:listMine", args={"sessionToken": v.string()})
def list_mine(ctx, args):
    """Invites the signed-in tenant sent, newest first."""
    user = require_user(ctx, args["sessionToken"])
    invites = ctx.db.query("invites").with_index("by_from", user["_id"]).order("desc").collect()
    now = ctx.now()
    out = []
    for invite in invites:
        row = {
            "_id": invite["_id"],
            "landlordPhone": invite["landlordPhone"],
            "unitLabel": invite["unitLabel"],
            "rentCentavos": invite["rentCentavos"],
            "dueDay": invite["dueDay"],
            "startDate": invite["startDate"],
            "status": invite_status(invite, now),
            "token": invite["token"],
            "url": _invite_url(invite["token"]),
            "createdAt": invite["createdAt"],
            "expiresAt": invite["expiresAt"],
        }
        for key in ("landlordName", "respondedAt"):
            if invite.get(key) is not None:
                row[key] = invite[key]
        out.append(row)
    return out


@query("invites:listForMe", args={"sessionToken": v.string()})
def list_for_me(ctx, args):
    """Pending, unexpired invites to the signed-in person's celular, newest first."""
    user = require_user(ctx, args["sessionToken"])
    invites = ctx.db.query("invites").with_index("by_landlord_phone", user["phone"], "pending").collect()
    now = ctx.now()
    open_ = sorted((i for i in invites if invite_status(i, now) == "pending"), key=lambda i: -i["createdAt"])
    out = []
    for invite in open_:
        frm = ctx.db.get(invite["fromUserId"])
        out.append(
            {
                "_id": invite["_id"],
                "fromName": frm["name"] if frm else "",
                "fromPhone": frm["phone"] if frm else "",
                "unitLabel": invite["unitLabel"],
                "rentCentavos": invite["rentCentavos"],
                "dueDay": invite["dueDay"],
                "startDate": invite["startDate"],
                "createdAt": invite["createdAt"],
                "expiresAt": invite["expiresAt"],
            }
        )
    return out


def _open_invite_for(ctx, invite_id: str, user: dict) -> dict:
    """The invite when it is addressed to `user` and still pending."""
    invite = ctx.db.get(invite_id)
    if not invite or invite["landlordPhone"] != user["phone"]:
        raise app_error("NO_ENCONTRADO")
    if invite_status(invite, ctx.now()) != "pending":
        raise app_error("INVITACION_NO_DISPONIBLE")
    return invite


@mutation(
    "invites:accept",
    args={"sessionToken": v.string(), "inviteId": v.id("invites"), "bankAccountId": v.id("bank_accounts")},
)
def accept(ctx, args):
    """The landlord accepts: creates the unit, the tenant row (or reuses the landlord's row with the
    inviter's celular) linked to the inviter, the lease, its tenant link and this month's charge when
    the lease covers it. The start date follows leases.create: never before the earliest start
    allowed today."""
    user = require_user_for_write(ctx, args["sessionToken"])
    invite = _open_invite_for(ctx, args["inviteId"], user)
    inviter = ctx.db.get(invite["fromUserId"])
    if not inviter:
        raise app_error("INVITACION_NO_DISPONIBLE")
    if inviter["phone"] == user["phone"]:
        raise app_error("TELEFONO_PROPIO")
    usable_account(ctx, user, args["bankAccountId"], invite["rentCentavos"])
    today = stored_today(ctx)
    earliest = lease_start_date_for(today, invite["dueDay"])
    start_date = invite["startDate"] if invite["startDate"] > earliest else earliest
    validate_terms(invite["rentCentavos"], invite["dueDay"], start_date)

    now = ctx.now()
    unit_id = ctx.db.insert("units", {"landlordId": user["_id"], "label": invite["unitLabel"], "createdAt": now})
    existing = next(
        (t for t in ctx.db.query("tenants").with_index("by_phone", inviter["phone"]).collect() if t["landlordId"] == user["_id"]),
        None,
    )
    if existing:
        tenant_id = existing["_id"]
        if existing.get("userId") != inviter["_id"]:
            ctx.db.patch(existing["_id"], {"userId": inviter["_id"]})
    else:
        tenant_id = ctx.db.insert(
            "tenants",
            {
                "landlordId": user["_id"],
                "name": inviter["name"],
                "phone": inviter["phone"],
                "userId": inviter["_id"],
                "createdAt": now,
            },
        )
    lease_id = ctx.db.insert(
        "leases",
        {
            "landlordId": user["_id"],
            "unitId": unit_id,
            "tenantId": tenant_id,
            "bankAccountId": args["bankAccountId"],
            "rentCentavos": invite["rentCentavos"],
            "dueDay": invite["dueDay"],
            "startDate": start_date,
            "status": "active",
            "createdFrom": "invite",
        },
    )
    lease = ctx.db.get(lease_id)
    create_tenant_link(ctx, lease, user["_id"])
    period = period_of(today)
    if lease_covers_period(lease, period):
        ensure_charge(ctx, lease, period)
    ctx.db.patch(
        invite["_id"],
        {"status": "accepted", "acceptedByUserId": user["_id"], "leaseId": lease_id, "respondedAt": now},
    )
    return {"leaseId": lease_id, "unitId": unit_id, "tenantId": tenant_id}


@mutation("invites:decline", args={"sessionToken": v.string(), "inviteId": v.id("invites")})
def decline(ctx, args):
    user = require_user_for_write(ctx, args["sessionToken"])
    invite = _open_invite_for(ctx, args["inviteId"], user)
    ctx.db.patch(invite["_id"], {"status": "declined", "respondedAt": ctx.now()})
    return None


@mutation("invites:revoke", args={"sessionToken": v.string(), "inviteId": v.id("invites")})
def revoke(ctx, args):
    """The tenant withdraws a pending invite. Revoking an already revoked invite is a no-op."""
    user = require_user_for_write(ctx, args["sessionToken"])
    invite = ctx.db.get(args["inviteId"])
    if not invite or invite["fromUserId"] != user["_id"]:
        raise app_error("NO_ENCONTRADO")
    status = invite_status(invite, ctx.now())
    if status == "revoked":
        return None
    if status != "pending":
        raise app_error("INVITACION_NO_DISPONIBLE")
    ctx.db.patch(invite["_id"], {"status": "revoked", "respondedAt": ctx.now()})
    return None


@query("invites:getPublic", args={"token": v.string()})
def get_public(ctx, args):
    """`/i/[token]`: who invited and for which property. Unknown, revoked and expired invites all read
    `{ status: "unavailable" }`."""
    token = args["token"]
    invite = ctx.db.query("invites").with_index("by_token", token).unique() if token else None
    status = invite_status(invite, ctx.now()) if invite else None
    if not invite or status is None or status in ("revoked", "expired"):
        return {"status": "unavailable"}
    frm = ctx.db.get(invite["fromUserId"])
    return {
        "status": status,
        "fromFirstName": first_name(frm["name"] if frm else None),
        "unitLabel": invite["unitLabel"],
        "expiresAt": invite["expiresAt"],
    }
