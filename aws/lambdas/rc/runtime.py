"""Function registry and execution context: the Python stand-in for Convex queries, mutations,
actions and the scheduler.

Porting a Convex function:

    # convex/receipts.ts  `export const get = query({ args: {...}, handler })`
    # -> aws/lambdas/rc/functions/receipts.py
    from rc import v
    from rc.runtime import query, app_error

    @query("receipts:get", args={"sessionToken": v.string(), "chargeId": v.id("charges")})
    def get(ctx, args):
        ...
        raise app_error("NO_ENCONTRADO")

Names are the Convex paths ("module:export", nested modules with "/": "pey/actions:sendPush").
Public kinds (query, mutation, action) are callable over HTTP (POST /rpc); internal_* kinds only
from other functions (`ctx.run_query/run_mutation/run_action`) or the scheduler.

Context (`ctx`):
    ctx.db            rc.db.Db (see its docstring)
    ctx.now()         current time in ms (float). NEVER use time.time() directly: tests control it.
    ctx.scheduler     .run_after(delay_ms, name, args) / .run_at(ts_ms, name, args) -> job id; .cancel(job_id)
    ctx.run_query(name, args) / ctx.run_mutation(name, args) / ctx.run_action(name, args)
    ctx.kind          "query" | "mutation" | "action"

Differences from Convex that ported code must respect:
  * No transactions. A mutation that raises after writing leaves earlier writes in place, so check
    everything (auth, guards, validation) BEFORE the first write, like the Convex code already does.
    For exactly-once effects use `ctx.db.claim(key)`.
  * Queries are not reactive. Clients poll (see the RPC contract).
  * Scheduled functions with delay 0 run right after the calling function returns (in production:
    an async invocation of the worker Lambda; in tests: when the test drains the scheduler).
"""

from __future__ import annotations

import importlib
import json
import os
import pkgutil
import time
from dataclasses import dataclass
from typing import Any, Callable

from . import ids
from .db import Db, MemoryBackend
from .v import ArgumentError, Validator, check_args

PUBLIC_KINDS = {"query", "mutation", "action"}


class AppError(Exception):
    """The ConvexError<string> equivalent: `code` reaches the client as errorData."""

    def __init__(self, code: str) -> None:
        super().__init__(code)
        self.code = code


def app_error(code: str) -> AppError:
    return AppError(code)


@dataclass
class Function:
    name: str
    kind: str  # query | mutation | action | internal_query | internal_mutation | internal_action
    handler: Callable[["Ctx", dict], Any]
    args: dict[str, Validator] | None

    @property
    def base_kind(self) -> str:
        return self.kind.replace("internal_", "")

    @property
    def public(self) -> bool:
        return self.kind in PUBLIC_KINDS


REGISTRY: dict[str, Function] = {}


def _register(kind: str):
    def decorator_factory(name: str, args: dict[str, Validator] | None = None):
        if ":" not in name:
            raise ValueError(f"function name must look like 'module:export', got {name}")

        def decorator(fn: Callable) -> Callable:
            if name in REGISTRY and REGISTRY[name].handler.__qualname__ != fn.__qualname__:
                raise ValueError(f"duplicate function {name}")
            REGISTRY[name] = Function(name, kind, fn, args)
            return fn

        return decorator

    return decorator_factory


query = _register("query")
mutation = _register("mutation")
action = _register("action")
internal_query = _register("internal_query")
internal_mutation = _register("internal_mutation")
internal_action = _register("internal_action")
# HTTP routes (only /pey/webhook today) are plain Python in rc/handlers, not registered here.

_loaded = False


def load_functions() -> None:
    """Imports every module under rc.functions so their decorators register."""
    global _loaded
    if _loaded:
        return
    import rc.functions as pkg

    for mod in pkgutil.walk_packages(pkg.__path__, prefix="rc.functions."):
        importlib.import_module(mod.name)
    _loaded = True


# ---------------------------------------------------------------- scheduler

class Scheduler:
    def __init__(self, runtime: "Runtime", ctx: "Ctx") -> None:
        self._runtime = runtime
        self._ctx = ctx

    def run_after(self, delay_ms: float, name: str, args: dict | None = None) -> str:
        return self.run_at(self._ctx.now() + max(0, delay_ms), name, args)

    def run_at(self, ts_ms: float, name: str, args: dict | None = None) -> str:
        if name not in REGISTRY:
            load_functions()
        if name not in REGISTRY:
            raise ValueError(f"unknown function {name}")
        job_id = ids.ulid(self._ctx.now())
        job = {"id": job_id, "name": name, "args": args or {}, "runAt": float(ts_ms)}
        self._runtime.backend.put_job(job)
        if ts_ms <= self._ctx.now():
            self._runtime.pending_immediate.append(job_id)
        return job_id

    def cancel(self, job_id: str) -> None:
        self._runtime.backend.delete_job(job_id)


# ---------------------------------------------------------------- context and runtime

class Ctx:
    def __init__(self, runtime: "Runtime", kind: str) -> None:
        self._runtime = runtime
        self.kind = kind
        self.db = Db(runtime.backend, runtime.now)
        self.scheduler = Scheduler(runtime, self)

    def now(self) -> float:
        return self._runtime.now()

    def run_query(self, name: str, args: dict | None = None) -> Any:
        return self._runtime.call(name, args or {}, internal=True, expect="query")

    def run_mutation(self, name: str, args: dict | None = None) -> Any:
        return self._runtime.call(name, args or {}, internal=True, expect="mutation")

    def run_action(self, name: str, args: dict | None = None) -> Any:
        return self._runtime.call(name, args or {}, internal=True, expect="action")


class Runtime:
    """One per Lambda container (production) or per test (memory backend + controllable clock)."""

    def __init__(self, backend: Any = None, clock: Callable[[], float] | None = None) -> None:
        self.backend = backend if backend is not None else MemoryBackend()
        self._clock = clock or (lambda: time.time() * 1000.0)
        self.pending_immediate: list[str] = []

    def now(self) -> float:
        return float(self._clock())

    def call(self, name: str, args: dict, *, internal: bool = False, expect: str | None = None) -> Any:
        load_functions()
        fn = REGISTRY.get(name)
        if fn is None or (not internal and not fn.public):
            raise LookupError(f"Could not find public function for '{name}'")
        if expect and fn.base_kind != expect:
            raise TypeError(f"{name} is a {fn.kind}, not a {expect}")
        clean = check_args(fn.args, args or {})
        result = fn.handler(Ctx(self, fn.base_kind), clean)
        return _jsonable(result)

    # ---- scheduled jobs
    def run_job(self, job: dict) -> None:
        if not self.backend.delete_job(job["id"]):
            return  # another worker took it, or it was cancelled
        try:
            self.call(job["name"], job.get("args") or {}, internal=True)
        except Exception as e:  # a failed job is logged, like a failed Convex scheduled function
            print(json.dumps({"level": "error", "msg": "scheduled function failed", "name": job["name"], "error": repr(e)}))

    def run_due_jobs(self, limit: int = 200) -> int:
        count = 0
        for job in self.backend.due_jobs(self.now())[:limit]:
            self.run_job(job)
            count += 1
        return count

    def take_immediate(self) -> list[str]:
        out, self.pending_immediate = self.pending_immediate, []
        return out


def _jsonable(value: Any) -> Any:
    """Normalizes a function result to JSON-safe values (ints stay ints, tuples become lists)."""
    if isinstance(value, dict):
        return {k: _jsonable(v) for k, v in value.items()}
    if isinstance(value, (list, tuple)):
        return [_jsonable(v) for v in value]
    if isinstance(value, float) and value.is_integer() and abs(value) < 2**53:
        return value  # keep floats as floats; JSON has one number type anyway
    return value


def production_runtime() -> Runtime:
    from .db import DynamoBackend

    return Runtime(DynamoBackend(os.environ["TABLE_NAME"]))


__all__ = [
    "AppError",
    "ArgumentError",
    "Ctx",
    "REGISTRY",
    "Runtime",
    "action",
    "app_error",
    "internal_action",
    "internal_mutation",
    "internal_query",
    "load_functions",
    "mutation",
    "query",
]
