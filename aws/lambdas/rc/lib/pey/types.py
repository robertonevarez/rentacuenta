"""Pey client interface (convex/pey/types.ts).

Results are dicts: success is {"ok": True, **fields}; failure is a PeyError
{"ok": False, "httpStatus": int, "type": str, "message": str, "requestId"?: str}.
Inputs are dicts with the Pey API's camelCase keys (RegisterBankAccountInput:
alias, name, clabe, entity; CreatePushInput: amount, phoneNumber, concept, expiration, numRef,
bankAccountId, metadata; CreateQrInput: the same without phoneNumber)."""

from __future__ import annotations

CODI_STATUSES = ("PENDING", "PROCESSING", "ACTIVE", "ERROR")


def pey_error(http_status: int, type_: str, message: str, request_id: str | None = None) -> dict:
    err = {"ok": False, "httpStatus": http_status, "type": type_, "message": message}
    if request_id is not None:
        err["requestId"] = request_id
    return err


class PeyClient:
    """Same interface for the live, fake and not-configured clients."""

    mode: str = "fake"

    def register_bank_account(self, input: dict) -> dict:
        """-> {"ok": True, "id", "codiStatus"} or PeyError."""
        raise NotImplementedError

    def get_bank_account(self, id: str) -> dict:
        """-> {"ok": True, "id", "codiStatus", "errorMessage"?} or PeyError."""
        raise NotImplementedError

    def create_push(self, input: dict) -> dict:
        """-> {"ok": True, "transactionId", "codiId"} or PeyError."""
        raise NotImplementedError

    def create_qr(self, input: dict) -> dict:
        """-> {"ok": True, "id", "qrString"} or PeyError."""
        raise NotImplementedError
