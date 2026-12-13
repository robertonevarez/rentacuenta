"""Port of convex/links.test.ts."""


from helpers import charge_for_lease, landlord_with_lease, setup, sign_up
from rc.testing import expect_app_error

NOW = "2026-11-17T18:00:00Z"
DAY = 86_400_000


def now_ms():
    import datetime as dt

    return dt.datetime(2026, 11, 17, 18, tzinfo=dt.timezone.utc).timestamp() * 1000


def tenant_with_history(t):
    """A tenant with an account whose November charge was paid through CoDi® on the due date."""
    a = landlord_with_lease(t)
    tenant = sign_up(t, phone=a["tenantPhone"], name="Ana López")
    charge = charge_for_lease(t, a["leaseId"])
    t.run(lambda ctx: ctx.db.patch(charge["_id"], {"status": "paid", "paidVia": "codi", "paidDate": "2026-11-15", "daysLate": 0}))
    return {**a, "tenant": tenant, "charge": charge}


def test_consent_is_required_every_time_and_an_empty_history_cant_be_shared():
    t = setup(now_iso=NOW)
    a = landlord_with_lease(t)
    tenant = sign_up(t, phone=a["tenantPhone"])
    expect_app_error(lambda: t.mutation("shareLinks:create", {"sessionToken": tenant["token"], "consent": False}), "CONSENTIMIENTO_REQUERIDO")
    # The November charge is still inside grace, so nothing counts yet.
    expect_app_error(lambda: t.mutation("shareLinks:create", {"sessionToken": tenant["token"], "consent": True}), "SIN_HISTORIAL")
    stranger = sign_up(t)
    expect_app_error(lambda: t.mutation("shareLinks:create", {"sessionToken": stranger["token"], "consent": True}), "SIN_HISTORIAL")
    assert t.run(lambda ctx: ctx.db.query("share_links").collect()) == []


def test_create_list_view_and_revoke():
    from rc.functions.shareLinks import SHARE_CONSENT_TEXT_VERSION
    import re

    t = setup(now_iso=NOW)
    a = tenant_with_history(t)
    tok = {"sessionToken": a["tenant"]["token"]}
    created = t.mutation("shareLinks:create", {**tok, "consent": True, "label": "  Banco X "})
    assert re.fullmatch(r"[A-Za-z0-9_-]{22}", created["token"])
    assert created["url"] == f"https://rentacuenta.com/r/{created['token']}"
    row = t.run(lambda ctx: ctx.db.get(created["shareLinkId"]))
    assert created["expiresAt"] == row["createdAt"] + 30 * DAY
    assert row["createdAt"] - now_ms() < 1_000
    assert row["tenantUserId"] == a["tenant"]["userId"]
    assert row["label"] == "Banco X"
    assert row["consentAt"] == row["createdAt"]
    assert row["consentTextVersion"] == SHARE_CONSENT_TEXT_VERSION
    assert row["viewCount"] == 0
    assert t.query("shareLinks:consent", {})["version"] == SHARE_CONSENT_TEXT_VERSION

    report = t.query("reports:byToken", {"token": created["token"]})
    assert report["status"] == "ok" and report["tenantName"] == "Ana López"
    assert report["monthsCounted"] == 1 and report["verifiedNote"] == "Verificado con CoDi®"
    assert t.mutation("reports:recordView", {"token": created["token"]}) is None
    t.mutation("reports:recordView", {"token": created["token"]})
    [listed] = t.query("shareLinks:listMine", tok)
    assert listed["_id"] == created["shareLinkId"] and listed["status"] == "active"
    assert listed["viewCount"] == 2 and listed["label"] == "Banco X"
    assert listed["lastViewedAt"] - now_ms() < 1_000

    other = sign_up(t)
    expect_app_error(
        lambda: t.mutation("shareLinks:revoke", {"sessionToken": other["token"], "shareLinkId": created["shareLinkId"]}),
        "NO_ENCONTRADO",
    )
    t.mutation("shareLinks:revoke", {**tok, "shareLinkId": created["shareLinkId"]})
    t.mutation("shareLinks:revoke", {**tok, "shareLinkId": created["shareLinkId"]})
    assert t.query("reports:byToken", {"token": created["token"]}) == {"status": "unavailable"}
    t.mutation("reports:recordView", {"token": created["token"]})
    after = t.query("shareLinks:listMine", tok)[0]
    assert after["status"] == "revoked" and after["viewCount"] == 2


def test_a_link_expires_30_days_after_creation_computed_when_read():
    t = setup(now_iso=NOW)
    a = tenant_with_history(t)
    res = t.mutation("shareLinks:create", {"sessionToken": a["tenant"]["token"], "consent": True})
    token, expires_at = res["token"], res["expiresAt"]
    t.clock.set(expires_at - 1_000)
    assert t.query("reports:byToken", {"token": token})["status"] == "ok"
    t.clock.set(expires_at)
    assert t.query("reports:byToken", {"token": token}) == {"status": "unavailable"}
    assert t.query("shareLinks:listMine", {"sessionToken": a["tenant"]["token"]})[0]["status"] == "expired"


def test_public_web_url_sets_the_base_of_the_urls():
    t = setup(env={"PUBLIC_WEB_URL": "http://localhost:3100/"}, now_iso=NOW)
    a = tenant_with_history(t)
    res = t.mutation("shareLinks:create", {"sessionToken": a["tenant"]["token"], "consent": True})
    assert res["url"] == f"http://localhost:3100/r/{res['token']}"


def test_reports_sample_ana_after_the_demo_payment():
    t = setup(now_iso=NOW)
    sample = t.query("reports:sample", {})
    assert sample["status"] == "ok" and sample["tenantName"] == "Ana López"
    assert sample["score"] == 83 and sample["tier"] == "Excelente"
    assert sample["monthsCounted"] == 13 and sample["onTimeMonths"] == 12
    assert sample["streakMonths"] == 12 and sample["totalDaysLate"] == 4
    assert sample["verifiedNote"] == "Verificado con CoDi®"
    assert sample["generatedAt"] == now_ms() and sample["generatedDate"] == "2026-11-17"
    first = sample["months"][0]
    assert (first["period"], first["periodLabel"], first["paidDate"]) == ("2026-11", "noviembre 2026", "2026-11-01")
    last = sample["months"][-1]
    assert (last["period"], last["daysLate"], last["onTime"]) == ("2025-11", 4, False)
    assert [c["points"] for c in sample["components"]] == [36.9, 16.3, 20, 9.8]


def test_get_for_lease_gives_the_url_regenerate_revokes_it_and_the_old_token_stops_working():
    t = setup(now_iso=NOW)
    a = landlord_with_lease(t)
    tok = {"sessionToken": a["landlord"]["token"]}
    first = t.query("tenantLinks:getForLease", {**tok, "leaseId": a["leaseId"]})
    assert first["url"] == f"https://rentacuenta.com/t/{first['token']}"
    assert t.query("tenantPage:get", {"token": first["token"]})["status"] == "ok"
    second = t.mutation("tenantLinks:regenerate", {**tok, "leaseId": a["leaseId"]})
    assert second["token"] != first["token"]
    assert t.query("tenantPage:get", {"token": first["token"]}) == {"status": "unavailable"}
    assert t.query("tenantPage:get", {"token": second["token"]})["status"] == "ok"
    rows = t.run(lambda ctx: ctx.db.query("tenant_links").collect())
    assert len([r for r in rows if r.get("revokedAt") is None]) == 1


def test_ending_the_lease_revokes_the_link_a_new_one_lets_the_tenant_pay_what_the_lease_covered():
    t = setup(now_iso=NOW)
    a = landlord_with_lease(t)
    tok = {"sessionToken": a["landlord"]["token"]}
    old = t.query("tenantLinks:getForLease", {**tok, "leaseId": a["leaseId"]})
    t.mutation("leases:end", {**tok, "leaseId": a["leaseId"]})
    assert t.query("tenantPage:get", {"token": old["token"]}) == {"status": "unavailable"}
    assert t.query("tenantLinks:getForLease", {**tok, "leaseId": a["leaseId"]}) is None
    fresh = t.mutation("tenantLinks:regenerate", {**tok, "leaseId": a["leaseId"]})
    page = t.query("tenantPage:get", {"token": fresh["token"]})
    assert page["status"] == "ok" and page["leaseStatus"] == "ended"
    assert page["currentCharge"]["period"] == "2026-11" and page["currentCharge"]["payable"] is True
    charge = charge_for_lease(t, a["leaseId"])
    res = t.mutation("tenantPage:pagarQr", {"token": fresh["token"], "chargeId": charge["_id"]})
    assert res["attemptId"]
