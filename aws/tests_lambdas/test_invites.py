"""Port of convex/invites.test.ts."""

import pytest

from b2_util import get, match, rejects
from helpers import next_phone, setup, sign_up, valid_clabe

NOW_ISO = "2026-11-17T18:00:00Z"
DAY = 86_400_000


@pytest.fixture
def t():
    return setup(now_iso=NOW_ISO)


def active_account(t, session_token):
    bank_account_id = t.mutation(
        "bankAccounts:register",
        {"sessionToken": session_token, "alias": "BBVA", "holderName": "Carlos Ramírez", "clabe": valid_clabe(), "entity": "PERSON"},
    )
    t.run(lambda ctx: ctx.db.patch(bank_account_id, {"status": "ACTIVE", "peyBankAccountId": f"fake_{bank_account_id}"}))
    return bank_account_id


def invited(t, due_day=20, start_date="2026-11-17"):
    """Ana invites the landlord's celular for Depto 3, $12,500 on the 20th, from today."""
    tenant = sign_up(t, name="Ana López")
    landlord_phone = next_phone()
    created = t.mutation(
        "invites:create",
        {
            "sessionToken": tenant["token"],
            "landlordPhone": f"+52 {landlord_phone}",
            "landlordName": " Carlos ",
            "unitLabel": " Depto 3 ",
            "rentCentavos": 1_250_000,
            "dueDay": due_day,
            "startDate": start_date,
        },
    )
    return {"tenant": tenant, "landlordPhone": landlord_phone, **created}


# ---------------------------------------------------------------- invites.create

def test_stores_pending_invite_for_14_days_with_public_url(t):
    i = invited(t)
    assert i["url"] == f"https://rentacuenta.com/i/{i['token']}"
    row = get(t, i["inviteId"])
    match(
        row,
        {
            "fromUserId": i["tenant"]["userId"],
            "landlordPhone": i["landlordPhone"],
            "landlordName": "Carlos",
            "unitLabel": "Depto 3",
            "status": "pending",
        },
    )
    assert i["expiresAt"] == row["createdAt"] + 14 * DAY
    assert t.query("invites:getPublic", {"token": i["token"]}) == {
        "status": "pending",
        "fromFirstName": "Ana",
        "unitLabel": "Depto 3",
        "expiresAt": i["expiresAt"],
    }
    mine = t.query("invites:listMine", {"sessionToken": i["tenant"]["token"]})
    assert len(mine) == 1
    match(mine[0], {"_id": i["inviteId"], "status": "pending", "url": i["url"], "landlordPhone": i["landlordPhone"]})


def test_auth_me_counts_sent_invites(t):
    i = invited(t)
    match(t.query("auth:me", {"sessionToken": i["tenant"]["token"]}), {"sentInvitesTotal": 1, "sentInvitesPending": 1})
    second = t.mutation(
        "invites:create",
        {
            "sessionToken": i["tenant"]["token"],
            "landlordPhone": next_phone(),
            "unitLabel": "Casa",
            "rentCentavos": 900_000,
            "dueDay": 20,
            "startDate": "2026-11-17",
        },
    )
    t.mutation("invites:revoke", {"sessionToken": i["tenant"]["token"], "inviteId": second["inviteId"]})
    match(t.query("auth:me", {"sessionToken": i["tenant"]["token"]}), {"sentInvitesTotal": 2, "sentInvitesPending": 1})
    t.clock.advance(15 * DAY)
    match(t.query("auth:me", {"sessionToken": i["tenant"]["token"]}), {"sentInvitesTotal": 2, "sentInvitesPending": 0})
    stranger = sign_up(t)
    match(t.query("auth:me", {"sessionToken": stranger["token"]}), {"sentInvitesTotal": 0, "sentInvitesPending": 0})


def test_create_refusals(t):
    tenant = sign_up(t)
    base = {
        "sessionToken": tenant["token"],
        "landlordPhone": next_phone(),
        "unitLabel": "Depto 3",
        "rentCentavos": 1_250_000,
        "dueDay": 20,
        "startDate": "2026-11-17",
    }
    rejects(lambda: t.mutation("invites:create", {**base, "landlordPhone": "123"}), "TELEFONO_INVALIDO")
    rejects(lambda: t.mutation("invites:create", {**base, "landlordPhone": tenant["phone"]}), "TELEFONO_PROPIO")
    for bad in [
        {"unitLabel": "  "},
        {"rentCentavos": 0},
        {"rentCentavos": 10.5},
        {"dueDay": 32},
        {"startDate": "2026-11-16"},
        {"startDate": "2028-01-01"},
        # The 10th has passed this month, so the earliest start is December 1st.
        {"dueDay": 10, "startDate": "2026-11-17"},
    ]:
        rejects(lambda: t.mutation("invites:create", {**base, **bad}), "DATOS_INVALIDOS")
    assert "inviteId" in t.mutation("invites:create", {**base, "dueDay": 10, "startDate": "2026-12-01"})


# ---------------------------------------------------------------- the landlord's side

def test_list_for_me_and_auth_me_show_pending_invites_to_my_celular_only(t):
    i = invited(t)
    landlord = sign_up(t, phone=i["landlordPhone"], name="Carlos Ramírez")
    lst = t.query("invites:listForMe", {"sessionToken": landlord["token"]})
    assert len(lst) == 1
    created_at = lst[0]["createdAt"]
    assert isinstance(created_at, (int, float))
    assert lst == [
        {
            "_id": i["inviteId"],
            "fromName": "Ana López",
            "fromPhone": i["tenant"]["phone"],
            "unitLabel": "Depto 3",
            "rentCentavos": 1_250_000,
            "dueDay": 20,
            "startDate": "2026-11-17",
            "createdAt": created_at,
            "expiresAt": i["expiresAt"],
        }
    ]
    assert len(t.query("auth:me", {"sessionToken": landlord["token"]})["pendingInvites"]) == 1
    stranger = sign_up(t)
    assert t.query("invites:listForMe", {"sessionToken": stranger["token"]}) == []


def test_accept_creates_everything_in_one_go(t):
    i = invited(t)
    landlord = sign_up(t, phone=i["landlordPhone"], name="Carlos Ramírez")
    bank_account_id = active_account(t, landlord["token"])
    stranger = sign_up(t)
    rejects(
        lambda: t.mutation("invites:accept", {"sessionToken": stranger["token"], "inviteId": i["inviteId"], "bankAccountId": bank_account_id}),
        "NO_ENCONTRADO",
    )

    result = t.mutation("invites:accept", {"sessionToken": landlord["token"], "inviteId": i["inviteId"], "bankAccountId": bank_account_id})

    def load(ctx):
        return {
            "invite": ctx.db.get(i["inviteId"]),
            "unit": ctx.db.get(result["unitId"]),
            "tenant": ctx.db.get(result["tenantId"]),
            "lease": ctx.db.get(result["leaseId"]),
            "links": ctx.db.query("tenant_links").collect(),
            "charges": ctx.db.query("charges").collect(),
        }

    data = t.run(load)
    match(data["invite"], {"status": "accepted", "acceptedByUserId": landlord["userId"], "leaseId": result["leaseId"]})
    match(data["unit"], {"landlordId": landlord["userId"], "label": "Depto 3"})
    match(
        data["tenant"],
        {"landlordId": landlord["userId"], "name": "Ana López", "phone": i["tenant"]["phone"], "userId": i["tenant"]["userId"]},
    )
    match(
        data["lease"],
        {
            "landlordId": landlord["userId"],
            "bankAccountId": bank_account_id,
            "rentCentavos": 1_250_000,
            "dueDay": 20,
            "startDate": "2026-11-17",
            "status": "active",
            "createdFrom": "invite",
        },
    )
    assert len(data["links"]) == 1
    assert len(data["charges"]) == 1
    match(data["charges"][0], {"period": "2026-11", "dueDate": "2026-11-20", "status": "scheduled"})

    rentals = t.query("charges:listForTenant", {"sessionToken": i["tenant"]["token"]})
    match(rentals[0], {"unitLabel": "Depto 3", "landlordName": "Carlos Ramírez"})
    assert t.query("invites:listMine", {"sessionToken": i["tenant"]["token"]})[0]["status"] == "accepted"
    match(t.query("invites:getPublic", {"token": i["token"]}), {"status": "accepted"})
    rejects(
        lambda: t.mutation("invites:accept", {"sessionToken": landlord["token"], "inviteId": i["inviteId"], "bankAccountId": bank_account_id}),
        "INVITACION_NO_DISPONIBLE",
    )
    assert t.query("invites:listForMe", {"sessionToken": landlord["token"]}) == []


def test_accept_moves_passed_start_date_and_reuses_tenant_row(t):
    i = invited(t, due_day=18, start_date="2026-11-17")
    landlord = sign_up(t, phone=i["landlordPhone"])
    bank_account_id = active_account(t, landlord["token"])
    existing = t.mutation("tenants:create", {"sessionToken": landlord["token"], "name": "Ana", "phone": i["tenant"]["phone"]})
    t.clock.advance(2 * DAY)
    t.mutation("appState:setToday", {"date": "2026-11-19"})
    result = t.mutation("invites:accept", {"sessionToken": landlord["token"], "inviteId": i["inviteId"], "bankAccountId": bank_account_id})
    assert result["tenantId"] == existing
    lease = get(t, result["leaseId"])
    # The 18th has passed on the 19th: the lease starts on December 1st and November is not charged.
    assert lease["startDate"] == "2026-12-01"
    assert t.run(lambda ctx: ctx.db.query("charges").collect()) == []


def test_unusable_account_is_refused(t):
    i = invited(t)
    landlord = sign_up(t, phone=i["landlordPhone"])
    bank_account_id = active_account(t, landlord["token"])
    t.run(lambda ctx: ctx.db.patch(bank_account_id, {"status": "ERROR"}))
    rejects(
        lambda: t.mutation("invites:accept", {"sessionToken": landlord["token"], "inviteId": i["inviteId"], "bankAccountId": bank_account_id}),
        "CUENTA_NO_VALIDA",
    )
    assert get(t, i["inviteId"])["status"] == "pending"


def test_decline(t):
    i = invited(t)
    landlord = sign_up(t, phone=i["landlordPhone"])
    t.mutation("invites:decline", {"sessionToken": landlord["token"], "inviteId": i["inviteId"]})
    assert get(t, i["inviteId"])["status"] == "declined"
    match(t.query("invites:getPublic", {"token": i["token"]}), {"status": "declined"})
    rejects(lambda: t.mutation("invites:decline", {"sessionToken": landlord["token"], "inviteId": i["inviteId"]}), "INVITACION_NO_DISPONIBLE")


# ---------------------------------------------------------------- revoke and expiry

def test_tenant_revokes_page_and_landlord_no_longer_see_it(t):
    i = invited(t)
    landlord = sign_up(t, phone=i["landlordPhone"])
    rejects(lambda: t.mutation("invites:revoke", {"sessionToken": landlord["token"], "inviteId": i["inviteId"]}), "NO_ENCONTRADO")
    t.mutation("invites:revoke", {"sessionToken": i["tenant"]["token"], "inviteId": i["inviteId"]})
    t.mutation("invites:revoke", {"sessionToken": i["tenant"]["token"], "inviteId": i["inviteId"]})
    assert t.query("invites:getPublic", {"token": i["token"]}) == {"status": "unavailable"}
    assert t.query("invites:listForMe", {"sessionToken": landlord["token"]}) == []
    rejects(lambda: t.mutation("invites:decline", {"sessionToken": landlord["token"], "inviteId": i["inviteId"]}), "INVITACION_NO_DISPONIBLE")


def test_after_14_days_reads_as_expired_before_midnight_job(t):
    i = invited(t)
    landlord = sign_up(t, phone=i["landlordPhone"])
    bank_account_id = active_account(t, landlord["token"])
    t.clock.set(i["expiresAt"])
    assert t.query("invites:getPublic", {"token": i["token"]}) == {"status": "unavailable"}
    assert t.query("invites:listForMe", {"sessionToken": landlord["token"]}) == []
    assert t.query("invites:listMine", {"sessionToken": i["tenant"]["token"]})[0]["status"] == "expired"
    rejects(
        lambda: t.mutation("invites:accept", {"sessionToken": landlord["token"], "inviteId": i["inviteId"], "bankAccountId": bank_account_id}),
        "INVITACION_NO_DISPONIBLE",
    )
    rejects(lambda: t.mutation("invites:revoke", {"sessionToken": i["tenant"]["token"], "inviteId": i["inviteId"]}), "INVITACION_NO_DISPONIBLE")
    assert get(t, i["inviteId"])["status"] == "pending"
    t.mutation("jobs:midnight", {})
    assert get(t, i["inviteId"])["status"] == "expired"


def test_unknown_token_is_unavailable(t):
    assert t.query("invites:getPublic", {"token": "nope"}) == {"status": "unavailable"}
