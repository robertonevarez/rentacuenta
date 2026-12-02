"""Invite-only sign-in (SMS_MODE=invite), its admin functions and scripts/admin.py."""

import importlib.util
import os

import pytest

from helpers import next_phone, setup
from rc.handlers import worker
from rc.lib.login_codes import MAX_FAILURES
from rc.lib.sms_code import RESEND_AFTER_MS
from rc.testing import expect_app_error

CODE = "493817"
HOUR = 3_600_000


def make():
    return setup(env={"APP_ENV": "prod", "SMS_MODE": "invite"})


def admin(name, **args):
    return worker.handler({"admin": name, "args": args}, None)


def invite(phone, code=CODE):
    assert admin("loginCodes:set", phone=phone, code=code, label="Ana")["ok"]


def attempt(t, phone, code):
    t.clock.advance(HOUR + 1)
    t.mutation("auth:requestCode", {"phone": phone})
    return t.mutation("auth:verifyCode", {"phone": phone, "code": code})


def test_invited_phone_signs_up_and_in_and_no_code_is_returned_or_stored():
    t, phone = make(), next_phone()
    invite(phone)
    assert t.mutation("auth:requestCode", {"phone": phone}) == {"isNewUser": True, "resendAfterMs": RESEND_AFTER_MS}
    verified = t.mutation("auth:verifyCode", {"phone": phone, "code": CODE})
    t.mutation("auth:completeSignUp", {"signupToken": verified["signupToken"], "name": "Ana"})
    assert attempt(t, phone, CODE)["status"] == "signedIn"
    rows = t.run(lambda ctx: ctx.db.query("login_codes").collect())
    assert CODE not in str(rows) and CODE not in str(admin("loginCodes:list"))
    assert t.query("auth:demoAccounts") == []


def test_each_phone_has_its_own_code_and_strangers_look_like_wrong_codes():
    t, ana, beto, stranger = make(), next_phone(), next_phone(), next_phone()
    invite(ana)
    invite(beto, "816253")
    wrong = {"ok": False, "reason": "CODIGO_INCORRECTO", "attemptsLeft": 4}
    assert attempt(t, beto, CODE) == wrong
    assert attempt(t, stranger, CODE) == wrong


def test_lifetime_lockout_and_reset():
    t, phone = make(), next_phone()
    invite(phone)
    for _ in range(MAX_FAILURES):
        attempt(t, phone, "000000")
    assert attempt(t, phone, CODE)["ok"] is False
    assert admin("loginCodes:list")["result"][0]["locked"] is True
    invite(phone)
    assert attempt(t, phone, CODE)["ok"] is True


def test_hourly_limit_still_applies():
    t, phone = make(), next_phone()
    invite(phone)
    for _ in range(5):
        t.mutation("auth:requestCode", {"phone": phone})
        t.clock.advance(RESEND_AFTER_MS)
    expect_app_error(lambda: t.mutation("auth:requestCode", {"phone": phone}), "DEMASIADOS_CODIGOS")


def test_remove_signs_out_and_blocks_a_pending_sign_up():
    t, member, pending = make(), next_phone(), next_phone()
    invite(member)
    invite(pending)
    first = attempt(t, member, CODE)
    token = t.mutation("auth:completeSignUp", {"signupToken": first["signupToken"], "name": "A"})["sessionToken"]
    signup = attempt(t, pending, CODE)["signupToken"]
    admin("loginCodes:remove", phone=member)
    admin("loginCodes:remove", phone=pending)
    expect_app_error(lambda: t.query("auth:me", {"sessionToken": token}), "NO_AUTORIZADO")
    expect_app_error(lambda: t.mutation("auth:completeSignUp", {"signupToken": signup, "name": "B"}), "CODIGO_VENCIDO")
    assert attempt(t, member, CODE)["ok"] is False


@pytest.mark.parametrize("code", ["123456", "000000", "111222", "654321", "12345", "abcdef"])
def test_weak_or_malformed_codes_are_refused(code):
    make()
    assert admin("loginCodes:set", phone=next_phone(), code=code, label="x") == {"ok": False, "error": "DATOS_INVALIDOS"}


def test_admin_is_not_public_and_only_listed_functions_run():
    t, phone = make(), next_phone()
    with pytest.raises(LookupError):
        t.public("loginCodes:set", {"phone": phone, "code": CODE, "label": "x"})
    assert admin("demo:seed") == {"ok": False, "error": "UNKNOWN_FUNCTION"}
    assert admin("allowList:add", phone=phone, label="Ana")["ok"]
    assert admin("allowList:list")["result"][0]["phone"] == phone


def test_cli_asks_for_the_code_instead_of_taking_it_as_an_argument():
    path = os.path.join(os.path.dirname(__file__), "..", "scripts", "admin.py")
    spec = importlib.util.spec_from_file_location("admin_cli", path)
    cli = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(cli)
    event = cli.build_event(["add", "5512345678", "Ana"], ask=lambda _: CODE)
    assert event == {"admin": "loginCodes:set", "args": {"phone": "5512345678", "label": "Ana", "code": CODE}}
    answers = iter([CODE, "000000"])
    with pytest.raises(SystemExit):
        cli.build_event(["add", "5512345678", "Ana"], ask=lambda _: next(answers))
    with pytest.raises(SystemExit):
        cli.build_event(["add", "5512345678", "Ana", CODE])
