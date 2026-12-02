import base64

from rc.lib.pey.signature import sign_webhook, signed_webhook_headers, verify_webhook

SECRET = "whsec_" + base64.b64encode(b"test-webhook-secret-0123456789").decode()
NOW = 1_800_000_000_000
BODY = '{"type":"x","n":1}'
TS = NOW // 1000


def hdrs(sig, ts=TS, wid="msg_1"):
    return {"id": wid, "timestamp": str(ts), "signature": sig}


def test_known_vector_standard_webhooks():
    # HMAC-SHA256 over "id.timestamp.body" keyed with the base64-decoded secret, "v1," + base64.
    import hashlib, hmac
    mac = hmac.new(b"test-webhook-secret-0123456789", f"msg_1.{TS}.{BODY}".encode(), hashlib.sha256).digest()
    assert sign_webhook(SECRET, "msg_1", TS, BODY) == "v1," + base64.b64encode(mac).decode()


def test_verify_accepts_among_multiple_signatures():
    sig = sign_webhook(SECRET, "msg_1", TS, BODY)
    assert verify_webhook(SECRET, hdrs(f"v1,bogus {sig}"), BODY, NOW) == "ok"


def test_rejections():
    sig = sign_webhook(SECRET, "msg_1", TS, BODY)
    assert verify_webhook(SECRET, {"id": None, "timestamp": None, "signature": None}, BODY, NOW) == "missing_headers"
    assert verify_webhook(SECRET, hdrs(sig), BODY.replace("x", "y"), NOW) == "bad_signature"
    other = "whsec_" + base64.b64encode(b"another-secret-another-secret-12").decode()
    assert verify_webhook(other, hdrs(sig), BODY, NOW) == "bad_signature"
    assert verify_webhook(SECRET, hdrs(sig), BODY, NOW + 301_000) == "stale"
    assert verify_webhook(SECRET, hdrs(sig), BODY, NOW - 301_000) == "stale"
    assert verify_webhook(SECRET, hdrs(sig, ts="abc"), BODY, NOW) == "stale"


def test_signed_headers_round_trip():
    h = signed_webhook_headers(SECRET, "msg_9", BODY, NOW)
    got = {"id": h["webhook-id"], "timestamp": h["webhook-timestamp"], "signature": h["webhook-signature"]}
    assert verify_webhook(SECRET, got, BODY, NOW) == "ok"
