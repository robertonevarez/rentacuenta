import pytest

from rc import env as core_env
from rc.lib import env as lenv
from rc.lib.accounts import account_failure_code, account_status, can_receive_payments, is_unusable
from rc.lib.crypto import constant_time_equal, new_session_token, new_url_token, pbkdf2, sha256_hex, hmac_sha256
from rc.lib.demo_cast import DEMO_PHONES, demo_role_title
from rc.lib.errors import ERROR_CODES, AppError, app_error
from rc.lib.names import first_name
from rc.lib.sms_code import hash_code, is_code_shaped, new_code
from rc.lib.status import badge_for
from rc.testing import TestBackend


def test_env_accessors():
    TestBackend(env={"PEY_MODE": "weird", "APP_ENV": None, "PEY_PUSH_EXPIRATION_SECONDS": "100", "PUBLIC_WEB_URL": "https://x.mx//"})
    assert lenv.pey_mode() == "fake" and lenv.app_env() == "dev"
    assert lenv.push_expiration_seconds() == 600
    assert lenv.public_web_url() == "https://x.mx"
    core_env.update_for_tests({"PEY_PUSH_EXPIRATION_SECONDS": "900", "PEY_MODE": "live", "PEY_ONE_CENTAVO_ONLY": "false",
                               "FAKE_PEY_AUTOPAY_SECONDS": "5", "API_BASE_URL": "https://api"})
    assert lenv.push_expiration_seconds() == 900 and lenv.pey_mode() == "live"
    assert lenv.one_centavo_only() is False and lenv.fake_autopay_seconds() == 5 and lenv.site_url() == "https://api"


def test_sms_mode_prod_is_always_live():
    TestBackend(env={"APP_ENV": "prod", "SMS_MODE": "static"})
    assert lenv.sms_mode() == "live"
    core_env.update_for_tests({"APP_ENV": "dev", "SMS_MODE": None, "SMS_STATIC_CODE": "654321"})
    assert lenv.sms_mode() == "static" and new_code() == "654321"
    core_env.update_for_tests({"SMS_STATIC_CODE": "12"})
    assert lenv.sms_static_code() == "123456"
    core_env.update_for_tests({"SMS_MODE": "live"})
    code = new_code()
    assert is_code_shaped(code) and not is_code_shaped("12345")


def test_pin_pepper_required_and_code_hash():
    TestBackend(env={"PIN_PEPPER": None})
    with pytest.raises(RuntimeError):
        lenv.pin_pepper()
    core_env.update_for_tests({"PIN_PEPPER": "p"})
    assert hash_code("5511110001", "123456") == sha256_hex("p:sms:5511110001:123456")


def test_crypto():
    assert sha256_hex("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    assert len(new_url_token()) == 22 and len(new_session_token()) == 43
    assert constant_time_equal("a", "a") and not constant_time_equal("a", "ab")
    assert len(pbkdf2("s", b"salt", 10)) == 32 and len(hmac_sha256(b"k", "m")) == 32


def test_errors():
    assert isinstance(app_error("NO_AUTORIZADO"), AppError) and app_error("NO_AUTORIZADO").code == "NO_AUTORIZADO"
    assert len(ERROR_CODES) == 25 and "INVITACION_NO_DISPONIBLE" in ERROR_CODES


def test_small_helpers():
    assert first_name("  Ana López ") == "Ana" and first_name(None) == ""
    assert badge_for({"status": "paid", "paidVia": "declared"}) == "Pagado · sin CoDi®"
    assert badge_for({"status": "paid", "paidVia": "codi"}) == "Pagado"
    assert badge_for({"status": "late"}) == "Atrasado" and badge_for({"status": "scheduled"}) == "Pendiente"
    assert demo_role_title("Ana López", "inquilino") == "Inquilina" and demo_role_title("X", "inquilino") == "Inquilino"
    assert demo_role_title("Carlos", "arrendador") == "Arrendador" and len(DEMO_PHONES) == 6


def test_account_rules():
    TestBackend(env={"PEY_MODE": "live"})
    fake_active = {"mode": "fake", "status": "ACTIVE"}
    assert account_status(fake_active) == "ERROR" and is_unusable(fake_active) and not can_receive_payments(fake_active)
    assert account_failure_code(fake_active) == "MODO_PRUEBA"
    assert can_receive_payments({"mode": "live", "status": "ACTIVE"}) and not can_receive_payments(None)
    assert account_failure_code({"mode": "live", "status": "ERROR"}) == "CLABE_RECHAZADA"
    assert account_failure_code({"mode": "live", "status": "ACTIVE"}) is None
    f = lambda msg: account_failure_code({"mode": "live", "status": "REGISTER_FAILED", "errorMessage": msg})
    assert f("NETWORK_ERROR: x") == "SIN_RESPUESTA" and f("HTTP_503: x") == "SIN_RESPUESTA"
    assert f("INVALID_CLABE: x") == "CLABE_RECHAZADA" and f(None) == "CLABE_RECHAZADA"
