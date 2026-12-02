"""ULIDs (time-sortable ids) and random tokens, standard library only."""

import secrets

_ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"


_last_ms = -1
_last_rand = 0


def ulid(now_ms: float) -> str:
    """Monotonic within a process: ids made in the same millisecond sort in creation order."""
    global _last_ms, _last_rand
    t = int(now_ms)
    if t == _last_ms:
        _last_rand += 1
    else:
        _last_ms = t
        _last_rand = secrets.randbits(70)  # leave headroom below 2**80 for increments
    time_part = ""
    for _ in range(10):
        time_part = _ALPHABET[t % 32] + time_part
        t //= 32
    r = _last_rand
    rand = ""
    for _ in range(16):
        rand = _ALPHABET[r % 32] + rand
        r //= 32
    return time_part + rand


def ulid_time_ms(value: str) -> int | None:
    """The millisecond timestamp inside a ULID, or None if it is not one."""
    if not is_ulid(value):
        return None
    t = 0
    for ch in value[:10]:
        t = t * 32 + _ALPHABET.index(ch)
    return t


def is_ulid(value: str) -> bool:
    return isinstance(value, str) and len(value) == 26 and all(c in _ALPHABET for c in value)
