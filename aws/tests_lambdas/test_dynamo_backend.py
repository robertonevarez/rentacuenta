"""The DynamoDB backend behaves like the memory backend (moto)."""

import boto3
import pytest
from moto import mock_aws

from rc.db import Db, DynamoBackend
from rc.schema import GSI_COUNT


@pytest.fixture
def db():
    with mock_aws():
        res = boto3.resource("dynamodb", region_name="us-east-1")
        attrs = [{"AttributeName": "pk", "AttributeType": "S"}, {"AttributeName": "sk", "AttributeType": "S"}]
        gsis = []
        for n in range(1, GSI_COUNT + 1):
            attrs.append({"AttributeName": f"gsi{n}pk", "AttributeType": "S"})
            gsis.append({"IndexName": f"gsi{n}", "KeySchema": [{"AttributeName": f"gsi{n}pk", "KeyType": "HASH"}], "Projection": {"ProjectionType": "ALL"}})
        res.create_table(TableName="t", KeySchema=[{"AttributeName": "pk", "KeyType": "HASH"}, {"AttributeName": "sk", "KeyType": "RANGE"}],
                         AttributeDefinitions=attrs, GlobalSecondaryIndexes=gsis, BillingMode="PAY_PER_REQUEST")
        clock = [1_795_000_000_000.0]
        yield Db(DynamoBackend("t", resource=res), lambda: clock[0])


def test_roundtrip(db):
    cid = db.insert("charges", {"leaseId": "leases_01JABCDEFGHJKMNPQRSTVWXYZ0", "period": "2026-12", "amountCentavos": 1250000, "paidVia": None, "meta": {"a": 1.5}})
    doc = db.get(cid)
    assert doc["amountCentavos"] == 1250000 and isinstance(doc["amountCentavos"], int)
    assert doc["meta"] == {"a": 1.5} and "paidVia" not in doc
    db.patch(cid, {"status": "paid"})
    rows = db.query("charges").with_index("by_status_due", "paid").collect()
    assert [r["_id"] for r in rows] == [cid]
    assert db.query("charges").with_index("by_status_due", "late").collect() == []
    assert db.claim("x") and not db.claim("x")
    db.backend.put_job({"id": "J1", "name": "a:b", "args": {}, "runAt": 5.0})
    assert [j["id"] for j in db.backend.due_jobs(10)] == ["J1"]
    assert db.backend.delete_job("J1") and not db.backend.delete_job("J1")
    db.delete(cid)
    assert db.get(cid) is None
