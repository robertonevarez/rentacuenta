"""convex/appState.ts"""

from __future__ import annotations

from rc import v
from rc.lib.app_state import set_state, stored_today
from rc.lib.auth import require_user
from rc.lib.errors import app_error
from rc.lib.time import is_valid_date
from rc.runtime import internal_mutation, query


@query("appState:today", args={"sessionToken": v.string()})
def today(ctx, args):
    require_user(ctx, args["sessionToken"])
    return stored_today(ctx)


@internal_mutation("appState:setToday", args={"date": v.string()})
def set_today(ctx, args):
    if not is_valid_date(args["date"]):
        raise app_error("DATOS_INVALIDOS")
    set_state(ctx, "today", args["date"])
    return None
