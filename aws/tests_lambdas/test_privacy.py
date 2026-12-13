"""Port of convex/privacy.test.ts (docs/architecture.md section 6, "Privacy rules")."""

import ast
import json
import re
from pathlib import Path

from helpers import setup, sign_in, sign_up
from rc.lib.demo_cast import DEMO_LANDLORD, DEMO_PHONES, DEMO_TENANTS
from rc.testing import expect_app_error

D = "2026-11-15"
NOW = "2026-11-15T18:00:00Z"
DEMO_BANK_ACCOUNT = {"alias": "Cuenta de rentas", "holderName": "Carlos Ramírez", "clabe": "012180001234567899"}

ROOT = Path(__file__).resolve().parents[1] / "lambdas"
PURE_SCORE_MODULES = {"rc.lib.score", "rc.lib.tenant_score"}
# Calendar helpers that rc.lib.time re-exports from the score modules; they carry no score.
DATE_HELPERS = {"add_days", "days_between", "GRACE_DAYS", "add_months", "due_date_for", "period_of"}
# The Python score layer: the pure modules, plus rc.functions.score (the database half of lib/tenantScore.ts).
SCORE_MODULES = PURE_SCORE_MODULES | {"rc.functions.score"}
LANDLORD_AND_WEB_T_MODULES = [
    "charges", "leases", "tenants", "units", "bankAccounts", "tenantLinks", "declared", "payments",
    "attempts", "receipts", "invites", "auth", "tenantPage",
]


def module_file(name: str) -> Path | None:
    path = ROOT.joinpath(*name.split("."))
    if path.with_suffix(".py").exists():
        return path.with_suffix(".py")
    if (path / "__init__.py").exists():
        return path / "__init__.py"
    return None


def imports_of(name: str) -> list[tuple[str, set[str]]]:
    """(module, imported names) for every `import`/`from` of rc.* modules in `name`."""
    file = module_file(name)
    tree = ast.parse(file.read_text(encoding="utf-8"))
    package = name if file.name == "__init__.py" else name.rsplit(".", 1)[0]
    out = []
    for node in ast.walk(tree):
        if isinstance(node, ast.ImportFrom):
            base = node.module or ""
            if node.level:
                parts = package.split(".")
                parts = parts[: len(parts) - (node.level - 1)]
                base = ".".join(parts + ([node.module] if node.module else []))
            names = {a.name for a in node.names}
            out.append((base, names))
        elif isinstance(node, ast.Import):
            out.extend((a.name, set()) for a in node.names)
    return [(m, n) for m, n in out if m.startswith("rc")]


def reached(entry: str) -> set[str]:
    """Every rc module `entry` loads, directly or through others."""
    seen: set[str] = set()
    stack = [entry]
    while stack:
        mod = stack.pop()
        if module_file(mod) is None:
            continue
        for base, names in imports_of(mod):
            targets = [base] + [f"{base}.{n}" for n in names]
            for target in targets:
                if module_file(target) is not None and target not in seen:
                    seen.add(target)
                    stack.append(target)
    return seen


def real_score_imports(entry: str) -> set[str]:
    """Score modules `entry` imports for more than the calendar helpers (rc.lib.time re-exports those)."""
    hits = set()
    for base, names in imports_of(entry):
        if base in SCORE_MODULES and not names <= DATE_HELPERS:
            hits.add(base)
        for n in names:
            if f"{base}.{n}" in SCORE_MODULES:
                hits.add(f"{base}.{n}")
    return hits


def all_modules() -> list[str]:
    out = []
    for sub in ("functions", "lib"):
        for f in sorted((ROOT / "rc" / sub).glob("*.py")):
            if f.stem != "__init__":
                out.append(f"rc.{sub}.{f.stem}")
    return out


def seeded(t):
    t.mutation("demo:seed", {"demoDate": D})
    return {"carlos": sign_in(t, DEMO_LANDLORD["phone"]), "ana": sign_in(t, DEMO_TENANTS["ana"]["phone"])}


def ana_share_token(t):
    return t.query("demo:links", {})["shareToken"]


class TestScoreStaysOutOfLandlordAndTCode:
    def test_no_landlord_query_and_no_t_query_reaches_the_score_modules_except_for_date_helpers(self):
        for name in LANDLORD_AND_WEB_T_MODULES:
            module = f"rc.functions.{name}"
            assert module_file(module) is not None, module
            deps = reached(module)
            for m in ("rc.functions.score", "rc.functions.reports", "rc.functions.shareLinks"):
                assert m not in deps, f"{module} -> {m}"
            direct = real_score_imports(module)
            assert not direct, f"{module} -> {direct}"
            for dep in deps - PURE_SCORE_MODULES:
                assert not real_score_imports(dep), f"{module} -> {dep} -> score"

    def test_only_score_reports_share_links_and_the_lib_layer_import_the_score_modules_directly(self):
        importers = sorted(m for m in all_modules() if real_score_imports(m))
        assert importers == ["rc.functions.reports", "rc.functions.score", "rc.functions.shareLinks", "rc.lib.tenant_score"]

    def test_landlord_projections_carry_no_score_field(self):
        t = setup(now_iso=NOW)
        s = seeded(t)
        tok = {"sessionToken": s["carlos"]}
        cobros = t.query("charges:listForLandlord", tok)
        leases = t.query("leases:list", tok)
        outputs = [
            cobros,
            leases,
            t.query("tenants:list", tok),
            t.query("charges:listForLease", {**tok, "leaseId": leases[0]["_id"]}),
            t.query("charges:getForLandlord", {**tok, "chargeId": cobros["rows"][0]["_id"]}),
            t.query("auth:me", tok),
        ]
        for output in outputs:
            assert not re.search(r"score|tier|puntaje|Excelente|Bueno", json.dumps(output), re.I)


class TestTenantWebPage:
    def test_never_returns_the_score_phones_the_clabe_the_address_or_the_landlords_full_name(self):
        t = setup(now_iso=NOW)
        seeded(t)
        tenant_token = t.query("demo:links", {})["tenantToken"]
        page = t.query("tenantPage:get", {"token": tenant_token})
        assert page["status"] == "ok"
        text = json.dumps(page, ensure_ascii=False)
        assert not re.search(r"score|tier|puntaje|Excelente|Bueno|onTime|monthsCounted", text, re.I)
        for phone in DEMO_PHONES:
            assert phone not in text
        assert DEMO_BANK_ACCOUNT["clabe"] not in text
        assert DEMO_BANK_ACCOUNT["alias"] not in text
        assert "Ramírez" not in text
        assert "Colima" not in text
        assert not re.search(r"seeded|numRef|trackingKey|MBAN|seed_", text)


class TestLenderReport:
    def test_only_the_allowed_projection(self):
        t = setup(now_iso=NOW)
        s = seeded(t)
        # Carlos declares Ana's current month as paid in cash: it must not show up or move the score.
        cobros = t.query("charges:listForLandlord", {"sessionToken": s["carlos"]})
        ana_row = next(r for r in cobros["rows"] if r["tenantName"] == DEMO_TENANTS["ana"]["name"])
        t.mutation("declared:declare", {"sessionToken": s["carlos"], "chargeId": ana_row["_id"], "paidDate": D, "method": "efectivo"})

        report = t.query("reports:byToken", {"token": ana_share_token(t)})
        assert report["status"] == "ok"
        assert sorted(report) == sorted(
            ["components", "generatedAt", "generatedDate", "months", "monthsCounted", "onTimeMonths", "score",
             "status", "streakMonths", "tenantName", "tier", "totalDaysLate", "verifiedNote"]
        )
        assert sorted(report["months"][0]) == sorted(
            ["amountCentavos", "daysLate", "dueDate", "onTime", "paid", "paidDate", "period", "periodLabel"]
        )
        assert report["tenantName"] == "Ana López" and report["score"] == 79.8
        assert report["tier"] == "Bueno" and report["monthsCounted"] == 12
        assert not any(m["period"] == "2026-11" for m in report["months"])

        text = json.dumps(report, ensure_ascii=False)
        for phone in DEMO_PHONES:
            assert phone not in text
        assert "Carlos" not in text
        assert "Ramírez" not in text
        assert DEMO_BANK_ACCOUNT["clabe"] not in text
        assert DEMO_BANK_ACCOUNT["alias"] not in text
        assert not re.search(r"clabe|bank|banco|BBVA", text, re.I)
        assert "Colima" not in text
        assert "Depto 3" not in text
        assert not re.search(r"declared|efectivo|sin CoDi®", text, re.I)
        assert not re.search(r"seeded|demo", text, re.I)
        assert not re.search(r"_id|paymentId|numRef|trackingKey|MBAN|seed_|fake_", text)

    def test_unknown_revoked_and_expired_tokens_are_indistinguishable(self):
        t = setup(now_iso=NOW)
        s = seeded(t)
        created = t.mutation("shareLinks:create", {"sessionToken": s["ana"], "consent": True})
        revoked = t.mutation("shareLinks:create", {"sessionToken": s["ana"], "consent": True})
        t.mutation("shareLinks:revoke", {"sessionToken": s["ana"], "shareLinkId": revoked["shareLinkId"]})
        t.clock.set(created["expiresAt"])
        fresh = t.mutation("shareLinks:create", {"sessionToken": s["ana"], "consent": True})

        answers = []
        for token in ["AAAAAAAAAAAAAAAAAAAAAA", revoked["token"], created["token"], ""]:
            answers.append(t.query("reports:byToken", {"token": token}))
            assert t.mutation("reports:recordView", {"token": token}) is None
        for answer in answers:
            assert answer == {"status": "unavailable"}
        views = t.run(lambda ctx: [l["viewCount"] for l in ctx.db.query("share_links").collect()])
        assert all(v == 0 for v in views)
        assert t.query("reports:byToken", {"token": fresh["token"]})["status"] == "ok"


class TestAuthorizationAcrossPeople:
    def test_another_landlord_or_tenant_gets_no_encontrado(self):
        t = setup(now_iso=NOW)
        s = seeded(t)
        stranger = sign_up(t)
        cobros = t.query("charges:listForLandlord", {"sessionToken": s["carlos"]})
        charge_id = cobros["rows"][0]["_id"]
        lease_id = cobros["rows"][0]["leaseId"]
        expect_app_error(
            lambda: t.mutation("declared:declare", {"sessionToken": stranger["token"], "chargeId": charge_id, "paidDate": D, "method": "otro"}),
            "NO_ENCONTRADO",
        )
        expect_app_error(lambda: t.query("charges:getForLandlord", {"sessionToken": s["ana"], "chargeId": charge_id}), "NO_ENCONTRADO")
        expect_app_error(lambda: t.query("tenantLinks:getForLease", {"sessionToken": s["ana"], "leaseId": lease_id}), "NO_ENCONTRADO")
        [link] = t.query("shareLinks:listMine", {"sessionToken": s["ana"]})
        expect_app_error(
            lambda: t.mutation("shareLinks:revoke", {"sessionToken": s["carlos"], "shareLinkId": link["_id"]}), "NO_ENCONTRADO"
        )
        assert t.query("shareLinks:listMine", {"sessionToken": s["carlos"]}) == []
        assert t.query("score:mine", {"sessionToken": s["carlos"]})["score"] is None
