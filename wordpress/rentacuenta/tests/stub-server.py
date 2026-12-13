#!/usr/bin/env python3
"""A tiny stand-in for the RentaCuenta RPC endpoint (POST /rpc), for smoke-testing the plugin.

    python3 tests/stub-server.py 8080

It speaks the wire protocol of aws/PORTING.md with canned data and a little state (a pending attempt
turns paid after devtools:simulatePayment). Every request is appended to /tmp/rentacuenta-stub.log.
Code for sign-in is 123456; the phone 5500000000 is a new user. Session token: sess-1.
"""
import json
import sys
import time
from http.server import BaseHTTPRequestHandler, HTTPServer

SESSION = "sess-1"
state = {"attempts": {}, "n": 0, "leases": [], "accounts": [], "paid": set()}
CHARGE_A = "01CHARGEAAAAAAAAAAAAAAAAAA"
CHARGE_B = "01CHARGEBBBBBBBBBBBBBBBBBB"


def charge(cid, name, unit, status, amount, due):
    paid = cid in state["paid"]
    return {
        "_id": cid, "kind": "rent", "leaseId": "01LEASEAAAAAAAAAAAAAAAAAAA", "unitLabel": unit,
        "tenantName": name, "period": "2026-12", "dueDate": due, "amountCentavos": amount,
        "status": "paid" if paid else status, "paidVia": "codi" if paid else None,
        "leaseEnded": False,
    }


def ok(value):
    return 200, {"status": "success", "value": value}


def err(code):
    return 200, {"status": "error", "errorMessage": code, "errorData": code}


def attempt_view(aid, tenant_token=False):
    a = state["attempts"].get(aid)
    if not a:
        return None
    paid = a["charge"] in state["paid"]
    view = {
        "_id": aid, "kind": a["kind"], "status": "paid" if paid else "pending",
        "qrString": a["qr"] if a["kind"] == "qr" else None,
        "expiresAt": a["expires"], "amountCentavos": 1250000, "chargeId": a["charge"],
        "chargeStatus": "paid" if paid else "sent",
    }
    if not tenant_token:
        view.update({"tenantName": "Luis Pérez", "unitLabel": "Depto 3", "chargeKind": "rent", "chargePeriod": "2026-12"})
    return view


REPORT = {
    "status": "ok", "tenantName": "Ana López", "score": 83.04, "tier": "Excelente", "monthsCounted": 13,
    "onTimeMonths": 12, "streakMonths": 12, "totalDaysLate": 4,
    "components": [
        {"key": "onTime", "label": "Pagos a tiempo", "points": 36.9, "maxPoints": 40, "explanation": "12 de 13 meses <b>a tiempo</b>."},
        {"key": "history", "label": "Antigüedad", "points": 30, "maxPoints": 30, "explanation": "13 meses de historia."},
    ],
    "months": [{"period": "2026-12", "periodLabel": "Diciembre 2026", "dueDate": "2026-12-01", "paidDate": "2026-12-01", "paid": True, "onTime": True, "daysLate": 0, "amountCentavos": 1250000}],
    "verifiedNote": "Verificado con CoDi®", "generatedAt": 0, "generatedDate": "2026-12-02",
}


def handle(path, args):
    needs_session = {
        "auth:me", "auth:logOut", "charges:listForLandlord", "payments:cobrarAhora", "attempts:get",
        "devtools:simulatePayment", "leases:list", "leases:create", "units:list", "units:create",
        "tenants:list", "tenants:create", "bankAccounts:listMine", "bankAccounts:register", "tenantLinks:getForLease",
    }
    if path in needs_session and args.get("sessionToken") != SESSION:
        return err("NO_AUTORIZADO")
    if path == "auth:requestCode":
        return ok({"isNewUser": args["phone"] == "5500000000", "resendAfterMs": 60000})
    if path == "auth:verifyCode":
        if args["code"] != "123456":
            return ok({"ok": False, "reason": "CODIGO_INCORRECTO", "attemptsLeft": 4})
        if args["phone"] == "5500000000":
            return ok({"ok": True, "status": "needsName", "signupToken": "signup-1"})
        return ok({"ok": True, "status": "signedIn", "sessionToken": SESSION, "user": {"_id": "u1", "phone": args["phone"], "name": "Roberto"}})
    if path == "auth:completeSignUp":
        return ok({"sessionToken": SESSION, "user": {"_id": "u2", "phone": "5500000000", "name": args["name"]}})
    if path == "auth:me":
        return ok({"user": {"_id": "u1", "phone": "5512345678", "name": "Roberto"}, "isLandlord": True, "isTenant": False,
                   "pendingInvites": [], "sentInvitesTotal": 0, "sentInvitesPending": 0, "fakePey": True, "today": "2026-12-02"})
    if path == "auth:logOut":
        return ok(None)
    if path == "charges:listForLandlord":
        rows = [charge(CHARGE_A, "Luis Pérez", "Depto 3", "sent", 1250000, "2026-12-05"),
                charge(CHARGE_B, "María <b>Gómez</b>", "Casa", "late", 900000, "2026-12-01")]
        return ok({"today": "2026-12-02", "period": args.get("period", "2026-12"), "rows": rows, "overdue": [], "hasHistory": False})
    if path == "payments:cobrarAhora":
        state["n"] += 1
        aid = "01ATTEMPT%017d" % state["n"]
        state["attempts"][aid] = {"charge": args["chargeId"], "kind": args["kind"], "qr": "00020101021226580014mx.com.codi" + "x" * 80, "expires": int(time.time() * 1000) + 600000}
        return ok({"attemptId": aid})
    if path == "attempts:get":
        v = attempt_view(args["attemptId"])
        return ok(v) if v else err("NO_ENCONTRADO")
    if path == "devtools:simulatePayment":
        a = state["attempts"].get(args["attemptId"])
        if not a:
            return err("NO_ENCONTRADO")
        state["paid"].add(a["charge"])
        return ok(None)
    if path == "units:list":
        return ok([{"_id": "01UNITAAAAAAAAAAAAAAAAAAAA", "label": "Depto 3", "activeLeaseId": "01LEASEAAAAAAAAAAAAAAAAAAA"},
                   {"_id": "01UNITBBBBBBBBBBBBBBBBBBBB", "label": "Casa", "activeLeaseId": None}])
    if path == "tenants:list":
        return ok([{"_id": "01TENANTAAAAAAAAAAAAAAAAAA", "name": "Luis Pérez", "phone": "5587654321", "hasAccount": False, "activeLeaseIds": []}])
    if path == "units:create":
        return ok("01UNITNEWNEWNEWNEWNEWNEWNE")
    if path == "tenants:create":
        return ok("01TENANTNEWNEWNEWNEWNEWNEW")
    if path == "bankAccounts:listMine":
        return ok([{"_id": "01ACCTAAAAAAAAAAAAAAAAAAAA", "alias": "Mi cuenta", "holderName": "Roberto R", "entity": "PERSON",
                    "clabe": "012180015826225713", "status": "ACTIVE", "activeLeaseCount": 1, "isPeyTestAccount": True, "mode": "fake"}] + state["accounts"])
    if path == "bankAccounts:register":
        state["accounts"].append({"_id": "01ACCTBBBBBBBBBBBBBBBBBBBB", "alias": args["alias"], "holderName": args["holderName"], "entity": args["entity"],
                                  "clabe": args["clabe"], "status": "PENDING", "activeLeaseCount": 0, "isPeyTestAccount": False, "mode": "fake"})
        return ok("01ACCTBBBBBBBBBBBBBBBBBBBB")
    if path == "leases:list":
        return ok([{"_id": "01LEASEAAAAAAAAAAAAAAAAAAA", "unitId": "01UNITAAAAAAAAAAAAAAAAAAAA", "unitLabel": "Depto 3", "tenantId": "t1",
                    "tenantName": "Luis Pérez", "tenantPhone": "5587654321", "bankAccountId": "01ACCTAAAAAAAAAAAAAAAAAAAA", "bankAccountAlias": "Mi cuenta",
                    "bankAccountStatus": "ACTIVE", "rentCentavos": 1250000, "dueDay": 5, "startDate": "2026-12-02", "status": "active", "createdFrom": "landlord"}] + state["leases"])
    if path == "leases:create":
        state["leases"].append({"_id": "01LEASENEWNEWNEWNEWNEWNEWN", "unitId": args["unitId"], "unitLabel": "Nueva", "tenantId": args["tenantId"],
                                "tenantName": "Nuevo", "tenantPhone": "5500000001", "bankAccountId": args["bankAccountId"], "bankAccountAlias": "Mi cuenta",
                                "bankAccountStatus": "ACTIVE", "rentCentavos": args["rentCentavos"], "dueDay": args["dueDay"], "startDate": args["startDate"],
                                "status": "active", "createdFrom": "landlord", "_args": args})
        return ok("01LEASENEWNEWNEWNEWNEWNEWN")
    if path == "tenantLinks:getForLease":
        return ok({"token": "tok12345", "url": "https://rentacuenta.com/t/tok12345", "createdAt": 0})
    if path == "tenantPage:get":
        if args["token"] != "tok12345":
            return ok({"status": "unavailable"})
        paid = CHARGE_A in state["paid"]
        return ok({"status": "ok", "tenantFirstName": "Luis", "unitLabel": "Depto 3", "landlordFirstName": "Roberto", "leaseStatus": "active",
                   "rentCentavos": 1250000, "dueDay": 5, "unpaidCount": 0 if paid else 1,
                   "currentCharge": {"_id": CHARGE_A, "period": "2026-12", "periodLabel": "Diciembre 2026", "amountCentavos": 1250000, "dueDate": "2026-12-05",
                                     "status": "paid" if paid else "sent", "paidVia": "codi" if paid else None, "payable": not paid, "badge": "Pendiente", "latestAttempt": None},
                   "extras": [], "history": [{"_id": "h1", "kind": "rent", "period": "2026-11", "periodLabel": "Noviembre 2026", "dueDate": "2026-11-05",
                                              "amountCentavos": 1250000, "status": "paid", "paidVia": "codi", "badge": "Pagado"}]})
    if path in ("tenantPage:pagarPush", "tenantPage:pagarQr"):
        if args["token"] != "tok12345":
            return err("NO_ENCONTRADO")
        state["n"] += 1
        aid = "01ATTEMPT%017d" % state["n"]
        kind = "qr" if path.endswith("Qr") else "push"
        state["attempts"][aid] = {"charge": args["chargeId"], "kind": kind, "qr": "00020101021226580014mx.com.codi" + "y" * 80, "expires": int(time.time() * 1000) + 600000}
        return ok({"attemptId": aid})
    if path == "tenantPage:attempt":
        return ok(attempt_view(args["attemptId"], True))
    if path == "reports:byToken":
        return ok(REPORT) if args["token"] == "rep12345" else ok({"status": "unavailable"})
    if path == "reports:sample":
        return ok(REPORT)
    return 404, {"status": "error", "errorMessage": "Could not find public function for '%s'" % path}


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
        if self.path != "/rpc":
            code, out = 404, {"status": "error", "errorMessage": "not found"}
        else:
            code, out = handle(body.get("path"), body.get("args", {}))
        with open("/tmp/rentacuenta-stub.log", "a") as log:
            log.write(json.dumps({"path": body.get("path"), "args": body.get("args"), "http": code}) + "\n")
        data = json.dumps(out).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *a):
        pass


if __name__ == "__main__":
    HTTPServer(("127.0.0.1", int(sys.argv[1]) if len(sys.argv) > 1 else 8080), Handler).serve_forever()
