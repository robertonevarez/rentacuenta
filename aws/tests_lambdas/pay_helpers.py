"""Shared bits of the money-path tests (ported from the TS tests' local helpers)."""

from __future__ import annotations

import datetime as dt

from helpers import charge_for_lease, landlord_with_lease, setup, sign_up


def utc_ms(y: int, m: int, d: int, hh: int = 0, mm: int = 0, ss: int = 0) -> int:
    return int(dt.datetime(y, m, d, hh, mm, ss, tzinfo=dt.timezone.utc).timestamp() * 1000)


def iso_of(ms: int) -> str:
    return dt.datetime.fromtimestamp(ms / 1000, dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def make_backend(now_ms: int, env: dict | None = None):
    return setup(env=env, now_iso=iso_of(now_ms))


def run_now(t) -> None:
    """Runs the functions scheduled for now (the Pey action, a simulated webhook) but not later ones
    such as expiries."""
    t.clock.advance(2_000)
    t.finish_in_progress_scheduled()


def with_tenant(t, **opts) -> dict:
    a = landlord_with_lease(t, **opts)
    tenant = sign_up(t, phone=a["tenantPhone"], name="Ana López")
    return {**a, "tenant": tenant, "charge": charge_for_lease(t, a["leaseId"]), "rent": charge_for_lease(t, a["leaseId"])}


def row(t, doc_id):
    return t.run(lambda ctx: ctx.db.get(doc_id))


def patch(t, doc_id, fields: dict) -> None:
    t.run(lambda ctx: ctx.db.patch(doc_id, fields))


def all_rows(t, table: str) -> list[dict]:
    return t.run(lambda ctx: ctx.db.query(table).collect())


def attempts_of(t, charge_id: str) -> list[dict]:
    return t.run(lambda ctx: ctx.db.query("payment_attempts").with_index("by_charge", charge_id).collect())
