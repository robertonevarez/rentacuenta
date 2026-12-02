"""A small Convex-like document database on DynamoDB (single table), with an in-memory twin for tests.

Ported code uses it the way Convex code uses `ctx.db`:

    doc = ctx.db.get(charge_id)                      # dict or None
    new_id = ctx.db.insert("charges", {...})
    ctx.db.patch(doc_id, {"status": "paid", "note": None})   # None removes the field (Convex undefined)
    ctx.db.replace(doc_id, {...})
    ctx.db.delete(doc_id)
    rows = ctx.db.query("charges").with_index("by_lease_period", lease_id, "2026-12").collect()
    row = ctx.db.query("payment_attempts").with_index("by_charge", charge_id).order("desc").first()
    rows = ctx.db.query("charges").with_index("by_status_due", "late", lte="2026-12-01").take(50)
    rows = ctx.db.query("users").collect()           # full table, by _creationTime
    ctx.db.normalize_id("charges", some_string)      # the id if it belongs to that table, else None
    ctx.db.claim("payment:" + tx_id)                 # True once per key (conditional put), for idempotency

Documents carry `_id` (str) and `_creationTime` (float ms) like Convex. Ids look like
"<table>_<ULID>" and are opaque to clients. Numbers come back as int when integral, else float.

Ordering follows Convex: by the index fields in order, then `_creationTime`. Only the first index
field is resolved by DynamoDB (via the GSI); further equality/range conditions are applied here.
That is fine at hackathon scale and keeps the storage layout trivial.
"""

from __future__ import annotations

import copy
import os
import threading
from decimal import Decimal
from typing import Any, Callable, Iterable

from . import ids
from .schema import TABLES, gsi_slot

_MISSING = object()


# ---------------------------------------------------------------- value encoding / ordering

def _encode_key_value(value: Any) -> str:
    """Encodes an index's first field value into the GSI partition key string."""
    if value is None or value is _MISSING:
        return "u:"
    if isinstance(value, bool):
        return "b:" + ("1" if value else "0")
    if isinstance(value, (int, float, Decimal)):
        v = float(value)
        return "n:" + (repr(int(v)) if v.is_integer() else repr(v))
    return "s:" + str(value)


def _sort_rank(value: Any) -> tuple:
    # Convex order: undefined < null < numbers < booleans < strings
    if value is _MISSING:
        return (0, 0)
    if value is None:
        return (1, 0)
    if isinstance(value, bool):
        return (3, int(value))
    if isinstance(value, (int, float, Decimal)):
        return (2, float(value))
    return (4, str(value))


def _to_dynamo(value: Any) -> Any:
    if isinstance(value, bool) or value is None or isinstance(value, str):
        return value
    if isinstance(value, float):
        return Decimal(repr(value))
    if isinstance(value, int):
        return Decimal(value)
    if isinstance(value, dict):
        return {k: _to_dynamo(v) for k, v in value.items() if v is not None}
    if isinstance(value, (list, tuple)):
        return [_to_dynamo(v) for v in value]
    return value


def _from_dynamo(value: Any) -> Any:
    if isinstance(value, Decimal):
        return int(value) if value == value.to_integral_value() else float(value)
    if isinstance(value, dict):
        return {k: _from_dynamo(v) for k, v in value.items()}
    if isinstance(value, list):
        return [_from_dynamo(v) for v in value]
    return value


def _strip_none(doc: dict) -> dict:
    return {k: v for k, v in doc.items() if v is not None}


# ---------------------------------------------------------------- backends

class MemoryBackend:
    """Dict-backed storage for tests and local runs."""

    def __init__(self) -> None:
        self.tables: dict[str, dict[str, dict]] = {t: {} for t in TABLES}
        self.locks: set[str] = set()
        self.jobs: dict[str, dict] = {}
        self._lock = threading.Lock()

    def get(self, table: str, doc_id: str) -> dict | None:
        doc = self.tables[table].get(doc_id)
        return copy.deepcopy(doc) if doc is not None else None

    def put(self, table: str, doc: dict) -> None:
        self.tables[table][doc["_id"]] = copy.deepcopy(doc)

    def delete(self, table: str, doc_id: str) -> None:
        self.tables[table].pop(doc_id, None)

    def scan_table(self, table: str) -> list[dict]:
        return [copy.deepcopy(d) for d in self.tables[table].values()]

    def by_first_field(self, table: str, index: str, value: Any) -> list[dict]:
        field = TABLES[table][index][0]
        key = _encode_key_value(value)
        return [
            copy.deepcopy(d)
            for d in self.tables[table].values()
            if _encode_key_value(d.get(field, _MISSING)) == key
        ]

    def claim(self, key: str) -> bool:
        with self._lock:
            if key in self.locks:
                return False
            self.locks.add(key)
            return True

    # scheduled jobs
    def put_job(self, job: dict) -> None:
        self.jobs[job["id"]] = copy.deepcopy(job)

    def due_jobs(self, now_ms: float) -> list[dict]:
        return sorted(
            (copy.deepcopy(j) for j in self.jobs.values() if j["runAt"] <= now_ms),
            key=lambda j: (j["runAt"], j["id"]),
        )

    def all_jobs(self) -> list[dict]:
        return sorted((copy.deepcopy(j) for j in self.jobs.values()), key=lambda j: (j["runAt"], j["id"]))

    def delete_job(self, job_id: str) -> bool:
        return self.jobs.pop(job_id, None) is not None


class DynamoBackend:
    """Single-table DynamoDB storage. Table name from TABLE_NAME."""

    def __init__(self, table_name: str | None = None, resource: Any = None) -> None:
        import boto3  # available in the Lambda runtime
        from boto3.dynamodb.conditions import Key

        self._Key = Key
        self.table = (resource or boto3.resource("dynamodb")).Table(table_name or os.environ["TABLE_NAME"])

    @staticmethod
    def _gsi_attrs(table: str, doc: dict) -> dict:
        attrs = {}
        for index, fields in TABLES[table].items():
            slot = gsi_slot(table, index)
            attrs[f"gsi{slot}pk"] = f"{table}#{index}#{_encode_key_value(doc.get(fields[0], _MISSING))}"
        return attrs

    def _item(self, table: str, doc: dict) -> dict:
        item = _to_dynamo(_strip_none(doc))
        item.update({"pk": f"T#{table}", "sk": doc["_id"]})
        item.update(self._gsi_attrs(table, doc))
        return item

    @staticmethod
    def _doc(item: dict) -> dict:
        return {
            k: _from_dynamo(v)
            for k, v in item.items()
            if k not in ("pk", "sk", "ttl") and not (k.startswith("gsi") and k.endswith("pk"))
        }

    def _query_all(self, **kwargs) -> list[dict]:
        items: list[dict] = []
        while True:
            resp = self.table.query(**kwargs)
            items.extend(resp.get("Items", []))
            if "LastEvaluatedKey" not in resp:
                return items
            kwargs["ExclusiveStartKey"] = resp["LastEvaluatedKey"]

    def get(self, table: str, doc_id: str) -> dict | None:
        resp = self.table.get_item(Key={"pk": f"T#{table}", "sk": doc_id}, ConsistentRead=True)
        item = resp.get("Item")
        return self._doc(item) if item else None

    def put(self, table: str, doc: dict) -> None:
        self.table.put_item(Item=self._item(table, doc))

    def delete(self, table: str, doc_id: str) -> None:
        self.table.delete_item(Key={"pk": f"T#{table}", "sk": doc_id})

    def scan_table(self, table: str) -> list[dict]:
        items = self._query_all(KeyConditionExpression=self._Key("pk").eq(f"T#{table}"), ConsistentRead=True)
        return [self._doc(i) for i in items]

    def by_first_field(self, table: str, index: str, value: Any) -> list[dict]:
        slot = gsi_slot(table, index)
        key = f"{table}#{index}#{_encode_key_value(value)}"
        items = self._query_all(IndexName=f"gsi{slot}", KeyConditionExpression=self._Key(f"gsi{slot}pk").eq(key))
        # GSIs are eventually consistent; re-read by primary key so callers see fresh data.
        docs = []
        for item in items:
            fresh = self.get(table, item["sk"])
            if fresh is not None and _encode_key_value(fresh.get(TABLES[table][index][0], _MISSING)) == _encode_key_value(value):
                docs.append(fresh)
        return docs

    def claim(self, key: str) -> bool:
        from botocore.exceptions import ClientError

        try:
            self.table.put_item(
                Item={"pk": "LOCK", "sk": key},
                ConditionExpression="attribute_not_exists(pk)",
            )
            return True
        except ClientError as e:
            if e.response["Error"]["Code"] == "ConditionalCheckFailedException":
                return False
            raise

    def put_job(self, job: dict) -> None:
        item = _to_dynamo(dict(job))
        item.update({"pk": "JOB", "sk": f"{int(job['runAt']):015d}#{job['id']}"})
        self.table.put_item(Item=item)

    def due_jobs(self, now_ms: float) -> list[dict]:
        items = self._query_all(
            KeyConditionExpression=self._Key("pk").eq("JOB") & self._Key("sk").lte(f"{int(now_ms):015d}#~"),
            ConsistentRead=True,
        )
        return [{k: _from_dynamo(v) for k, v in i.items() if k not in ("pk", "sk")} for i in items]

    def all_jobs(self) -> list[dict]:
        items = self._query_all(KeyConditionExpression=self._Key("pk").eq("JOB"), ConsistentRead=True)
        return [{k: _from_dynamo(v) for k, v in i.items() if k not in ("pk", "sk")} for i in items]

    def delete_job(self, job_id: str) -> bool:
        from botocore.exceptions import ClientError

        for job in self.all_jobs():
            if job["id"] == job_id:
                try:
                    self.table.delete_item(
                        Key={"pk": "JOB", "sk": f"{int(job['runAt']):015d}#{job_id}"},
                        ConditionExpression="attribute_exists(pk)",
                    )
                    return True
                except ClientError as e:
                    if e.response["Error"]["Code"] == "ConditionalCheckFailedException":
                        return False
                    raise
        return False


# ---------------------------------------------------------------- query builder

class Query:
    def __init__(self, db: "Db", table: str) -> None:
        if table not in TABLES:
            raise ValueError(f"unknown table {table}")
        self._db = db
        self._table = table
        self._index: str | None = None
        self._eq: tuple = ()
        self._range: dict[str, Any] = {}
        self._desc = False
        self._filters: list[Callable[[dict], bool]] = []

    def with_index(self, index: str, *eq_values: Any, gt=_MISSING, gte=_MISSING, lt=_MISSING, lte=_MISSING) -> "Query":
        """Equality on a prefix of the index fields (in order), plus an optional range on the next one.

        Pass `None` as an eq value to match documents where the field is absent/undefined."""
        fields = TABLES[self._table][index]
        if len(eq_values) > len(fields):
            raise ValueError(f"too many values for index {self._table}.{index}")
        self._index = index
        self._eq = tuple(_MISSING if v is None else v for v in eq_values)
        self._range = {k: v for k, v in (("gt", gt), ("gte", gte), ("lt", lt), ("lte", lte)) if v is not _MISSING}
        if self._range and len(eq_values) >= len(fields):
            raise ValueError("range needs a field after the equality prefix")
        return self

    def filter(self, predicate: Callable[[dict], bool]) -> "Query":
        self._filters.append(predicate)
        return self

    def order(self, direction: str) -> "Query":
        if direction not in ("asc", "desc"):
            raise ValueError(direction)
        self._desc = direction == "desc"
        return self

    def _run(self) -> list[dict]:
        backend = self._db.backend
        if self._index is None:
            docs = backend.scan_table(self._table)
            fields: list[str] = []
        else:
            fields = TABLES[self._table][self._index]
            if self._eq:
                docs = backend.by_first_field(self._table, self._index, self._eq[0])
            else:
                docs = backend.scan_table(self._table)
            for i, value in enumerate(self._eq):
                f = fields[i]
                docs = [d for d in docs if _sort_rank(d.get(f, _MISSING)) == _sort_rank(value)]
            if self._range:
                f = fields[len(self._eq)]

                def ok(d: dict) -> bool:
                    v = _sort_rank(d.get(f, _MISSING))
                    r = self._range
                    return (
                        ("gt" not in r or v > _sort_rank(r["gt"]))
                        and ("gte" not in r or v >= _sort_rank(r["gte"]))
                        and ("lt" not in r or v < _sort_rank(r["lt"]))
                        and ("lte" not in r or v <= _sort_rank(r["lte"]))
                    )

                docs = [d for d in docs if ok(d)]
        for pred in self._filters:
            docs = [d for d in docs if pred(d)]
        docs.sort(
            key=lambda d: tuple(_sort_rank(d.get(f, _MISSING)) for f in fields) + (d.get("_creationTime", 0), d["_id"]),
            reverse=self._desc,
        )
        return docs

    def collect(self) -> list[dict]:
        return self._run()

    def take(self, n: int) -> list[dict]:
        return self._run()[:n]

    def first(self) -> dict | None:
        docs = self._run()
        return docs[0] if docs else None

    def unique(self) -> dict | None:
        docs = self._run()
        if len(docs) > 1:
            raise RuntimeError(f"unique() found {len(docs)} documents in {self._table}")
        return docs[0] if docs else None

    def __iter__(self) -> Iterable[dict]:
        return iter(self._run())


# ---------------------------------------------------------------- Db facade

class Db:
    def __init__(self, backend: Any, clock: Callable[[], float]) -> None:
        self.backend = backend
        self._clock = clock

    @staticmethod
    def table_of(doc_id: str) -> str | None:
        if not isinstance(doc_id, str) or "_" not in doc_id:
            return None
        table, suffix = doc_id.rsplit("_", 1)
        return table if table in TABLES and ids.is_ulid(suffix) else None

    def normalize_id(self, table: str, value: Any) -> str | None:
        return value if self.table_of(value) == table else None

    def get(self, doc_id: str | None) -> dict | None:
        if doc_id is None:
            return None
        table = self.table_of(doc_id)
        if table is None:
            return None
        return self.backend.get(table, doc_id)

    def insert(self, table: str, doc: dict) -> str:
        if table not in TABLES:
            raise ValueError(f"unknown table {table}")
        now = self._clock()
        doc_id = f"{table}_{ids.ulid(now)}"
        stored = _strip_none(dict(doc))
        stored["_id"] = doc_id
        stored["_creationTime"] = float(now)
        self.backend.put(table, stored)
        return doc_id

    def patch(self, doc_id: str, fields: dict) -> None:
        table = self.table_of(doc_id)
        current = self.backend.get(table, doc_id) if table else None
        if current is None:
            raise RuntimeError(f"patch: document {doc_id} not found")
        for k, v in fields.items():
            if k in ("_id", "_creationTime"):
                continue
            if v is None:
                current.pop(k, None)
            else:
                current[k] = v
        self.backend.put(table, current)

    def replace(self, doc_id: str, doc: dict) -> None:
        table = self.table_of(doc_id)
        current = self.backend.get(table, doc_id) if table else None
        if current is None:
            raise RuntimeError(f"replace: document {doc_id} not found")
        stored = _strip_none({k: v for k, v in doc.items() if k not in ("_id", "_creationTime")})
        stored["_id"] = doc_id
        stored["_creationTime"] = current["_creationTime"]
        self.backend.put(table, stored)

    def delete(self, doc_id: str) -> None:
        table = self.table_of(doc_id)
        if table:
            self.backend.delete(table, doc_id)

    def query(self, table: str) -> Query:
        return Query(self, table)

    def claim(self, key: str) -> bool:
        """Atomically claims `key`; True only the first time. Use for exactly-once effects."""
        return self.backend.claim(key)
