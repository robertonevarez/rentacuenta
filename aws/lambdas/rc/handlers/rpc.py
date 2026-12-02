"""POST /rpc — calls a public function by its Convex path.

Request:  {"path": "charges:listForLandlord", "args": {...}}
Response (HTTP 200): {"status": "success", "value": <result>}
          (HTTP 200): {"status": "error", "errorMessage": "<CODE>", "errorData": "<CODE>"}   app error (ConvexError)
          (HTTP 400): {"status": "error", "errorMessage": "<why>"}                            bad request / bad args
          (HTTP 404): {"status": "error", "errorMessage": "Could not find public function ..."}
          (HTTP 500): {"status": "error", "errorMessage": "Server Error"}
Clients treat `errorData` exactly like a ConvexError's data.
"""

from __future__ import annotations

import base64
import json
import traceback

from ..runtime import AppError, ArgumentError
from .common import kick_immediate, runtime

CORS = {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Allow-Headers": "content-type",
    "Access-Control-Max-Age": "600",
}


def _resp(status: int, body: dict) -> dict:
    return {
        "statusCode": status,
        "headers": {"content-type": "application/json", "cache-control": "no-store", **CORS},
        "body": json.dumps(body, ensure_ascii=False, separators=(",", ":")),
    }


def handler(event, context):
    if (event.get("httpMethod") or "").upper() == "OPTIONS":
        return {"statusCode": 204, "headers": CORS, "body": ""}
    raw = event.get("body") or ""
    if event.get("isBase64Encoded"):
        raw = base64.b64decode(raw).decode("utf-8")
    try:
        req = json.loads(raw)
        path = req["path"]
        args = req.get("args") or {}
        if not isinstance(path, str) or not isinstance(args, dict):
            raise ValueError
    except Exception:
        return _resp(400, {"status": "error", "errorMessage": "Expected JSON {path, args}"})
    rt = runtime()
    try:
        value = rt.call(path, args)
    except AppError as e:
        rt.take_immediate()  # jobs scheduled before the error still run on the next tick
        return _resp(200, {"status": "error", "errorMessage": e.code, "errorData": e.code})
    except ArgumentError as e:
        return _resp(400, {"status": "error", "errorMessage": f"ArgumentValidationError: {e}"})
    except LookupError as e:
        return _resp(404, {"status": "error", "errorMessage": str(e)})
    except Exception:
        traceback.print_exc()
        return _resp(500, {"status": "error", "errorMessage": "Server Error"})
    try:
        kick_immediate(rt)
    except Exception:
        traceback.print_exc()
    return _resp(200, {"status": "success", "value": value})
