"""Worker Lambda: cron jobs, the scheduler tick, and zero-delay jobs.

Events:
  {"cron": "jobs:midnight"}             EventBridge rule -> runs that internal function with {} args
  {"job": "tick"}                       every minute -> runs every due scheduled job
  {"job": "run_jobs", "ids": [...]}     async kick from the api Lambda -> runs those jobs now
"""

from __future__ import annotations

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


def handler(event, context):
    rt = runtime()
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


def kick_immediate_inline(rt) -> None:
    ids = set(rt.take_immediate())
    for job in rt.backend.due_jobs(rt.now()):
        if job["id"] in ids:
            rt.run_job(job)
