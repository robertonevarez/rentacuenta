"""Argument validators mirroring Convex `v.*`.

    from rc import v
    @query("receipts:get", args={"sessionToken": v.string(), "chargeId": v.id("charges")})

A failed validation raises ArgumentError (a server error, like Convex's ArgumentValidationError,
not an app error code). Unknown extra args are rejected, as in Convex.
"""

from __future__ import annotations

from typing import Any


class ArgumentError(Exception):
    pass


class Validator:
    optional = False

    def check(self, value: Any, path: str) -> Any:  # returns the (possibly normalized) value
        raise NotImplementedError


class _String(Validator):
    def check(self, value, path):
        if not isinstance(value, str):
            raise ArgumentError(f"{path} must be a string")
        return value


class _Number(Validator):
    def check(self, value, path):
        if isinstance(value, bool) or not isinstance(value, (int, float)):
            raise ArgumentError(f"{path} must be a number")
        return value


class _Boolean(Validator):
    def check(self, value, path):
        if not isinstance(value, bool):
            raise ArgumentError(f"{path} must be a boolean")
        return value


class _Null(Validator):
    def check(self, value, path):
        if value is not None:
            raise ArgumentError(f"{path} must be null")
        return value


class _Any(Validator):
    def check(self, value, path):
        return value


class _Id(Validator):
    def __init__(self, table: str) -> None:
        self.table = table

    def check(self, value, path):
        from .db import Db

        if Db.table_of(value) != self.table:
            raise ArgumentError(f"{path} must be an id of table {self.table}")
        return value


class _Literal(Validator):
    def __init__(self, literal: Any) -> None:
        self.literal = literal

    def check(self, value, path):
        if value != self.literal or type(value) is not type(self.literal):
            raise ArgumentError(f"{path} must be {self.literal!r}")
        return value


class _Union(Validator):
    def __init__(self, *options: Validator) -> None:
        self.options = options

    def check(self, value, path):
        for opt in self.options:
            try:
                return opt.check(value, path)
            except ArgumentError:
                continue
        raise ArgumentError(f"{path} does not match any allowed type")


class _Optional(Validator):
    optional = True

    def __init__(self, inner: Validator) -> None:
        self.inner = inner

    def check(self, value, path):
        if value is None:
            return None
        return self.inner.check(value, path)


class _Array(Validator):
    def __init__(self, item: Validator) -> None:
        self.item = item

    def check(self, value, path):
        if not isinstance(value, list):
            raise ArgumentError(f"{path} must be an array")
        return [self.item.check(x, f"{path}[{i}]") for i, x in enumerate(value)]


class _Object(Validator):
    def __init__(self, fields: dict[str, Validator]) -> None:
        self.fields = fields

    def check(self, value, path):
        if not isinstance(value, dict):
            raise ArgumentError(f"{path} must be an object")
        return check_args(self.fields, value, path)


def string() -> Validator: return _String()
def number() -> Validator: return _Number()
def boolean() -> Validator: return _Boolean()
def null() -> Validator: return _Null()
def any_() -> Validator: return _Any()
def id(table: str) -> Validator: return _Id(table)  # noqa: A001 - mirrors v.id
def literal(value: Any) -> Validator: return _Literal(value)
def union(*options: Validator) -> Validator: return _Union(*options)
def optional(inner: Validator) -> Validator: return _Optional(inner)
def array(item: Validator) -> Validator: return _Array(item)
def object(fields: dict[str, Validator]) -> Validator: return _Object(fields)  # noqa: A001


def check_args(spec: dict[str, Validator] | None, args: dict, path: str = "args") -> dict:
    if spec is None:
        return dict(args)
    if not isinstance(args, dict):
        raise ArgumentError(f"{path} must be an object")
    extra = set(args) - set(spec)
    if extra:
        raise ArgumentError(f"{path} has unexpected fields: {sorted(extra)}")
    out = {}
    for name, validator in spec.items():
        if name not in args or args[name] is None:
            if not validator.optional:
                raise ArgumentError(f"{path}.{name} is required")
            continue
        out[name] = validator.check(args[name], f"{path}.{name}")
    return out
