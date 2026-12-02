"""convex/lib/names.ts"""

from __future__ import annotations


def first_name(name: str | None) -> str:
    """"Ana López" -> "Ana": the web pages show first names only."""
    parts = (name or "").split()
    return parts[0] if parts else ""
