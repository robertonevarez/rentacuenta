"""SMS login codes (convex/lib/smsCode.ts)."""

from __future__ import annotations

import re
import secrets

from .crypto import sha256_hex
from .env import pin_pepper, sms_mode, sms_static_code

CODE_LENGTH = 6
CODE_TTL_MS = 10 * 60_000
MAX_CODE_ATTEMPTS = 5
# A second request inside this window reuses the code already sent instead of sending another.
RESEND_AFTER_MS = 30_000
MAX_CODES_PER_HOUR = 5
# How long a verified phone may take to finish sign-up (the name step).
SIGNUP_TTL_MS = 30 * 60_000


def is_code_shaped(code: str) -> bool:
    return bool(re.fullmatch(rf"[0-9]{{{CODE_LENGTH}}}", code or ""))


def new_code() -> str:
    """Static mode always issues the same code and sends nothing; live mode draws a random one."""
    if sms_mode() == "static":
        return sms_static_code()
    return str(secrets.randbelow(10**CODE_LENGTH)).zfill(CODE_LENGTH)


def hash_code(phone: str, code: str) -> str:
    """Codes are stored only as a peppered hash bound to the phone."""
    return sha256_hex(f"{pin_pepper()}:sms:{phone}:{code}")
