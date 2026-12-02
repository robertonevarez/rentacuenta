import base64
import json

import pytest

from rc import env
from rc.lib import apns
from rc.testing import TestBackend


def test_config_needs_all_four():
    TestBackend()
    assert apns.apns_config() is None
    env.update_for_tests({"APNS_KEY_ID": " K ", "APNS_TEAM_ID": "T", "APNS_PRIVATE_KEY": "pem", "APNS_BUNDLE_ID": "b", "APNS_ENV": "production"})
    assert apns.apns_config() == {"keyId": "K", "teamId": "T", "privateKey": "pem", "bundleId": "b", "environment": "production"}
    assert apns.apns_host("production") == "api.push.apple.com"
    assert apns.apns_host("development") == "api.sandbox.push.apple.com"


def test_payload_and_tokens():
    assert json.loads(apns.apns_payload({"title": "t", "body": "b", "kind": "late", "chargeId": "c", "role": "tenant"})) == {
        "aps": {"alert": {"title": "t", "body": "b"}, "sound": "default"}, "kind": "late", "chargeId": "c", "role": "tenant"}
    assert "chargeId" not in json.loads(apns.apns_payload({"title": "t", "body": "b", "kind": "test"}))
    assert apns.is_device_token("a" * 64) and not apns.is_device_token("A" * 64) and not apns.is_device_token("a" * 63)
    assert apns.is_dead_token({"token": "x", "status": 410})
    assert apns.is_dead_token({"token": "x", "status": 400, "reason": "BadDeviceToken"})
    assert not apns.is_dead_token({"token": "x", "status": 400, "reason": "PayloadTooLarge"})


def test_jwt_claims_and_reuse():
    cfg = {"keyId": "K1", "teamId": "T1", "privateKey": "p", "bundleId": "b", "environment": "development"}
    calls = []

    def signer(pem, msg):
        calls.append(msg)
        return b"\x01" * 64

    apns._jwt_cache = None
    jwt = apns.provider_token(cfg, 1000, signer)
    head, claims, sig = jwt.split(".")
    pad = lambda s: s + "=" * (-len(s) % 4)
    assert json.loads(base64.urlsafe_b64decode(pad(head))) == {"alg": "ES256", "kid": "K1"}
    assert json.loads(base64.urlsafe_b64decode(pad(claims))) == {"iss": "T1", "iat": 1000}
    assert apns.provider_token(cfg, 1000 + 49 * 60, signer) == jwt and len(calls) == 1
    assert apns.provider_token(cfg, 1000 + 51 * 60, signer) != jwt and len(calls) == 2
    apns._jwt_cache = None


def test_real_es256_signature_verifies():
    pytest.importorskip("cryptography")
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.hazmat.primitives.asymmetric.utils import encode_dss_signature

    key = ec.generate_private_key(ec.SECP256R1())
    pem = key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()).decode()
    sig = apns.sign_es256(pem.replace("\n", "\\n"), b"hello")
    assert len(sig) == 64
    key.public_key().verify(encode_dss_signature(int.from_bytes(sig[:32], "big"), int.from_bytes(sig[32:], "big")), b"hello", ec.ECDSA(hashes.SHA256()))


class FakeCtx:
    """Stands in for rc.runtime.Ctx: records the bookkeeping calls deliver_notification makes."""

    def __init__(self, data):
        self.data, self.recorded = data, []

    def run_query(self, name, args):
        assert name == "push:loadDelivery" and args["environment"] == "development"
        return self.data

    def run_mutation(self, name, args):
        assert name == "push:recordDelivery"
        self.recorded.append(args)


PAYLOAD = {"title": "t", "body": "b", "kind": "late"}


def deliver(data, sender):
    ctx = FakeCtx(data)
    TestBackend()
    return apns.deliver_notification(ctx, "n1", sender, "development"), ctx.recorded


def test_deliver_paths():
    out, rec = deliver(None, None)
    assert out == "missing" and rec == []
    out, rec = deliver({"stale": "charge_paid", "tokens": ["a"], "payload": PAYLOAD}, None)
    assert out == "skipped" and rec[0]["status"] == "skipped" and rec[0]["detail"] == "charge_paid" and rec[0]["deadTokens"] == []
    out, rec = deliver({"tokens": [], "payload": PAYLOAD}, None)
    assert out == "skipped" and rec[0]["detail"] == "no_tokens" and rec[0]["tokenCount"] == 0
    out, rec = deliver({"tokens": ["a", "b"], "payload": PAYLOAD}, None)
    assert out == "fake" and rec[0]["tokenCount"] == 2


def test_deliver_with_sender():
    seen = []

    def sender(tokens, payload):
        seen.append((tokens, json.loads(payload)["kind"]))
        return [{"token": "a", "status": 200}, {"token": "b", "status": 410}, {"token": "c", "status": 400, "reason": "BadDeviceToken"}]

    out, rec = deliver({"tokens": ["a", "b", "c"], "payload": PAYLOAD}, sender)
    assert out == "sent" and seen == [(["a", "b", "c"], "late")]
    assert rec[0]["sentCount"] == 1 and rec[0]["tokenCount"] == 3 and rec[0]["deadTokens"] == ["b", "c"]
    assert rec[0]["detail"] == "410, 400 BadDeviceToken"

    out, rec = deliver({"tokens": ["a"], "payload": PAYLOAD}, lambda t, p: [{"token": "a", "status": 403, "reason": "ExpiredProviderToken"}])
    assert out == "failed" and rec[0]["status"] == "failed" and rec[0]["sentCount"] == 0

    def boom(tokens, payload):
        raise RuntimeError("down")

    out, rec = deliver({"tokens": ["a"], "payload": PAYLOAD}, boom)
    assert out == "failed" and rec[0]["detail"] == "down" and rec[0]["sentCount"] == 0
