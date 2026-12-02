"""Configuration, the Lambda counterpart of Convex environment variables.

`get("PEY_MODE")` looks in, in order: test overrides, the Lambda environment, then the JSON secret
named by SECRET_ARN (Secrets Manager, read once per cold start). Secrets (PEY_API_KEY,
PEY_WEBHOOK_SECRET, PIN_PEPPER, APNS_PRIVATE_KEY, ...) live only in the secret; plain settings
(APP_ENV, PEY_MODE, SMS_MODE, ...) are Lambda environment variables set by CDK.

Names are the same as in the Convex deployment (convex/lib/env.ts), except:
  CONVEX_SITE_URL -> API_BASE_URL (the API Gateway stage URL; may be empty).
"""

from __future__ import annotations

import json
import os
import threading

_overrides: dict[str, str | None] = {}
_secret_cache: dict[str, str] | None = None
_lock = threading.Lock()


def _secret() -> dict[str, str]:
    global _secret_cache
    if _secret_cache is not None:
        return _secret_cache
    with _lock:
        if _secret_cache is None:
            arn = os.environ.get("SECRET_ARN")
            values: dict[str, str] = {}
            if arn:
                import boto3

                raw = boto3.client("secretsmanager").get_secret_value(SecretId=arn)["SecretString"]
                values = {k: str(v) for k, v in json.loads(raw).items() if v not in (None, "")}
            _secret_cache = values
    return _secret_cache


def get(name: str) -> str | None:
    if name in _overrides:
        return _overrides[name]
    value = os.environ.get(name)
    if value not in (None, ""):
        return value
    return _secret().get(name) or None


# ---- test helpers
def set_for_tests(values: dict[str, str | None]) -> None:
    global _secret_cache
    _overrides.clear()
    _overrides.update(values)
    _secret_cache = {}


def update_for_tests(values: dict[str, str | None]) -> None:
    _overrides.update(values)
