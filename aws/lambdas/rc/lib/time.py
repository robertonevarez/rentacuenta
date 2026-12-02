"""Mexico City dates as "YYYY-MM-DD" strings (convex/lib/time.ts). Mexico City is a fixed UTC-6
(no daylight saving since 2022), so the offset is a constant like in the Convex code.
`add_days`, `days_between`, `period_of`, `add_months`, `due_date_for` and `GRACE_DAYS` are the same
functions as in rc.lib.score / rc.lib.tenant_score."""

from __future__ import annotations

import datetime as _dt
import re

from .score import add_days, days_between
from .tenant_score import GRACE_DAYS, add_months, due_date_for, period_of

DAY_MS = 86_400_000
MEXICO_CITY_OFFSET_MS = 6 * 3_600_000

__all__ = [
    "DAY_MS", "GRACE_DAYS", "MEXICO_CITY_OFFSET_MS", "add_days", "add_months", "days_between",
    "due_date_for", "is_valid_date", "mexico_date", "mexico_time_ms", "next_period", "period_of",
]

_EPOCH = _dt.datetime(1970, 1, 1, tzinfo=_dt.timezone.utc)


def mexico_date(now_ms: float) -> str:
    moment = _EPOCH + _dt.timedelta(milliseconds=now_ms - MEXICO_CITY_OFFSET_MS)
    return moment.strftime("%Y-%m-%d")


def is_valid_date(date: str) -> bool:
    if not isinstance(date, str) or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", date):
        return False
    try:
        return _dt.date.fromisoformat(date).isoformat() == date
    except ValueError:
        return False


def next_period(period: str) -> str:
    year, month = int(period[:4]), int(period[5:7])
    return f"{year + 1}-01" if month == 12 else f"{year}-{month + 1:02d}"


def mexico_time_ms(date: str, hour: int) -> int:
    """The instant it is `hour`:00 in Mexico City on `date`."""
    d = _dt.date.fromisoformat(date)
    midnight_utc = _dt.datetime(d.year, d.month, d.day, tzinfo=_dt.timezone.utc)
    return int((midnight_utc - _EPOCH).total_seconds() * 1000) + hour * 3_600_000 + MEXICO_CITY_OFFSET_MS
