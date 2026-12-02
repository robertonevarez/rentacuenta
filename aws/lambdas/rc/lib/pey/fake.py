"""Fake Pey client: same interface as the live one, no network (convex/pey/fake.ts). Accounts
activate 30 s after registration, which is stateless: the registration time is inside the id.

`deliver_webhook` (the signed simulated webhook) is not here: it needs the webhook handler and
lives with the payments code (rc.handlers.webhook.handle). Use FAKE_WEBHOOK_ID_PREFIX for its ids."""

from __future__ import annotations

import json
import time
from typing import Callable

from ... import ids
from ..crypto import random_bytes, to_hex
from ..validation import is_valid_clabe
from .types import PeyClient, pey_error

FAKE_ACTIVATION_DELAY_MS = 30_000
FAKE_WEBHOOK_ID_PREFIX = "msg_fake_"


def fake_id(now_ms: float) -> str:
    return f"fake_{ids.ulid(now_ms)}"


def fake_id_time(id: str) -> int | None:
    """Registration time (ms) inside a fake id, or None."""
    return ids.ulid_time_ms(id[len("fake_"):len("fake_") + 26]) if id.startswith("fake_") else None


def random_digits(length: int) -> str:
    return "".join(str(b % 10) for b in random_bytes(length))


def _wall_clock_ms() -> float:
    return time.time() * 1000


class FakeClient(PeyClient):
    mode = "fake"

    def __init__(self, now: Callable[[], float] = _wall_clock_ms) -> None:
        self._now = now

    def register_bank_account(self, input: dict) -> dict:
        if not is_valid_clabe(input["clabe"]):
            return pey_error(400, "INVALID_CLABE", "clabe is not valid")
        return {"ok": True, "id": fake_id(self._now()), "codiStatus": "PENDING"}

    def get_bank_account(self, id: str) -> dict:
        registered_at = fake_id_time(id)
        if registered_at is None:
            return pey_error(404, "BANK_ACCOUNT_NOT_FOUND", "Bank Account not found")
        active = self._now() - registered_at >= FAKE_ACTIVATION_DELAY_MS
        return {"ok": True, "id": id, "codiStatus": "ACTIVE" if active else "PENDING"}

    def create_push(self, input: dict | None = None) -> dict:
        return {"ok": True, "transactionId": fake_id(self._now()), "codiId": random_digits(20)}

    def create_qr(self, input: dict | None = None) -> dict:
        idc = to_hex(random_bytes(5))
        return {
            "ok": True,
            "id": idc,
            "qrString": json.dumps({"TYP": 1, "v": "01", "ic": 0, "IDC": idc}, separators=(",", ":")),
        }


def make_fake_client(now: Callable[[], float] = _wall_clock_ms) -> PeyClient:
    """`now` returns ms; pass `ctx.now` so tests control the 30 s activation."""
    return FakeClient(now)


def bank_account_activated_payload(account: dict) -> dict:
    """`account`: {peyBankAccountId, holderName, clabe, entity}."""
    return {
        "type": "bank.account.updated",
        "bankAccountId": account["peyBankAccountId"],
        "name": account["holderName"],
        "ownerType": "API_KEY",
        "ownerId": "fake_api_key",
        "codiStatus": "ACTIVE",
        "clabe": account["clabe"],
        "entity": account["entity"],
    }


def payment_payload(input: dict) -> dict:
    """`input`: kind, amountCentavos, numRef, concept, peyTransactionId?, peyQrId?, bankAccountId?,
    datePaidMs, externalMetadata."""
    kind = input["kind"]
    payload: dict = {"amount": input["amountCentavos"] / 100, "apiKeyId": "fake_api_key"}
    if input.get("bankAccountId"):
        payload["bankAccountId"] = input["bankAccountId"]
    if kind == "qr":
        payload["codiQrId"] = input.get("peyQrId")
    payload.update(
        {
            "concept": input["concept"],
            "datePaid": int(input["datePaidMs"] // 1000),
            "metadata": {
                "clabe": "000000000000000000",
                "bankCode": 40012,
                "accountType": 40,
                "description": input["concept"],
                "trackingKey": f"FAKE{random_digits(8)}",
                "externalMetadata": input["externalMetadata"],
            },
            "numRef": input["numRef"],
            "transactionId": input["peyTransactionId"]
            if kind == "push" and input.get("peyTransactionId")
            else fake_id(input["datePaidMs"]),
            "type": "codi.pn.payment_received" if kind == "push" else "codi.qr.payment_received",
        }
    )
    return payload
