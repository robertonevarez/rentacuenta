"""convex/tenantPage.ts: the tenant web page `/t/[token]`. The landlord holds this link, so it never
carries the score, phones, the CLABE or the landlord's full name; and it only ever shows the one
lease of the link."""

from __future__ import annotations

from rc import v
from rc.lib.charges import is_rent
from rc.lib.leases import lease_allows_payment
from rc.lib.names import first_name
from rc.lib.payments import charge_context, is_open_attempt, open_attempt, period_label, request_payment
from rc.lib.status import badge_for
from rc.runtime import app_error, mutation, query

HISTORY_LENGTH = 12


def _unavailable() -> dict:
    return {"status": "unavailable"}


def resolve_link(ctx, token: str) -> dict | None:
    """The link's tenant row and lease when the token is known and not revoked."""
    if not token:
        return None
    link = ctx.db.query("tenant_links").with_index("by_token", token).unique()
    if not link or link.get("revokedAt") is not None:
        return None
    lease = ctx.db.get(link["leaseId"])
    tenant = ctx.db.get(link["tenantId"])
    if not lease or not tenant or lease["tenantId"] != tenant["_id"]:
        return None
    return {"link": link, "lease": lease, "tenant": tenant}


def _put(out: dict, doc: dict, *keys: str) -> dict:
    for k in keys:
        if doc.get(k) is not None:
            out[k] = doc[k]
    return out


def latest_attempt_view(ctx, charge_id: str, now: float) -> dict | None:
    attempt = ctx.db.query("payment_attempts").with_index("by_charge", charge_id).order("desc").first()
    if not attempt:
        return None
    is_open = is_open_attempt(attempt, now)
    out = {"_id": attempt["_id"], "kind": attempt["kind"], "status": attempt["status"]}
    if is_open and attempt.get("expiresAt") is not None:
        out["expiresAt"] = attempt["expiresAt"]
    if is_open and attempt["kind"] == "qr" and attempt.get("qrString") is not None:
        out["qrString"] = attempt["qrString"]
    return out


@query("tenantPage:get", args={"token": v.string()})
def get(ctx, args):
    """Tenant first name, unit, landlord first name, the charge to pay now and the last 12 months,
    or {status: "unavailable"} for an unknown or revoked token. The current charge is the oldest
    unpaid rent the tenant can still pay; when every month is paid, the newest one. `extras` are
    the unpaid "Otros cobros" the tenant can pay, oldest due first; paid extras join the history."""
    found = resolve_link(ctx, args["token"])
    if not found:
        return _unavailable()
    lease, tenant = found["lease"], found["tenant"]
    unit = ctx.db.get(lease["unitId"])
    landlord = ctx.db.get(lease["landlordId"])
    charges = ctx.db.query("charges").with_index("by_lease_period", lease["_id"]).order("desc").collect()
    rent = [c for c in charges if is_rent(c)]
    extras = [c for c in charges if not is_rent(c)]
    unpaid = [c for c in rent if c["status"] != "paid" and lease_allows_payment(lease, c)]
    current = unpaid[-1] if unpaid else (rent[0] if rent else None)
    unpaid_extras = sorted(
        (c for c in extras if c["status"] != "paid" and lease_allows_payment(lease, c)),
        key=lambda c: (c["dueDate"], c["_creationTime"]),
    )
    history = sorted(
        [*rent[:HISTORY_LENGTH], *[c for c in extras if c["status"] == "paid"]],
        key=lambda c: (c["dueDate"], c["_creationTime"]),
        reverse=True,
    )
    now = ctx.now()
    current_view = None
    if current:
        current_view = _put(
            {
                "_id": current["_id"],
                "period": current["period"],
                "periodLabel": period_label(current["period"]),
                "amountCentavos": current["amountCentavos"],
                "dueDate": current["dueDate"],
                "status": current["status"],
            },
            current,
            "paidVia",
            "paidDate",
        )
        current_view["badge"] = badge_for(current)
        current_view["payable"] = current["status"] != "paid" and lease_allows_payment(lease, current)
        current_view["latestAttempt"] = latest_attempt_view(ctx, current["_id"], now)
    return {
        "status": "ok",
        "tenantFirstName": first_name(tenant["name"]),
        "unitLabel": (unit or {}).get("label") or "",
        "landlordFirstName": first_name((landlord or {}).get("name")),
        "leaseStatus": lease["status"],
        "rentCentavos": lease["rentCentavos"],
        "dueDay": lease["dueDay"],
        "currentCharge": current_view,
        "unpaidCount": len(unpaid),
        "extras": [
            {
                "_id": c["_id"],
                "label": c.get("label") or "",
                "period": c["period"],
                "amountCentavos": c["amountCentavos"],
                "dueDate": c["dueDate"],
                "status": c["status"],
                "badge": badge_for(c),
                "latestAttempt": latest_attempt_view(ctx, c["_id"], now),
            }
            for c in unpaid_extras
        ],
        "history": [
            _put(
                {"_id": c["_id"], "kind": c.get("kind") or "rent"},
                c,
                "label",
            )
            | _put(
                {
                    "period": c["period"],
                    "periodLabel": period_label(c["period"]),
                    "dueDate": c["dueDate"],
                    "amountCentavos": c["amountCentavos"],
                    "status": c["status"],
                },
                c,
                "paidVia",
                "paidDate",
            )
            | {"badge": badge_for(c)}
            for c in history
        ],
    }


def payable_charge(ctx, token: str, charge_id: str) -> dict:
    """The link's lease and the charge, checked for paying from the web; NO_ENCONTRADO otherwise."""
    found = resolve_link(ctx, token)
    charge = ctx.db.get(charge_id) if found else None
    if not found or not charge or charge["leaseId"] != found["lease"]["_id"]:
        raise app_error("NO_ENCONTRADO")
    lease, account = charge_context(ctx, charge)
    if not lease_allows_payment(lease, charge):
        raise app_error("RENTA_TERMINADA")
    if charge["status"] == "paid":
        raise app_error("YA_PAGADO")
    return {"tenant": found["tenant"], "charge": charge, "lease": lease, "account": account}


@mutation("tenantPage:pagarPush", args={"token": v.string(), "chargeId": v.id("charges")})
def pagar_push(ctx, args):
    """"Enviar a mi celular" on the web page: a push to the tenant row's celular."""
    p = payable_charge(ctx, args["token"], args["chargeId"])
    res = request_payment(
        ctx,
        {
            "charge": p["charge"],
            "lease": p["lease"],
            "account": p["account"],
            "kind": "push",
            "phone": p["tenant"].get("phone"),
            "initiatedBy": "tenant_web",
        },
        "throw",
    )
    return {"attemptId": res["attemptId"]}


@mutation("tenantPage:pagarQr", args={"token": v.string(), "chargeId": v.id("charges")})
def pagar_qr(ctx, args):
    """"Pagar con código QR" on the web page, to scan with the bank app on the phone. An open QR for
    the charge is returned instead of creating another."""
    p = payable_charge(ctx, args["token"], args["chargeId"])
    charge = p["charge"]
    open_ = open_attempt(ctx, charge["_id"], "qr", ctx.now())
    if open_:
        return {"attemptId": open_["_id"]}
    res = request_payment(
        ctx,
        {"charge": charge, "lease": p["lease"], "account": p["account"], "kind": "qr", "initiatedBy": "tenant_web"},
        "throw",
    )
    return {"attemptId": res["attemptId"]}


@query("tenantPage:attempt", args={"token": v.string(), "attemptId": v.id("payment_attempts")})
def attempt(ctx, args):
    """One request of the link's lease, live (QR, countdown, paid). Null for anything else."""
    found = resolve_link(ctx, args["token"])
    att = ctx.db.get(args["attemptId"]) if found else None
    charge = ctx.db.get(att["chargeId"]) if att else None
    if not found or not att or not charge or charge["leaseId"] != found["lease"]["_id"]:
        return None
    out = {"_id": att["_id"], "kind": att["kind"], "status": att["status"]}
    _put(out, att, "qrString", "expiresAt", "failureCode")
    out["amountCentavos"] = att["amountCentavos"]
    out["chargeId"] = charge["_id"]
    out["chargeStatus"] = charge["status"]
    paid_at = att.get("paidAt") if att.get("paidAt") is not None else charge.get("paidAt")
    if paid_at is not None:
        out["paidAt"] = paid_at
    return out
