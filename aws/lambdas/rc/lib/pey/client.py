"""Pey client selection and the guarded request paths (convex/pey/client.ts)."""

from __future__ import annotations

from typing import Callable

from ..env import pey_api_key, pey_mode
from .fake import make_fake_client
from .guards import assert_sendable
from .live import make_live_client, make_not_configured_client
from .types import PeyClient


def pey_client_for(row_mode: str | None = None, now: Callable[[], float] | None = None) -> PeyClient:
    """Live requests need both PEY_MODE=live and PEY_API_KEY. Anything else gets the fake client, or
    a client that fails with PEY_NOT_CONFIGURED for rows that were created in live mode. `now`
    (ms, e.g. `ctx.now`) drives the fake client's 30 s activation."""
    row_mode = row_mode or pey_mode()
    if row_mode == "fake":
        return make_fake_client(now) if now else make_fake_client()
    key = pey_api_key()
    if pey_mode() != "live" or not key:
        return make_not_configured_client()
    return make_live_client(key)


def _guard_refusal(guard: dict) -> dict | None:
    result = assert_sendable(guard)
    return None if result["ok"] else {"ok": False, "guard": result["code"]}


def guarded_create_push(client: PeyClient, guard: dict, request: dict) -> dict:
    """The only path to Pey's push endpoint; the amount always comes from the guarded centavos.
    `guard` is a GuardInput with kind "push" and a phone; returns {"ok": False, "guard": code} when
    refused, else the client's result."""
    refusal = _guard_refusal(guard)
    if refusal:
        return refusal
    return client.create_push({**request, "amount": guard["amountCentavos"] / 100, "phoneNumber": guard["phone"]})


def guarded_create_qr(client: PeyClient, guard: dict, request: dict) -> dict:
    """The only path to Pey's QR endpoint."""
    refusal = _guard_refusal(guard)
    if refusal:
        return refusal
    return client.create_qr({**request, "amount": guard["amountCentavos"] / 100})
