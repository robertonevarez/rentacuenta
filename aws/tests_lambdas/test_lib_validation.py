import datetime as dt

import pytest

from rc.lib.time import add_days, days_between, due_date_for, is_valid_date, mexico_date, mexico_time_ms, next_period, add_months
from rc.lib.validation import (
    PEY_TEST_CLABE, clabe_check_digit, is_valid_centavos, is_valid_clabe, is_valid_phone, normalize_phone,
)


def utc_ms(*a):
    return dt.datetime(*a, tzinfo=dt.timezone.utc).timestamp() * 1000


def test_clabe_accepts_valid():
    assert is_valid_clabe(PEY_TEST_CLABE)
    assert is_valid_clabe("012180001234567899")
    assert is_valid_clabe("002010077777777771")


def test_clabe_rejects_invalid():
    body = PEY_TEST_CLABE[:17]
    wrong = (clabe_check_digit(body) + 1) % 10
    assert not is_valid_clabe(body + str(wrong))
    assert not is_valid_clabe(PEY_TEST_CLABE[:17])
    assert not is_valid_clabe(PEY_TEST_CLABE + "0")
    assert not is_valid_clabe("01218001582622571A")
    assert not is_valid_clabe("")


def test_phone_national_only():
    assert is_valid_phone("5512345678")
    assert is_valid_phone("6641234567")
    for bad in ("+525512345678", "551234567", "0551234567", "1551234567"):
        assert not is_valid_phone(bad)


@pytest.mark.parametrize("text", [
    "5512345678", "55 1234 5678", "(55) 1234-5678", "55.1234.5678", "+52 55 1234 5678", "+52 1 55 1234 5678",
    "0052 55 1234 5678", "00 52 1 55 1234 5678", "044 55 1234 5678", "045 55 1234 5678", "01 55 1234 5678",
])
def test_normalize_phone(text):
    assert normalize_phone(text) == "5512345678"


@pytest.mark.parametrize("text", ["551234567", "55123456789", "+1 415 555 0100", "52 1551234567"])
def test_normalize_leaves_invalid(text):
    assert not is_valid_phone(normalize_phone(text))


def test_centavos():
    assert is_valid_centavos(1) and is_valid_centavos(1_250_000)
    assert not is_valid_centavos(0) and not is_valid_centavos(-5) and not is_valid_centavos(1.5)
    assert not is_valid_centavos(True)


def test_mexico_date_switches_at_0600_utc():
    assert mexico_date(utc_ms(2026, 11, 18, 5, 59)) == "2026-11-17"
    assert mexico_date(utc_ms(2026, 11, 18, 6, 0)) == "2026-11-18"


def test_date_helpers():
    assert due_date_for("2026-02", 31) == "2026-02-28"
    assert due_date_for("2028-02", 30) == "2028-02-29"
    assert due_date_for("2026-11", 5) == "2026-11-05"
    assert add_days("2026-02-27", 3) == "2026-03-02"
    assert days_between("2026-11-15", "2026-11-19") == 4
    assert not is_valid_date("2026-02-30")
    assert is_valid_date("2026-02-28") and not is_valid_date("2026-2-28") and not is_valid_date("x")
    assert next_period("2026-12") == "2027-01" and next_period("2026-03") == "2026-04"
    assert add_months("2026-11", 3) == "2027-02" and add_months("2026-11", -11) == "2025-12"
    assert mexico_time_ms("2026-11-20", 9) == utc_ms(2026, 11, 20, 15)
