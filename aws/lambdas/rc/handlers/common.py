"""Shared Lambda plumbing: one Runtime per container, and kicking zero-delay scheduled jobs."""

from __future__ import annotations

import json
import os

from ..runtime import Runtime, production_runtime

_runtime: Runtime | None = None


def runtime() -> Runtime:
    global _runtime
    if _runtime is None:
        _runtime = production_runtime()
    return _runtime


def set_runtime_for_tests(rt: Runtime | None) -> None:
    global _runtime
    _runtime = rt


def kick_immediate(rt: Runtime) -> None:
    """Runs zero-delay jobs scheduled by the call that just finished, in the worker Lambda (async)."""
    job_ids = rt.take_immediate()
    if not job_ids:
        return
    worker = os.environ.get("WORKER_FUNCTION_NAME")
    if not worker:  # local runs and tests: run them inline
        for job in rt.backend.due_jobs(rt.now()):
            if job["id"] in job_ids:
                rt.run_job(job)
        return
    import boto3

    boto3.client("lambda").invoke(
        FunctionName=worker,
        InvocationType="Event",
        Payload=json.dumps({"job": "run_jobs", "ids": job_ids}).encode(),
    )
