"""Port of convex/tenantPage.test.ts."""

from helpers import charge_for_lease, landlord_with_lease, setup
from rc.testing import expect_app_error

NOW = "2026-11-17T18:00:00Z"


def run_now(t):
    t.clock.advance(2_000)
    t.finish_in_progress_scheduled()


def link_token(t, lease_id):
    def find(ctx):
        links = ctx.db.query("tenant_links").collect()
        return next(l for l in links if l["leaseId"] == lease_id and l.get("revokedAt") is None)["token"]

    return t.run(find)


def with_link(t, **opts):
    a = landlord_with_lease(t, **opts)
    return {**a, "token": link_token(t, a["leaseId"]), "charge": charge_for_lease(t, a["leaseId"])}


def test_first_names_unit_the_charge_to_pay_and_the_history_nothing_else():
    t = setup(now_iso=NOW)
    a = with_link(t, rent_centavos=1_250_000)
    page = t.query("tenantPage:get", {"token": a["token"]})
    assert page == {
        "status": "ok",
        "tenantFirstName": "Ana",
        "unitLabel": "Depto 3",
        "landlordFirstName": "Roberto",
        "leaseStatus": "active",
        "rentCentavos": 1_250_000,
        "dueDay": 15,
        "currentCharge": {
            "_id": a["charge"]["_id"],
            "period": "2026-11",
            "periodLabel": "noviembre 2026",
            "amountCentavos": 1_250_000,
            "dueDate": "2026-11-15",
            "status": "scheduled",
            "badge": "Pendiente",
            "payable": True,
            "latestAttempt": None,
        },
        "unpaidCount": 1,
        "extras": [],
        "history": [
            {
                "_id": a["charge"]["_id"],
                "kind": "rent",
                "period": "2026-11",
                "periodLabel": "noviembre 2026",
                "dueDate": "2026-11-15",
                "amountCentavos": 1_250_000,
                "status": "scheduled",
                "badge": "Pendiente",
            }
        ],
    }


def test_the_current_charge_is_the_oldest_unpaid_one():
    t = setup(now_iso=NOW)
    a = with_link(t)
    t.run(
        lambda ctx: ctx.db.insert(
            "charges",
            {
                "leaseId": a["leaseId"],
                "landlordId": a["landlord"]["userId"],
                "tenantId": a["tenantId"],
                "period": "2026-10",
                "dueDate": "2026-10-15",
                "graceEndDate": "2026-10-18",
                "amountCentavos": 1,
                "numRef": "9999",
                "status": "late",
            },
        )
    )
    page = t.query("tenantPage:get", {"token": a["token"]})
    assert page["status"] == "ok"
    cur = page["currentCharge"]
    assert cur["period"] == "2026-10" and cur["badge"] == "Atrasado" and cur["payable"] is True
    assert page["unpaidCount"] == 2
    assert [h["period"] for h in page["history"]] == ["2026-11", "2026-10"]


def test_unknown_and_revoked_tokens_are_unavailable():
    t = setup(now_iso=NOW)
    a = with_link(t)
    assert t.query("tenantPage:get", {"token": "nope"}) == {"status": "unavailable"}
    assert t.query("tenantPage:get", {"token": ""}) == {"status": "unavailable"}
    t.mutation("tenantLinks:regenerate", {"sessionToken": a["landlord"]["token"], "leaseId": a["leaseId"]})
    assert t.query("tenantPage:get", {"token": a["token"]}) == {"status": "unavailable"}
    args = {"token": a["token"], "chargeId": a["charge"]["_id"]}
    expect_app_error(lambda: t.mutation("tenantPage:pagarPush", args), "NO_ENCONTRADO")
    expect_app_error(lambda: t.mutation("tenantPage:pagarQr", args), "NO_ENCONTRADO")


def test_qr_one_open_qr_per_charge_shown_on_the_page_paid_live():
    t = setup(now_iso=NOW)
    a = with_link(t)
    args = {"token": a["token"], "chargeId": a["charge"]["_id"]}
    attempt_id = t.mutation("tenantPage:pagarQr", args)["attemptId"]
    assert t.mutation("tenantPage:pagarQr", args)["attemptId"] == attempt_id
    run_now(t)
    assert t.mutation("tenantPage:pagarQr", args)["attemptId"] == attempt_id
    row = t.run(lambda ctx: ctx.db.get(attempt_id))
    assert row["kind"] == "qr" and row["status"] == "pending" and row["initiatedBy"] == "tenant_web"
    assert row.get("initiatedByUserId") is None

    page = t.query("tenantPage:get", {"token": a["token"]})
    assert page["status"] == "ok"
    assert page["currentCharge"]["latestAttempt"] == {
        "_id": attempt_id,
        "kind": "qr",
        "status": "pending",
        "expiresAt": row["expiresAt"],
        "qrString": row["qrString"],
    }
    view = t.query("tenantPage:attempt", {"token": a["token"], "attemptId": attempt_id})
    assert view == {
        "_id": attempt_id,
        "kind": "qr",
        "status": "pending",
        "qrString": row["qrString"],
        "expiresAt": row["expiresAt"],
        "amountCentavos": 1,
        "chargeId": a["charge"]["_id"],
        "chargeStatus": "sent",
    }

    t.mutation("devtools:simulatePayment", {"sessionToken": a["landlord"]["token"], "attemptId": attempt_id})
    run_now(t)
    view = t.query("tenantPage:attempt", {"token": a["token"], "attemptId": attempt_id})
    assert view["status"] == "paid" and view["chargeStatus"] == "paid"
    paid = t.query("tenantPage:get", {"token": a["token"]})
    assert paid["status"] == "ok"
    cur = paid["currentCharge"]
    assert cur["status"] == "paid" and cur["badge"] == "Pagado" and cur["payable"] is False
    assert cur["paidDate"] == "2026-11-17"
    assert cur["latestAttempt"]["status"] == "paid"
    assert "qrString" not in cur["latestAttempt"]
    expect_app_error(lambda: t.mutation("tenantPage:pagarQr", args), "YA_PAGADO")


def test_push_goes_to_the_tenant_rows_celular_a_second_one_is_refused_while_open():
    t = setup(now_iso=NOW)
    a = with_link(t)
    args = {"token": a["token"], "chargeId": a["charge"]["_id"]}
    attempt_id = t.mutation("tenantPage:pagarPush", args)["attemptId"]
    row = t.run(lambda ctx: ctx.db.get(attempt_id))
    assert row["kind"] == "push" and row["phone"] == a["tenantPhone"] and row["initiatedBy"] == "tenant_web"
    expect_app_error(lambda: t.mutation("tenantPage:pagarPush", args), "SOLICITUD_PENDIENTE")


def test_only_charges_and_attempts_of_the_links_lease():
    t = setup(now_iso=NOW)
    a = with_link(t)
    b = with_link(t)
    expect_app_error(
        lambda: t.mutation("tenantPage:pagarPush", {"token": a["token"], "chargeId": b["charge"]["_id"]}), "NO_ENCONTRADO"
    )
    attempt_id = t.mutation("tenantPage:pagarQr", {"token": b["token"], "chargeId": b["charge"]["_id"]})["attemptId"]
    assert t.query("tenantPage:attempt", {"token": a["token"], "attemptId": attempt_id}) is None
    assert t.query("tenantPage:attempt", {"token": "nope", "attemptId": attempt_id}) is None
    assert t.query("tenantPage:attempt", {"token": b["token"], "attemptId": attempt_id}) is not None


def test_an_ended_lease_charges_due_by_the_end_date_stay_payable_later_ones_do_not():
    t = setup(now_iso=NOW)
    a = with_link(t)
    # Ended with the link still valid (the landlord generated a new one after the end).
    t.run(lambda ctx: ctx.db.patch(a["leaseId"], {"status": "ended", "endDate": "2026-11-16"}))
    res = t.mutation("tenantPage:pagarPush", {"token": a["token"], "chargeId": a["charge"]["_id"]})
    assert "attemptId" in res
    b = with_link(t)
    t.run(lambda ctx: ctx.db.patch(b["leaseId"], {"status": "ended", "endDate": "2026-11-10"}))
    expect_app_error(lambda: t.mutation("tenantPage:pagarQr", {"token": b["token"], "chargeId": b["charge"]["_id"]}), "RENTA_TERMINADA")
    page = t.query("tenantPage:get", {"token": b["token"]})
    assert page["status"] == "ok" and page["unpaidCount"] == 0 and page["currentCharge"]["payable"] is False


def test_cuenta_no_valida_when_the_landlords_account_is_not_active():
    t = setup(now_iso=NOW)
    a = with_link(t)
    t.run(lambda ctx: ctx.db.patch(a["bankAccountId"], {"status": "PENDING"}))
    expect_app_error(
        lambda: t.mutation("tenantPage:pagarQr", {"token": a["token"], "chargeId": a["charge"]["_id"]}), "CUENTA_NO_VALIDA"
    )
