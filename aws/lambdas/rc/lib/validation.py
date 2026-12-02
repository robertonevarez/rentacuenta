"""Phone, CLABE and amount validation (convex/lib/validation.ts)."""

from __future__ import annotations

import re

PEY_TEST_CLABE = "012180015826225713"

_CLABE_WEIGHTS = (3, 7, 1)
_PHONE_PREFIXES = ("521", "52", "044", "045", "01")


def is_valid_phone(phone: str) -> bool:
    """A Mexican national number: 10 digits, never starting with 0 or 1 (numbering plan since 2019)."""
    return bool(re.fullmatch(r"[2-9][0-9]{9}", phone or ""))


def normalize_phone(text: str) -> str:
    """The 10-digit national number inside `text` when there is one, ignoring non-digits and the
    prefixes people still paste: +52, +52 1, 00 52, 044, 045 and 01. Otherwise its digits, which
    `is_valid_phone` then rejects. Mirrors `Phone.normalize` in the iOS app."""
    digits = re.sub(r"\D", "", text)
    if len(digits) > 12 and digits.startswith("00"):
        digits = digits[2:]
    for prefix in _PHONE_PREFIXES:
        if len(digits) == 10 + len(prefix) and digits.startswith(prefix):
            national = digits[len(prefix):]
            if is_valid_phone(national):
                return national
    return digits


def clabe_check_digit(first17: str) -> int:
    total = sum((int(first17[i]) * _CLABE_WEIGHTS[i % 3]) % 10 for i in range(17))
    return (10 - (total % 10)) % 10


def is_valid_clabe(clabe: str) -> bool:
    if not isinstance(clabe, str) or not re.fullmatch(r"[0-9]{18}", clabe):
        return False
    return clabe_check_digit(clabe[:17]) == int(clabe[17])


def is_valid_centavos(amount) -> bool:
    if isinstance(amount, bool):
        return False
    if isinstance(amount, float):
        if not amount.is_integer():
            return False
        amount = int(amount)
    return isinstance(amount, int) and amount > 0
