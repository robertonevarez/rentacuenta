"""The demo cast: who `demo.seed` creates, and how the static-mode account picker
(`auth.demoAccounts`) names them (convex/lib/demoCast.ts)."""

from __future__ import annotations

DEMO_LANDLORD = {"name": "Carlos Ramírez", "phone": "5511110001"}

DEMO_TENANTS = {
    "ana": {"name": "Ana López", "phone": "5522220002", "unitLabel": "Depto 3", "rentCentavos": 1_250_000, "title": "Inquilina"},
    "luis": {"name": "Luis Hernández", "phone": "5533330003", "unitLabel": "Depto 1", "rentCentavos": 980_000, "title": "Inquilino"},
    "maria": {"name": "María Fernández", "phone": "5533330004", "unitLabel": "Depto 2", "rentCentavos": 1_100_000, "title": "Inquilina"},
    "jorge": {"name": "Jorge Ruiz", "phone": "5533330005", "unitLabel": "Casa Coyoacán", "rentCentavos": 1_500_000, "title": "Inquilino"},
    "sofia": {"name": "Sofía Torres", "phone": "5533330006", "unitLabel": "Local 2", "rentCentavos": 850_000, "title": "Inquilina"},
}

DEMO_PHONES = [DEMO_LANDLORD["phone"], *(t["phone"] for t in DEMO_TENANTS.values())]


def demo_role_title(name: str, role: str) -> str:
    """The role word for a seeded account ("arrendador" | "inquilino"), in the person's grammatical
    gender when they are in the cast (the database has no gender, so the name is the key)."""
    if role == "arrendador":
        return "Arrendador"
    for t in DEMO_TENANTS.values():
        if t["name"] == name:
            return t["title"]
    return "Inquilino"
