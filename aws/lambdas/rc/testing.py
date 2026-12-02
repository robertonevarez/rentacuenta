"""Test harness mirroring convex-test, for porting convex/*.test.ts to pytest.

    from rc.testing import TestBackend
    t = TestBackend(env={"APP_ENV": "dev", "PEY_MODE": "fake", "PIN_PEPPER": "x"})
    t.clock.set_iso("2026-12-01T15:00:00Z")       # vi.useFakeTimers(); vi.setSystemTime(...)
    out = t.mutation("auth:requestCode", {"phone": "5511110001"})
    rows = t.query("charges:listForLandlord", {"sessionToken": tok})
    t.run(lambda ctx: ctx.db.insert("users", {...}))      # t.run(async (ctx) => ...)
    t.finish_in_progress_scheduled()                # runs jobs due now (zero-delay ones)
    t.finish_all_scheduled()                        # advances the clock through every pending job
    status, body = t.fetch_webhook(headers, raw_body)   # t.fetch("/pey/webhook", ...)
    with pytest.raises(AppError) as e: ...; assert e.value.code == "NO_ENCONTRADO"
    expect_app_error(lambda: t.query(...), "NO_ENCONTRADO")

Calls go through the same validation and registry as production (`internal=True` lets tests call
internal functions, like convex-test's `internal.*`).
"""

from __future__ import annotations

import datetime as _dt
from typing import Any, Callable

from . import env as _env
from .db import MemoryBackend
from .runtime import AppError, Ctx, Runtime, load_functions


class Clock:
    def __init__(self, ms: float) -> None:
        self.ms = float(ms)

    def __call__(self) -> float:
        return self.ms

    def set(self, ms: float) -> None:
        self.ms = float(ms)

    def set_iso(self, iso: str) -> None:
        self.ms = _dt.datetime.fromisoformat(iso.replace("Z", "+00:00")).timestamp() * 1000

    def advance(self, ms: float) -> None:
        self.ms += ms


# Mirrors convex/test.env.ts: everything else (PEY_MODE, SMS_MODE, APNS_*...) is unset.
DEFAULT_ENV = {
    "APP_ENV": "dev",
    "PIN_PEPPER": "test-pepper-not-a-secret",
    "PEY_WEBHOOK_SECRET": "whsec_dGVzdC13ZWJob29rLXNlY3JldC0wMTIzNDU2Nzg5MDEyMzQ1Njc4OTA=",
    "API_BASE_URL": "https://test.execute-api.example/dev",
}


class TestBackend:
    __test__ = False  # not a pytest class

    def __init__(self, env: dict[str, str | None] | None = None, now_iso: str = "2026-11-20T18:00:00Z") -> None:
        load_functions()
        merged = dict(DEFAULT_ENV)
        merged.update(env or {})
        _env.set_for_tests(merged)
        self.clock = Clock(0)
        self.clock.set_iso(now_iso)
        self.backend = MemoryBackend()
        self.runtime = Runtime(self.backend, self.clock)
        from .handlers import common

        common.set_runtime_for_tests(self.runtime)

    def set_env(self, values: dict[str, str | None]) -> None:
        _env.update_for_tests(values)

    def query(self, name: str, args: dict | None = None) -> Any:
        return self.runtime.call(name, args or {}, internal=True, expect="query")

    def mutation(self, name: str, args: dict | None = None) -> Any:
        return self.runtime.call(name, args or {}, internal=True, expect="mutation")

    def action(self, name: str, args: dict | None = None) -> Any:
        return self.runtime.call(name, args or {}, internal=True, expect="action")

    def public(self, name: str, args: dict | None = None) -> Any:
        """Calls like a client would: internal functions are refused."""
        return self.runtime.call(name, args or {})

    def run(self, fn: Callable[[Ctx], Any]) -> Any:
        return fn(Ctx(self.runtime, "mutation"))

    def scheduled(self) -> list[dict]:
        return self.backend.all_jobs()

    def finish_in_progress_scheduled(self) -> int:
        self.runtime.pending_immediate.clear()
        n = 0
        for _ in range(50):
            ran = self.runtime.run_due_jobs()
            n += ran
            if not ran:
                break
        return n

    def finish_all_scheduled(self, max_rounds: int = 200) -> int:
        """Advances the clock to each pending job in turn and runs it (like vi.runAllTimers +
        t.finishAllScheduledFunctions)."""
        n = 0
        for _ in range(max_rounds):
            n += self.finish_in_progress_scheduled()
            jobs = self.backend.all_jobs()
            if not jobs:
                break
            nxt = jobs[0]["runAt"]
            if nxt > self.clock.ms:
                self.clock.set(nxt)
        return n

    def fetch_webhook(self, headers: dict[str, str], raw_body: str) -> tuple[int, dict]:
        """POSTs to /pey/webhook through the real webhook Lambda handler."""
        import json

        from .handlers import webhook

        resp = webhook.handler(
            {"httpMethod": "POST", "path": "/pey/webhook", "headers": headers, "body": raw_body, "isBase64Encoded": False},
            None,
        )
        return resp["statusCode"], json.loads(resp["body"] or "{}")

    def rpc(self, path: str, args: dict | None = None) -> tuple[int, dict]:
        """POSTs to /rpc through the real API Lambda handler."""
        import json

        from .handlers import rpc

        resp = rpc.handler({"httpMethod": "POST", "path": "/rpc", "body": json.dumps({"path": path, "args": args or {}})}, None)
        return resp["statusCode"], json.loads(resp["body"])


def expect_app_error(fn: Callable[[], Any], code: str) -> None:
    try:
        fn()
    except AppError as e:
        assert e.code == code, f"expected {code}, got {e.code}"
        return
    raise AssertionError(f"expected AppError {code}, nothing was raised")
