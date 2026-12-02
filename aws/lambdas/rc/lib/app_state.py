"""Key/value app state (convex/lib/appState.ts)."""

from __future__ import annotations

from .time import mexico_date


def get_state(ctx, key: str) -> str | None:
    row = ctx.db.query("app_state").with_index("by_key", key).unique()
    return row["value"] if row else None


def set_state(ctx, key: str, value: str) -> None:
    row = ctx.db.query("app_state").with_index("by_key", key).unique()
    updated_at = ctx.now()
    if row:
        ctx.db.patch(row["_id"], {"value": value, "updatedAt": updated_at})
    else:
        ctx.db.insert("app_state", {"key": key, "value": value, "updatedAt": updated_at})


def stored_today(ctx) -> str:
    """Stored "today" for queries; falls back to the clock before the first midnight run."""
    return get_state(ctx, "today") or mexico_date(ctx.now())
