"""Tests for the platform core: db, scheduler, rpc."""

import json

import pytest

from rc import v
from rc.runtime import REGISTRY, app_error, internal_mutation, mutation, query
from rc.testing import TestBackend, expect_app_error


@mutation("zz_core:add", args={"phone": v.string(), "seeded": v.optional(v.boolean())})
def _add(ctx, args):
    return ctx.db.insert("users", {"phone": args["phone"], "name": "X", "seeded": args.get("seeded"), "createdAt": ctx.now()})


@query("zz_core:byPhone", args={"phone": v.string()})
def _by_phone(ctx, args):
    return ctx.db.query("users").with_index("by_phone", args["phone"]).unique()


@query("zz_core:fail", args={})
def _fail(ctx, args):
    raise app_error("NO_ENCONTRADO")


@internal_mutation("zz_core:later", args={"id": v.id("users")})
def _later(ctx, args):
    ctx.db.patch(args["id"], {"name": "Later"})
    return None


@mutation("zz_core:schedule", args={"id": v.id("users"), "delay": v.number()})
def _schedule(ctx, args):
    return ctx.scheduler.run_after(args["delay"], "zz_core:later", {"id": args["id"]})


def test_insert_get_patch_query():
    t = TestBackend()
    uid = t.mutation("zz_core:add", {"phone": "5511110001"})
    assert uid.startswith("users_")
    doc = t.query("zz_core:byPhone", {"phone": "5511110001"})
    assert doc["_id"] == uid and doc["name"] == "X" and "seeded" not in doc
    t.run(lambda ctx: ctx.db.patch(uid, {"name": "Y", "createdAt": None}))
    doc = t.run(lambda ctx: ctx.db.get(uid))
    assert doc["name"] == "Y" and "createdAt" not in doc


def test_index_order_and_range():
    t = TestBackend()

    def seed(ctx):
        lease = "leases_01JABCDEFGHJKMNPQRSTVWXYZ0"
        for period in ["2026-10", "2026-12", "2026-11"]:
            ctx.db.insert("charges", {"leaseId": lease, "period": period, "status": "paid"})
        return lease

    lease = t.run(seed)
    rows = t.run(lambda ctx: ctx.db.query("charges").with_index("by_lease_period", lease).order("desc").collect())
    assert [r["period"] for r in rows] == ["2026-12", "2026-11", "2026-10"]
    rows = t.run(lambda ctx: ctx.db.query("charges").with_index("by_lease_period", lease, gte="2026-11").collect())
    assert [r["period"] for r in rows] == ["2026-11", "2026-12"]
    one = t.run(lambda ctx: ctx.db.query("charges").with_index("by_lease_period", lease, "2026-11").unique())
    assert one["period"] == "2026-11"


def test_undefined_eq_and_claim():
    t = TestBackend()
    t.mutation("zz_core:add", {"phone": "5511110002"})
    t.mutation("zz_core:add", {"phone": "5511110003", "seeded": True})
    seeded = t.run(lambda ctx: ctx.db.query("users").with_index("by_seeded", True).collect())
    unseeded = t.run(lambda ctx: ctx.db.query("users").with_index("by_seeded", None).collect())
    assert len(seeded) == 1 and len(unseeded) == 1
    assert t.run(lambda ctx: ctx.db.claim("k")) is True
    assert t.run(lambda ctx: ctx.db.claim("k")) is False


def test_scheduler():
    t = TestBackend()
    uid = t.mutation("zz_core:add", {"phone": "5511110004"})
    t.mutation("zz_core:schedule", {"id": uid, "delay": 60_000})
    t.finish_in_progress_scheduled()
    assert t.run(lambda ctx: ctx.db.get(uid))["name"] == "X"
    t.finish_all_scheduled()
    assert t.run(lambda ctx: ctx.db.get(uid))["name"] == "Later"


def test_rpc_handler_and_errors():
    t = TestBackend()
    status, body = t.rpc("zz_core:add", {"phone": "5511110005"})
    assert status == 200 and body["status"] == "success"
    status, body = t.rpc("zz_core:fail", {})
    assert status == 200 and body == {"status": "error", "errorMessage": "NO_ENCONTRADO", "errorData": "NO_ENCONTRADO"}
    status, body = t.rpc("zz_core:later", {"id": body.get("x", "users_01JABCDEFGHJKMNPQRSTVWXYZ0")})
    assert status == 404  # internal functions are not public
    status, body = t.rpc("zz_core:add", {"phone": 5})
    assert status == 400
    expect_app_error(lambda: t.query("zz_core:fail", {}), "NO_ENCONTRADO")
    # zero-delay jobs run inline after an RPC when no worker Lambda is configured
    uid = t.mutation("zz_core:add", {"phone": "5511110006"})
    status, _ = t.rpc("zz_core:schedule", {"id": uid, "delay": 0})
    assert t.run(lambda ctx: ctx.db.get(uid))["name"] == "Later"
