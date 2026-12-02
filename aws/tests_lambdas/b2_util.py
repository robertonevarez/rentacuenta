"""Small assertions shared by the units/tenants/leases/bankAccounts/invites tests."""

from __future__ import annotations

from rc.runtime import AppError


def match(actual, expected, path="value"):
    """Like vitest's toMatchObject: every key of `expected` must match; extra keys in `actual` are fine."""
    if isinstance(expected, dict):
        assert isinstance(actual, dict), f"{path}: expected an object, got {actual!r}"
        for k, e in expected.items():
            if e is None:
                assert actual.get(k) is None, f"{path}.{k}: expected absent/null, got {actual.get(k)!r}"
            else:
                assert k in actual, f"{path}.{k} is missing in {actual!r}"
                match(actual[k], e, f"{path}.{k}")
    else:
        assert actual == expected, f"{path}: {actual!r} != {expected!r}"


def rejects(fn, code):
    try:
        fn()
    except AppError as e:
        assert e.code == code, f"expected {code}, got {e.code}"
        return
    raise AssertionError(f"expected AppError {code}, nothing was raised")


def get(t, doc_id):
    return t.run(lambda ctx: ctx.db.get(doc_id))


def all_rows(t, table):
    return t.run(lambda ctx: ctx.db.query(table).collect())
