"""Port of convex/jobs.test.ts."""

import datetime as dt

from helpers import charge_for_lease, landlord_with_lease
from pay_helpers import all_rows, make_backend, patch, row, run_now, utc_ms
from rc.handlers.worker import CRONS

NOW = utc_ms(2026, 11, 17, 18)


def at(iso: str) -> int:
    return int(dt.datetime.fromisoformat(iso.replace("Z", "+00:00")).timestamp() * 1000)


def charges_for(t, lease_id):
    return t.run(lambda ctx: ctx.db.query("charges").with_index("by_lease_period", lease_id).collect())


def test_crons_documented_schedule():
    assert sorted(CRONS) == [
        "bankAccounts:failStuckRegistering",
        "bankAccounts:pollPending",
        "jobs:dueTomorrowReminders",
        "jobs:midnight",
        "jobs:morningPushes",
    ]
    assert CRONS["jobs:midnight"] == "cron(1 6 * * ? *)"
    assert CRONS["jobs:morningPushes"] == "cron(7 14 * * ? *)"
    assert CRONS["jobs:dueTomorrowReminders"] == "cron(0 15 * * ? *)"
    assert CRONS["bankAccounts:pollPending"] == "cron(17 0/3 * * ? *)"
    assert CRONS["bankAccounts:failStuckRegistering"] == "cron(0/10 * * * ? *)"


class TestMidnight:
    def test_sets_today_and_creates_each_months_charge_once(self):
        t = make_backend(NOW)
        a = landlord_with_lease(t, due_day=5)
        t.clock.set(at("2026-12-01T06:01:00Z"))
        first = t.mutation("jobs:midnight", {})
        assert first["today"] == "2026-12-01" and first["chargesCreated"] == 1
        assert t.mutation("jobs:midnight", {})["chargesCreated"] == 0
        charges = charges_for(t, a["leaseId"])
        assert [[c["period"], c["numRef"]] for c in charges] == [["2026-11", "1"], ["2026-12", "2"]]
        assert t.query("appState:today", {"sessionToken": a["landlord"]["token"]}) == "2026-12-01"

    def test_marks_late_only_after_grace_once(self):
        t = make_backend(NOW)
        a = landlord_with_lease(t, due_day=10)
        t.clock.set(at("2026-11-17T06:01:00Z"))
        t.mutation("jobs:midnight", {})
        assert charge_for_lease(t, a["leaseId"])["status"] == "late"

        b = landlord_with_lease(t, due_day=14)
        assert t.mutation("jobs:midnight", {})["markedLate"] == 0
        assert charge_for_lease(t, b["leaseId"])["status"] == "scheduled"
        t.clock.set(at("2026-11-18T06:01:00Z"))
        assert t.mutation("jobs:midnight", {})["markedLate"] == 1
        assert t.mutation("jobs:midnight", {})["markedLate"] == 0
        late = [c for c in all_rows(t, "charges") if c["status"] == "late"]
        assert len(late) == 2

    def test_not_late_while_bank_account_cannot_receive(self):
        t = make_backend(NOW)
        a = landlord_with_lease(t, due_day=10)
        patch(t, a["bankAccountId"], {"status": "ERROR"})
        assert t.mutation("jobs:midnight", {})["markedLate"] == 0
        assert charge_for_lease(t, a["leaseId"])["status"] == "scheduled"
        patch(t, a["bankAccountId"], {"status": "ACTIVE"})
        assert t.mutation("jobs:midnight", {})["markedLate"] == 1

    def test_expires_stale_attempts_idempotently(self):
        t = make_backend(NOW)
        a = landlord_with_lease(t, due_day=25)
        charge = charge_for_lease(t, a["leaseId"])
        now = t.clock.ms

        def go(ctx):
            ctx.db.patch(charge["_id"], {"status": "sent"})
            common = {
                "chargeId": charge["_id"],
                "initiatedBy": "landlord",
                "amountCentavos": 1,
                "numRef": charge["numRef"],
                "expirationSeconds": 600,
                "mode": "fake",
            }
            pending = ctx.db.insert("payment_attempts", {**common, "kind": "qr", "status": "pending", "expiresAt": now + 600_000, "createdAt": now})
            stuck = ctx.db.insert("payment_attempts", {**common, "kind": "push", "status": "created", "createdAt": now})
            return pending, stuck

        pending_id, stuck_id = t.run(go)
        assert t.mutation("jobs:expireAttempt", {"attemptId": pending_id}) is False
        t.clock.set(now + 601_000)
        assert t.mutation("jobs:midnight", {})["attemptsExpired"] == 2
        assert t.mutation("jobs:midnight", {})["attemptsExpired"] == 0
        assert t.mutation("jobs:expireAttempt", {"attemptId": pending_id}) is False
        assert [row(t, pending_id)["status"], row(t, stuck_id)["status"], row(t, charge["_id"])["status"]] == ["expired"] * 3

    def test_expires_pending_invites_and_skips_ended_leases(self):
        t = make_backend(NOW)
        a = landlord_with_lease(t)
        t.mutation("leases:end", {"sessionToken": a["landlord"]["token"], "leaseId": a["leaseId"], "endDate": "2026-11-30"})
        t.run(
            lambda ctx: ctx.db.insert(
                "invites",
                {
                    "fromUserId": a["landlord"]["userId"],
                    "landlordPhone": "5500000000",
                    "unitLabel": "Casa",
                    "rentCentavos": 1,
                    "dueDay": 1,
                    "startDate": "2026-11-01",
                    "token": "tok",
                    "status": "pending",
                    "createdAt": t.clock.ms,
                    "expiresAt": t.clock.ms + 14 * 86_400_000,
                },
            )
        )
        t.clock.set(at("2026-12-02T06:01:00Z"))
        result = t.mutation("jobs:midnight", {})
        assert result["chargesCreated"] == 0 and result["invitesExpired"] == 1
        assert t.mutation("jobs:midnight", {})["invitesExpired"] == 0


class TestMorningPushes:
    def test_once_per_charge_and_kind_however_often_it_runs(self):
        t = make_backend(NOW)
        due = landlord_with_lease(t, due_day=17, rent_centavos=1_250_000)
        reminder = landlord_with_lease(t, due_day=14)
        landlord_with_lease(t, due_day=20)
        first = t.mutation("jobs:morningPushes", {})
        for k, val in {"today": "2026-11-17", "dueCandidates": 1, "reminderCandidates": 1, "sent": 2, "refused": 0}.items():
            assert first[k] == val, k
        second = t.mutation("jobs:morningPushes", {})
        assert second["dueCandidates"] == 0 and second["reminderCandidates"] == 0 and second["sent"] == 0

        run_now(t)
        assert t.mutation("jobs:morningPushes", {})["sent"] == 0

        attempts = all_rows(t, "payment_attempts")
        due_charge = charge_for_lease(t, due["leaseId"])
        reminder_charge = charge_for_lease(t, reminder["leaseId"])
        got = sorted([a["chargeId"], a["kind"], a["initiatedBy"], a["status"], a["phone"]] for a in attempts)
        want = sorted(
            [
                [due_charge["_id"], "push", "cron_due", "pending", due["tenantPhone"]],
                [reminder_charge["_id"], "push", "cron_reminder", "pending", reminder["tenantPhone"]],
            ]
        )
        assert got == want
        assert due_charge.get("autoDuePushAt") is not None
        assert reminder_charge.get("autoReminderPushAt") is not None
        assert due_charge["status"] == "sent"

    def test_guard_refusal_recorded_once_unpayable_and_open_pushes_skipped(self):
        t = make_backend(NOW)
        live = landlord_with_lease(t, due_day=17)
        patch(t, live["bankAccountId"], {"mode": "live"})
        inactive = landlord_with_lease(t, due_day=17)
        patch(t, inactive["bankAccountId"], {"status": "ERROR"})
        ended = landlord_with_lease(t, due_day=17)
        patch(t, ended["leaseId"], {"status": "ended"})
        asked = landlord_with_lease(t, due_day=17)
        t.mutation(
            "payments:cobrarAhora",
            {"sessionToken": asked["landlord"]["token"], "chargeId": charge_for_lease(t, asked["leaseId"])["_id"], "kind": "push"},
        )

        result = t.mutation("jobs:morningPushes", {})
        assert result["dueCandidates"] == 4 and result["sent"] == 0 and result["refused"] == 1 and result["skipped"] == 3
        again = t.mutation("jobs:morningPushes", {})
        assert again["dueCandidates"] == 2 and again["refused"] == 0 and again["sent"] == 0
        attempts = all_rows(t, "payment_attempts")
        assert sorted([a["initiatedBy"], a["status"], a.get("failureCode")] for a in attempts if True) == sorted(
            [["cron_due", "failed", "GUARD_PHONE_NOT_ALLOWED"], ["landlord", "created", None]]
        )

    def test_overlapping_run_cannot_send_twice(self):
        """No transactions: the claim stops a second run that read the same candidates."""
        t = make_backend(NOW)
        a = landlord_with_lease(t, due_day=17)
        charge = charge_for_lease(t, a["leaseId"])
        assert t.run(lambda ctx: ctx.db.claim(f"morning:cron_due:{charge['_id']}"))
        result = t.mutation("jobs:morningPushes", {})
        assert result["dueCandidates"] == 1 and result["sent"] == 0 and result["skipped"] == 1
        assert all_rows(t, "payment_attempts") == []
