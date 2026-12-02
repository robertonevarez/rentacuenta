"""Live Pey client over urllib (convex/pey/live.ts)."""

from __future__ import annotations

import json
import urllib.error
import urllib.parse
import urllib.request
from typing import Callable

from .types import PeyClient, pey_error

PEY_BASE_URL = "https://api.pey.mx"
TIMEOUT_SECONDS = 20

# (method, url, headers, body bytes or None) -> (status, text). May raise for network errors.
Transport = Callable[[str, str, dict, "bytes | None"], "tuple[int, str]"]


def not_configured_error() -> dict:
    return pey_error(0, "PEY_NOT_CONFIGURED", "Pey live mode needs PEY_API_KEY")


def urllib_transport(method: str, url: str, headers: dict, body: bytes | None) -> tuple[int, str]:
    request = urllib.request.Request(url, data=body, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=TIMEOUT_SECONDS) as response:
            return response.status, response.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")


class LiveClient(PeyClient):
    mode = "live"

    def __init__(self, api_key: str, transport: Transport = urllib_transport) -> None:
        self._api_key = api_key
        self._transport = transport

    def _call(self, method: str, path: str, body: dict | None = None) -> dict:
        headers = {"Authorization": f"Bearer {self._api_key}", "Accept": "application/json"}
        data = None
        if body is not None:
            headers["Content-Type"] = "application/json"
            data = json.dumps(body).encode("utf-8")
        try:
            status, text = self._transport(method, f"{PEY_BASE_URL}{path}", headers, data)
        except Exception as e:  # noqa: BLE001 - any transport failure is a network error
            return pey_error(0, "NETWORK_ERROR", str(e))
        try:
            parsed = json.loads(text) if text else {}
            payload = parsed if isinstance(parsed, dict) else {}
        except ValueError:
            payload = {}
        if not 200 <= status < 300:
            err = payload.get("error") if isinstance(payload.get("error"), dict) else {}
            return pey_error(
                status,
                err.get("type") or f"HTTP_{status}",
                err.get("message") or text[:200],
                err.get("requestId"),
            )
        return {"ok": True, **payload}

    def register_bank_account(self, input: dict) -> dict:
        return self._call("POST", "/bank-account", input)

    def get_bank_account(self, id: str) -> dict:
        return self._call("GET", f"/bank-account/{urllib.parse.quote(id, safe='')}")

    def create_push(self, input: dict) -> dict:
        return self._call("POST", "/codi/pn", input)

    def create_qr(self, input: dict) -> dict:
        return self._call("POST", "/codi/qr", {**input, "generateImage": False})


class NotConfiguredClient(PeyClient):
    mode = "live"

    def register_bank_account(self, input: dict) -> dict:
        return not_configured_error()

    def get_bank_account(self, id: str) -> dict:
        return not_configured_error()

    def create_push(self, input: dict) -> dict:
        return not_configured_error()

    def create_qr(self, input: dict) -> dict:
        return not_configured_error()


def make_live_client(api_key: str, transport: Transport = urllib_transport) -> PeyClient:
    return LiveClient(api_key, transport)


def make_not_configured_client() -> PeyClient:
    return NotConfiguredClient()
