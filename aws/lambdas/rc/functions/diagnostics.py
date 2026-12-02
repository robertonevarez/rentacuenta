"""convex/diagnostics.ts: runtime checks for crypto."""

from __future__ import annotations

from rc.lib.crypto import pbkdf2, random_bytes, to_hex
from rc.runtime import internal_action, internal_mutation

PIN_ITERATIONS = 100_000


@internal_mutation("diagnostics:cryptoCheck", args={})
def crypto_check(ctx, args):
    """Day-1 runtime check: PBKDF2 and secure random inside a mutation."""
    salt = random_bytes(16)
    derived = pbkdf2("pepper-check-123456", salt, PIN_ITERATIONS)
    return {"saltHex": to_hex(salt), "derivedBytes": len(derived), "iterations": PIN_ITERATIONS}


@internal_action("diagnostics:cryptoTiming", args={})
def crypto_timing(ctx, args):
    started = ctx.now()
    first = ctx.run_mutation("diagnostics:cryptoCheck", {})
    second = ctx.run_mutation("diagnostics:cryptoCheck", {})
    return {
        "elapsedMsForTwoMutations": ctx.now() - started,
        "derivedBytes": first["derivedBytes"],
        "saltsDiffer": first["saltHex"] != second["saltHex"],
    }
