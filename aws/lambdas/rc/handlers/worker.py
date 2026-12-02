"""Worker Lambda: cron jobs, the scheduler tick, and zero-delay jobs.

Events:
  {"cron": "jobs:midnight"}             EventBridge rule -> runs that internal function with {} args
  {"job": "tick"}                       every minute -> runs every due scheduled job
  {"job": "run_jobs", "ids": [...]}     async kick from the api Lambda -> runs those jobs now
  {"admin": "loginCodes:set", "args": {...}}   scripts/admin.py (needs lambda:InvokeFunction)
"""

from __future__ import annotations

from ..runtime import AppError, ArgumentError
from .common import kick_immediate, runtime

# Convex crons (convex/crons.ts) -> EventBridge schedules in the CDK stack (UTC).
CRONS = {
    "jobs:midnight": "cron(1 6 * * ? *)",
    "jobs:morningPushes": "cron(7 14 * * ? *)",
    "jobs:dueTomorrowReminders": "cron(0 15 * * ? *)",
    "bankAccounts:pollPending": "cron(17 0/3 * * ? *)",
    "bankAccounts:failStuckRegistering": "cron(0/10 * * * ? *)",
}
TICK_SCHEDULE = "rate(1 minute)"

# The only functions an {"admin": ...} event may run.
ADMIN_FUNCTIONS = (
    "loginCodes:set",
    "loginCodes:remove",
    "loginCodes:list",
    "allowList:add",
    "allowList:remove",
    "allowList:list",
)


def handler(event, context):
    rt = runtime()
    if "admin" in event:
        return run_admin(rt, event["admin"], event.get("args") or {})
    if "cron" in event:
        rt.call(event["cron"], {}, internal=True)
    elif event.get("job") == "run_jobs":
        wanted = set(event.get("ids") or [])
        for job in rt.backend.due_jobs(rt.now()):
            if job["id"] in wanted:
                rt.run_job(job)
    else:
        rt.run_due_jobs()
    # Jobs that scheduled zero-delay follow-ups: run them in this same invocation.
    for _ in range(5):
        if not rt.pending_immediate:
            break
        kick_immediate_inline(rt)
    return {"ok": True}


def run_admin(rt, name: str, args: dict) -> dict:
    """Errors come back as a code only: an exception message could echo the args into the logs."""
    if name not in ADMIN_FUNCTIONS:
        return {"ok": False, "error": "UNKNOWN_FUNCTION"}
    try:
        return {"ok": True, "result": rt.call(name, args, internal=True)}
    except AppError as e:
        return {"ok": False, "error": e.code}
    except ArgumentError:
        return {"ok": False, "error": "DATOS_INVALIDOS"}


def kick_immediate_inline(rt) -> None:
    ids = set(rt.take_immediate())
    for job in rt.backend.due_jobs(rt.now()):
        if job["id"] in ids:
            rt.run_job(job)
