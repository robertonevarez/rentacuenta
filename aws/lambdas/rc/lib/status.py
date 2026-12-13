"""convex/lib/status.ts"""

from __future__ import annotations


def badge_for(charge: dict) -> str:
    """"Pagado" | "Pagado · sin CoDi®" | "Pendiente" | "Atrasado"."""
    status = charge.get("status")
    if status == "paid":
        return "Pagado · sin CoDi®" if charge.get("paidVia") == "declared" else "Pagado"
    if status == "late":
        return "Atrasado"
    return "Pendiente"
