"""Phone sign-in with SMS codes, sessions and the demo account picker (convex/auth.ts)."""

from __future__ import annotations

from rc import v
from rc.lib.app_state import stored_today
from rc.lib.auth import SESSION_TTL_MS, renew_session_for, require_user
from rc.lib.crypto import constant_time_equal, new_session_token, sha256_hex
from rc.lib.demo_cast import demo_role_title
from rc.lib.env import app_env, pey_mode, sms_mode, sms_static_code
from rc.lib.errors import app_error
from rc.lib.login_codes import check_login_code
from rc.lib.sms_code import (
    CODE_TTL_MS,
    MAX_CODE_ATTEMPTS,
    MAX_CODES_PER_HOUR,
    RESEND_AFTER_MS,
    SIGNUP_TTL_MS,
    hash_code,
    is_code_shaped,
    new_code,
)
from rc.lib.validation import is_valid_phone, normalize_phone
from rc.runtime import mutation, query

HOUR_MS = 60 * 60_000


def public_user(user: dict) -> dict:
    return {"_id": user["_id"], "phone": user["phone"], "name": user["name"]}


def create_session(ctx, user_id: str, device_label: str | None = None) -> str:
    session_token = new_session_token()
    now = ctx.now()
    session = {
        "userId": user_id,
        "tokenHash": sha256_hex(session_token),
        "createdAt": now,
        "expiresAt": now + SESSION_TTL_MS,
        "lastUsedAt": now,
    }
    if device_label is not None:
        session["deviceLabel"] = device_label
    ctx.db.insert("sessions", session)
    return session_token


def user_by_phone(ctx, phone: str):
    return ctx.db.query("users").with_index("by_phone", phone).unique()


def code_limit_applies(ctx, phone: str, sms: str) -> bool:
    """The hourly code limit is off only for the seeded demo accounts of the dev demo, so showing
    the app does not lock them out. Prod and every other phone keep it."""
    if app_env() != "dev" or sms != "static":
        return True
    user = user_by_phone(ctx, phone)
    return not (user and user.get("seeded"))


def is_open(row: dict, now: float) -> bool:
    return (
        row.get("usedAt") is None
        and row.get("verifiedAt") is None
        and row["expiresAt"] > now
        and row["attempts"] < MAX_CODE_ATTEMPTS
    )


@mutation("auth:requestCode", args={"phone": v.string()})
def request_code(ctx, args):
    """Starts phone sign-in: issues a 6-digit code for the phone. In static mode (the demo) no SMS is
    sent and the response carries the fixed code so the app can show it. `isNewUser` tells the app
    whether a name step follows the code."""
    phone = normalize_phone(args["phone"])
    if not is_valid_phone(phone):
        raise app_error("TELEFONO_INVALIDO")
    sms = sms_mode()
    # No SMS provider is wired up yet; live mode refuses rather than pretending to send.
    if sms == "live":
        raise app_error("SMS_NO_DISPONIBLE")
    now = ctx.now()
    recent = ctx.db.query("sms_codes").with_index("by_phone", phone, gt=now - HOUR_MS).collect()
    last = recent[-1] if recent else None
    reuse_last = last is not None and now - last["createdAt"] < RESEND_AFTER_MS and is_open(last, now)
    if not reuse_last:
        if len(recent) >= MAX_CODES_PER_HOUR and code_limit_applies(ctx, phone, sms):
            raise app_error("DEMASIADOS_CODIGOS")
        for row in recent:
            if is_open(row, now):
                ctx.db.patch(row["_id"], {"usedAt": now})
        ctx.db.insert(
            "sms_codes",
            {
                "phone": phone,
                "codeHash": hash_code(phone, new_code()),
                "createdAt": now,
                "expiresAt": now + CODE_TTL_MS,
                "attempts": 0,
            },
        )
    user = user_by_phone(ctx, phone)
    out = {"isNewUser": user is None, "resendAfterMs": RESEND_AFTER_MS}
    if sms == "static":
        out["demoCode"] = sms_static_code()
    return out


@mutation("auth:verifyCode", args={"phone": v.string(), "code": v.string(), "deviceLabel": v.optional(v.string())})
def verify_code(ctx, args):
    """Checks the code. Wrong codes are returned as values, not thrown, so the attempt counter
    persists. A known phone gets a session; a new phone gets a sign-up token for the name step."""
    now = ctx.now()
    phone = normalize_phone(args["phone"])
    row = None
    if is_valid_phone(phone):
        row = ctx.db.query("sms_codes").with_index("by_phone", phone).order("desc").first()
    if not row or not is_open(row, now):
        return {"ok": False, "reason": "CODIGO_VENCIDO"}

    if sms_mode() == "invite":
        matches = check_login_code(ctx, phone, args["code"])
    else:
        matches = is_code_shaped(args["code"]) and constant_time_equal(hash_code(phone, args["code"]), row["codeHash"])
    if not matches:
        attempts = row["attempts"] + 1
        ctx.db.patch(row["_id"], {"attempts": attempts})
        if attempts >= MAX_CODE_ATTEMPTS:
            return {"ok": False, "reason": "CODIGO_VENCIDO"}
        return {"ok": False, "reason": "CODIGO_INCORRECTO", "attemptsLeft": MAX_CODE_ATTEMPTS - attempts}

    user = user_by_phone(ctx, phone)
    if user:
        ctx.db.patch(row["_id"], {"verifiedAt": now, "usedAt": now})
        session_token = create_session(ctx, user["_id"], args.get("deviceLabel"))
        return {"ok": True, "status": "signedIn", "sessionToken": session_token, "user": public_user(user)}
    signup_token = new_session_token()
    ctx.db.patch(row["_id"], {"verifiedAt": now, "signupTokenHash": sha256_hex(signup_token)})
    return {"ok": True, "status": "needsName", "signupToken": signup_token}


@mutation("auth:completeSignUp", args={"signupToken": v.string(), "name": v.string(), "deviceLabel": v.optional(v.string())})
def complete_sign_up(ctx, args):
    """Creates the account for a phone that just passed `verifyCode`, then signs it in."""
    name = args["name"].strip()
    if not name or len(name) > 120:
        raise app_error("DATOS_INVALIDOS")
    now = ctx.now()
    row = None
    if args["signupToken"]:
        row = ctx.db.query("sms_codes").with_index("by_signup_token", sha256_hex(args["signupToken"])).unique()
    if not row or row.get("usedAt") is not None or row.get("verifiedAt") is None or row["verifiedAt"] + SIGNUP_TTL_MS <= now:
        raise app_error("CODIGO_VENCIDO")
    # An invitation removed between the code step and the name step must not create the account.
    if sms_mode() == "invite" and not ctx.db.query("login_codes").with_index("by_phone", row["phone"]).first():
        raise app_error("CODIGO_VENCIDO")
    if user_by_phone(ctx, row["phone"]):
        raise app_error("TELEFONO_REGISTRADO")

    user_id = ctx.db.insert("users", {"phone": row["phone"], "name": name, "createdAt": now})
    ctx.db.patch(row["_id"], {"usedAt": now})
    for tenant in ctx.db.query("tenants").with_index("by_phone", row["phone"]).collect():
        if tenant.get("userId") is None:
            ctx.db.patch(tenant["_id"], {"userId": user_id})
    session_token = create_session(ctx, user_id, args.get("deviceLabel"))
    user = ctx.db.get(user_id)
    return {"sessionToken": session_token, "user": public_user(user)}


_ROLE_ORDER = {"arrendador": 0, "inquilino": 1, "sin_rentas": 2}


@query("auth:demoAccounts", args={})
def demo_accounts(ctx, args):
    """The seeded demo cast for the app's "¿Con qué cuenta entras?" picker: landlords first, then
    tenants, in seed order. Empty unless SMS runs in static mode, which prod never does: there anyone
    who knows a phone can already sign in with the fixed code, so listing the cast reveals nothing a
    demo viewer couldn't do. Only users with `seeded: true` are listed, never real sign-ups."""
    if sms_mode() != "static":
        return []
    users = ctx.db.query("users").with_index("by_seeded", True).collect()
    accounts = []
    for user in users:
        collected = len(
            [l for l in ctx.db.query("leases").with_index("by_landlord", user["_id"]).collect() if l["status"] == "active"]
        )
        paid_units: list[str] = []
        for tenant in ctx.db.query("tenants").with_index("by_user", user["_id"]).collect():
            for lease in ctx.db.query("leases").with_index("by_tenant", tenant["_id"]).collect():
                if lease["status"] != "active":
                    continue
                unit = ctx.db.get(lease["unitId"])
                if unit:
                    paid_units.append(unit["label"])
        role = "arrendador" if collected > 0 else "inquilino" if paid_units else "sin_rentas"
        if role == "arrendador":
            detail = f"{demo_role_title(user['name'], role)} · {collected} {'renta' if collected == 1 else 'rentas'}"
        elif role == "inquilino":
            detail = f"{demo_role_title(user['name'], role)} · {', '.join(paid_units)}"
        else:
            detail = "Sin rentas"
        accounts.append({"name": user["name"], "phone": user["phone"], "role": role, "detail": detail})
    # sorted() is stable, so seed order (Ana first) holds within a role.
    return sorted(accounts, key=lambda a: _ROLE_ORDER[a["role"]])


@mutation("auth:logOut", args={"sessionToken": v.string()})
def log_out(ctx, args):
    session = ctx.db.query("sessions").with_index("by_token_hash", sha256_hex(args["sessionToken"])).unique()
    if session:
        ctx.db.delete(session["_id"])
    return None


@mutation("auth:renewSession", args={"sessionToken": v.string()})
def renew_session(ctx, args):
    """Called by the app on launch and when it returns to the foreground: queries can't write, so this is
    what keeps a daily reader signed in. Writes at most once a day per session."""
    return {"expiresAt": renew_session_for(ctx, args["sessionToken"])}


@query("auth:me", args={"sessionToken": v.string()})
def me(ctx, args):
    user = require_user(ctx, args["sessionToken"])
    unit = ctx.db.query("units").with_index("by_landlord", user["_id"]).first()
    account = ctx.db.query("bank_accounts").with_index("by_landlord", user["_id"]).first()
    lease = ctx.db.query("leases").with_index("by_landlord", user["_id"]).first()
    tenant_row = ctx.db.query("tenants").with_index("by_user", user["_id"]).first()
    now = ctx.now()
    invites = ctx.db.query("invites").with_index("by_landlord_phone", user["phone"], "pending").collect()
    sent = ctx.db.query("invites").with_index("by_from", user["_id"]).collect()
    pending_invites = []
    for invite in invites:
        if invite["expiresAt"] <= now:
            continue
        sender = ctx.db.get(invite["fromUserId"])
        pending_invites.append(
            {
                "_id": invite["_id"],
                "fromName": sender["name"] if sender else "",
                "unitLabel": invite["unitLabel"],
                "rentCentavos": invite["rentCentavos"],
                "dueDay": invite["dueDay"],
                "startDate": invite["startDate"],
                "expiresAt": invite["expiresAt"],
            }
        )
    return {
        "user": public_user(user),
        "isLandlord": bool(unit or account or lease),
        "isTenant": bool(tenant_row),
        "pendingInvites": pending_invites,
        # Invites the caller sent to a landlord: any at all keeps "Invitaciones enviadas" in Cuenta, and a
        # pending one (not answered, revoked or expired) keeps Inicio off the first-run choices.
        "sentInvitesTotal": len(sent),
        "sentInvitesPending": len([i for i in sent if i["status"] == "pending" and i["expiresAt"] > now]),
        # The app shows "Simular pago" on pending requests while this deployment runs fake Pey.
        "fakePey": pey_mode() == "fake",
        # The server's date (Mexico City, or the demo date): the app's "today" for every date it shows or sends.
        "today": stored_today(ctx),
    }
