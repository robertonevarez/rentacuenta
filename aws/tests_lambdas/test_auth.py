"""Port of convex/auth.test.ts."""

import pytest

from helpers import next_phone, setup, sign_in, sign_up
from rc.lib.auth import SESSION_TTL_MS
from rc.lib.sms_code import CODE_TTL_MS, RESEND_AFTER_MS, SIGNUP_TTL_MS
from rc.runtime import AppError
from rc.testing import expect_app_error

START_ISO = "2026-11-17T18:00:00Z"
MIN = 60_000
DAY = 86_400_000


def make(env=None):
    t = setup(env=env, now_iso=START_ISO)
    t.start = t.clock.ms
    return t


def advance(t, ms):
    t.clock.advance(ms)


def sms_rows(t):
    return t.run(lambda ctx: ctx.db.query("sms_codes").collect())


class TestRequestingACode:
    def test_static_mode_returns_the_demo_code(self):
        t = make()
        phone = next_phone()
        first = t.mutation("auth:requestCode", {"phone": phone})
        assert first == {"isNewUser": True, "resendAfterMs": RESEND_AFTER_MS, "demoCode": "123456"}
        rows = sms_rows(t)
        assert len(rows) == 1
        assert len(rows[0]["codeHash"]) == 64
        assert "123456" not in rows[0]["codeHash"]

        user = sign_up(t)
        advance(t, RESEND_AFTER_MS)
        assert t.mutation("auth:requestCode", {"phone": user["phone"]})["isNewUser"] is False

    def test_sms_static_code_changes_the_fixed_code(self):
        t = make({"SMS_STATIC_CODE": "424242"})
        phone = next_phone()
        assert t.mutation("auth:requestCode", {"phone": phone})["demoCode"] == "424242"
        assert t.mutation("auth:verifyCode", {"phone": phone, "code": "123456"})["reason"] == "CODIGO_INCORRECTO"
        assert t.mutation("auth:verifyCode", {"phone": phone, "code": "424242"})["ok"] is True

    def test_live_mode_refuses_until_an_sms_provider_exists(self):
        t = make({"SMS_MODE": "live"})
        expect_app_error(lambda: t.mutation("auth:requestCode", {"phone": next_phone()}), "SMS_NO_DISPONIBLE")

    def test_prod_never_uses_the_static_code_whatever_sms_mode_says(self):
        t = make({"APP_ENV": "prod", "SMS_MODE": "static"})
        expect_app_error(lambda: t.mutation("auth:requestCode", {"phone": next_phone()}), "SMS_NO_DISPONIBLE")
        t.set_env({"SMS_MODE": None})
        expect_app_error(lambda: t.mutation("auth:requestCode", {"phone": next_phone()}), "SMS_NO_DISPONIBLE")
        assert sms_rows(t) == []

    def test_rejects_bad_phones(self):
        t = make()
        expect_app_error(lambda: t.mutation("auth:requestCode", {"phone": "123"}), "TELEFONO_INVALIDO")

    def test_repeat_inside_30s_reuses_the_code_later_ones_replace_it_5_per_hour(self):
        t = make()
        phone = next_phone()
        t.mutation("auth:requestCode", {"phone": phone})
        advance(t, RESEND_AFTER_MS - 1000)
        t.mutation("auth:requestCode", {"phone": phone})
        assert len(sms_rows(t)) == 1

        for _ in range(2, 6):
            advance(t, RESEND_AFTER_MS)
            t.mutation("auth:requestCode", {"phone": phone})
        rows = sms_rows(t)
        assert len(rows) == 5
        assert len([r for r in rows if r.get("usedAt") is None]) == 1
        advance(t, RESEND_AFTER_MS)
        expect_app_error(lambda: t.mutation("auth:requestCode", {"phone": phone}), "DEMASIADOS_CODIGOS")
        advance(t, 60 * MIN)
        assert t.mutation("auth:requestCode", {"phone": phone})


    def test_the_hourly_limit_is_off_only_for_seeded_accounts_on_dev(self):
        t = make()
        phone = next_phone()
        t.run(lambda ctx: ctx.db.insert("users", {"phone": phone, "name": "Demo", "createdAt": t.start, "seeded": True}))
        for _ in range(7):
            assert t.mutation("auth:requestCode", {"phone": phone})["demoCode"] == "123456"
            advance(t, RESEND_AFTER_MS)

        t.set_env({"APP_ENV": "prod", "SMS_MODE": "invite"})
        expect_app_error(lambda: t.mutation("auth:requestCode", {"phone": phone}), "DEMASIADOS_CODIGOS")


class TestVerifyingACode:
    def test_a_new_phone_gets_a_signup_token_then_an_account_with_a_working_session(self):
        t = make()
        phone = next_phone()
        t.mutation("auth:requestCode", {"phone": phone})
        verified = t.mutation("auth:verifyCode", {"phone": phone, "code": "123456"})
        assert verified["ok"] is True and verified["status"] == "needsName"
        done = t.mutation("auth:completeSignUp", {"signupToken": verified["signupToken"], "name": " Ana "})
        assert done["user"]["phone"] == phone and done["user"]["name"] == "Ana"
        me = t.query("auth:me", {"sessionToken": done["sessionToken"]})
        assert me["user"]["phone"] == phone
        assert me["isLandlord"] is False
        expect_app_error(
            lambda: t.mutation("auth:completeSignUp", {"signupToken": verified["signupToken"], "name": "Ana"}),
            "CODIGO_VENCIDO",
        )

    def test_a_known_phone_signs_straight_in_and_the_code_works_once(self):
        t = make()
        user = sign_up(t)
        advance(t, RESEND_AFTER_MS)
        t.mutation("auth:requestCode", {"phone": user["phone"]})
        result = t.mutation("auth:verifyCode", {"phone": user["phone"], "code": "123456"})
        assert result["ok"] is True and result["status"] == "signedIn" and result["user"]["_id"] == user["userId"]
        assert t.mutation("auth:verifyCode", {"phone": user["phone"], "code": "123456"}) == {
            "ok": False,
            "reason": "CODIGO_VENCIDO",
        }

    def test_five_wrong_codes_burn_the_code_a_fresh_request_works_again(self):
        t = make()
        phone = next_phone()
        t.mutation("auth:requestCode", {"phone": phone})
        for left in range(4, 0, -1):
            assert t.mutation("auth:verifyCode", {"phone": phone, "code": "000000"}) == {
                "ok": False,
                "reason": "CODIGO_INCORRECTO",
                "attemptsLeft": left,
            }
        assert t.mutation("auth:verifyCode", {"phone": phone, "code": "000000"}) == {"ok": False, "reason": "CODIGO_VENCIDO"}
        assert t.mutation("auth:verifyCode", {"phone": phone, "code": "123456"})["reason"] == "CODIGO_VENCIDO"
        # The burned code is no longer reusable inside the 30 s window either.
        t.mutation("auth:requestCode", {"phone": phone})
        assert t.mutation("auth:verifyCode", {"phone": phone, "code": "123456"})["ok"] is True

    def test_codes_expire_after_10_minutes_malformed_codes_count_as_wrong(self):
        t = make()
        phone = next_phone()
        t.mutation("auth:requestCode", {"phone": phone})
        r = t.mutation("auth:verifyCode", {"phone": phone, "code": "12a456"})
        assert r["reason"] == "CODIGO_INCORRECTO" and r["attemptsLeft"] == 4
        advance(t, CODE_TTL_MS)
        assert t.mutation("auth:verifyCode", {"phone": phone, "code": "123456"}) == {"ok": False, "reason": "CODIGO_VENCIDO"}
        assert t.mutation("auth:verifyCode", {"phone": next_phone(), "code": "123456"}) == {
            "ok": False,
            "reason": "CODIGO_VENCIDO",
        }


class TestCompletingSignUp:
    def test_rejects_bad_names_unknown_or_stale_tokens(self):
        t = make()
        phone = next_phone()
        t.mutation("auth:requestCode", {"phone": phone})
        verified = t.mutation("auth:verifyCode", {"phone": phone, "code": "123456"})
        assert verified["status"] == "needsName"
        expect_app_error(
            lambda: t.mutation("auth:completeSignUp", {"signupToken": verified["signupToken"], "name": "  "}),
            "DATOS_INVALIDOS",
        )
        expect_app_error(lambda: t.mutation("auth:completeSignUp", {"signupToken": "nope", "name": "Ana"}), "CODIGO_VENCIDO")
        expect_app_error(lambda: t.mutation("auth:completeSignUp", {"signupToken": "", "name": "Ana"}), "CODIGO_VENCIDO")
        advance(t, SIGNUP_TTL_MS)
        expect_app_error(
            lambda: t.mutation("auth:completeSignUp", {"signupToken": verified["signupToken"], "name": "Ana"}),
            "CODIGO_VENCIDO",
        )

    def test_a_phone_that_got_an_account_meanwhile_cant_be_signed_up_twice(self):
        t = make()
        phone = next_phone()
        t.mutation("auth:requestCode", {"phone": phone})
        first = t.mutation("auth:verifyCode", {"phone": phone, "code": "123456"})
        assert first["status"] == "needsName"
        advance(t, RESEND_AFTER_MS)
        sign_up(t, phone=phone)
        expect_app_error(
            lambda: t.mutation("auth:completeSignUp", {"signupToken": first["signupToken"], "name": "Ana"}),
            "TELEFONO_REGISTRADO",
        )

    def test_links_existing_tenant_rows_with_the_same_phone(self):
        t = make()
        landlord = sign_up(t)
        phone = next_phone()
        t.mutation("tenants:create", {"sessionToken": landlord["token"], "name": "Ana", "phone": phone})
        tenant = sign_up(t, phone=phone)
        me = t.query("auth:me", {"sessionToken": tenant["token"]})
        assert me["isTenant"] is True


class TestSessions:
    def test_sessions_expire_after_180_days(self):
        t = make()
        user = sign_up(t)
        t.clock.set(t.start + SESSION_TTL_MS - MIN)
        assert t.query("auth:me", {"sessionToken": user["token"]})
        t.clock.set(t.start + SESSION_TTL_MS + 1)
        expect_app_error(lambda: t.query("auth:me", {"sessionToken": user["token"]}), "NO_AUTORIZADO")

    def test_logout_invalidates_the_token_garbage_rejected_sign_in_again_works(self):
        t = make()
        user = sign_up(t)
        t.mutation("auth:logOut", {"sessionToken": user["token"]})
        expect_app_error(lambda: t.query("auth:me", {"sessionToken": user["token"]}), "NO_AUTORIZADO")
        expect_app_error(lambda: t.query("auth:me", {"sessionToken": "nope"}), "NO_AUTORIZADO")
        expect_app_error(lambda: t.query("auth:me", {"sessionToken": ""}), "NO_AUTORIZADO")
        advance(t, RESEND_AFTER_MS)
        again = sign_in(t, user["phone"])
        assert t.query("auth:me", {"sessionToken": again})["user"]["_id"] == user["userId"]


class TestSlidingSessionsAndServerDate:
    def test_a_session_used_again_gets_a_fresh_180_days_written_at_most_once_a_day(self):
        t = make()
        user = sign_up(t)

        def session():
            return t.run(lambda ctx: ctx.db.query("sessions").collect()[0])

        first = t.mutation("auth:renewSession", {"sessionToken": user["token"]})
        assert first["expiresAt"] == session()["expiresAt"]
        assert first["expiresAt"] - (t.start + SESSION_TTL_MS) < MIN

        t.clock.set(t.start + 100 * DAY)
        renewed = t.mutation("auth:renewSession", {"sessionToken": user["token"]})
        assert renewed["expiresAt"] == t.start + 100 * DAY + SESSION_TTL_MS
        before = session()
        t.clock.set(t.start + 100 * DAY + 12 * 60 * MIN)
        assert t.mutation("auth:renewSession", {"sessionToken": user["token"]}) == renewed
        assert session()["lastUsedAt"] == before["lastUsedAt"]

        # Any write renews too; the session outlives 180 days from sign-in.
        t.clock.set(t.start + 150 * DAY)
        t.mutation("units:create", {"sessionToken": user["token"], "label": "Depto"})
        t.clock.set(t.start + 300 * DAY)
        assert t.query("auth:me", {"sessionToken": user["token"]})
        t.clock.set(t.start + 150 * DAY + SESSION_TTL_MS + 1)
        expect_app_error(lambda: t.query("auth:me", {"sessionToken": user["token"]}), "NO_AUTORIZADO")
        expect_app_error(lambda: t.mutation("auth:renewSession", {"sessionToken": user["token"]}), "NO_AUTORIZADO")

    def test_auth_me_returns_the_stored_date_not_the_clock(self):
        t = make()
        user = sign_up(t)
        assert t.query("auth:me", {"sessionToken": user["token"]})["today"] == "2026-11-17"
        t.mutation("appState:setToday", {"date": "2026-12-11"})
        assert t.query("auth:me", {"sessionToken": user["token"]})["today"] == "2026-12-11"


class TestDemoAccounts:
    def test_static_mode_lists_the_seeded_cast_landlord_first_and_never_a_real_sign_up(self):
        t = make()
        assert t.query("auth:demoAccounts", {}) == []
        outsider = sign_up(t, name="Persona Real")
        t.mutation("demo:seed", {"demoDate": "2026-11-17"})
        accounts = t.query("auth:demoAccounts", {})
        assert accounts == [
            {"name": "Carlos Ramírez", "phone": "5511110001", "role": "arrendador", "detail": "Arrendador · 5 rentas"},
            {"name": "Ana López", "phone": "5522220002", "role": "inquilino", "detail": "Inquilina · Depto 3"},
            {"name": "Luis Hernández", "phone": "5533330003", "role": "inquilino", "detail": "Inquilino · Depto 1"},
            {"name": "María Fernández", "phone": "5533330004", "role": "inquilino", "detail": "Inquilina · Depto 2"},
            {"name": "Jorge Ruiz", "phone": "5533330005", "role": "inquilino", "detail": "Inquilino · Casa Coyoacán"},
            {"name": "Sofía Torres", "phone": "5533330006", "role": "inquilino", "detail": "Inquilina · Local 2"},
        ]
        assert outsider["phone"] not in [a["phone"] for a in accounts]

    def test_a_seeded_account_with_nothing_active_says_so_anas_real_celular_is_listed(self):
        t = make()
        t.mutation("demo:seed", {"demoDate": "2026-11-17", "anaPhone": "5544443333"})

        def end_all(ctx):
            for lease in ctx.db.query("leases").collect():
                ctx.db.patch(lease["_id"], {"status": "ended"})

        t.run(end_all)
        accounts = t.query("auth:demoAccounts", {})
        assert len(accounts) == 6
        assert all(a["role"] == "sin_rentas" and a["detail"] == "Sin rentas" for a in accounts)
        assert next(a for a in accounts if a["name"] == "Ana López")["phone"] == "5544443333"

    def test_live_sms_and_prod_list_nothing_even_with_the_demo_seeded(self):
        t = make()
        t.mutation("demo:seed", {"demoDate": "2026-11-17"})
        t.set_env({"SMS_MODE": "live"})
        assert t.query("auth:demoAccounts", {}) == []
        t.set_env({"SMS_MODE": None, "APP_ENV": "prod"})
        assert t.query("auth:demoAccounts", {}) == []
