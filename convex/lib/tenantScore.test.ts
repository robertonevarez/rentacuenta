import { describe, expect, test } from "vitest";
import type { ScoreCharge } from "./score";
import { nextChargeFor } from "./tenantScore";
import { GRACE_DAYS, addDays, dueDateFor } from "./time";

const TODAY = "2026-11-21";

type Lease = Parameters<typeof nextChargeFor>[0][number]["lease"];

function lease(opts: Partial<Lease> = {}): Lease {
  return { status: "active", startDate: "2026-01-01", dueDay: 21, rentCentavos: 1_250_000, ...opts };
}

function charge(period: string, dueDay: number, paidAfter: number | null = null): ScoreCharge {
  const dueDate = dueDateFor(period, dueDay);
  const base = { period, dueDate, graceEndDate: addDays(dueDate, GRACE_DAYS), amountCentavos: 1_250_000 };
  return paidAfter === null
    ? { ...base, status: "scheduled" }
    : { ...base, status: "paid", paidVia: "codi", paidDate: addDays(dueDate, paidAfter) };
}

describe("nextChargeFor: the month to pay next", () => {
  test("an unpaid month still inside its grace days", () => {
    const due = charge("2026-11", 21);
    const next = nextChargeFor([{ lease: lease(), charges: [charge("2026-10", 21, 0), due] }], TODAY);
    expect(next).toEqual({ charge: due, replaces: due });
    // Still the same month on the last day of grace, not the day after.
    expect(nextChargeFor([{ lease: lease(), charges: [due] }], "2026-11-24")?.replaces).toBe(due);
    expect(nextChargeFor([{ lease: lease(), charges: [due] }], "2026-11-25")?.charge.period).toBe("2026-12");
  });

  test("with this month paid, the lease's next month, which has no charge yet", () => {
    const next = nextChargeFor([{ lease: lease(), charges: [charge("2026-11", 21, 0)] }], TODAY);
    expect(next).toEqual({
      charge: { period: "2026-12", dueDate: "2026-12-21", graceEndDate: "2026-12-24", amountCentavos: 1_250_000, status: "scheduled" },
      replaces: null,
    });
  });

  test("a lease that starts later: its first month", () => {
    const next = nextChargeFor([{ lease: lease({ startDate: "2026-12-01", dueDay: 5 }), charges: [] }], TODAY);
    expect(next?.charge).toMatchObject({ period: "2026-12", dueDate: "2026-12-05" });
    const sameMonth = nextChargeFor([{ lease: lease({ startDate: TODAY, dueDay: 28 }), charges: [] }], TODAY);
    expect(sameMonth?.charge.dueDate).toBe("2026-11-28");
  });

  test("ended leases: only a payable month inside grace; never a month after the end", () => {
    const due = charge("2026-11", 20);
    const ended = lease({ status: "ended", endDate: "2026-11-30", dueDay: 20 });
    expect(nextChargeFor([{ lease: ended, charges: [due] }], TODAY)?.replaces).toBe(due);
    expect(nextChargeFor([{ lease: ended, charges: [charge("2026-11", 20, 0)] }], TODAY)).toBeNull();
    const endedBefore = lease({ status: "ended", endDate: "2026-11-10", dueDay: 20 });
    expect(nextChargeFor([{ lease: endedBefore, charges: [due] }], TODAY)).toBeNull();
    const ending = lease({ endDate: "2026-12-10" });
    expect(nextChargeFor([{ lease: ending, charges: [charge("2026-11", 21, 0)] }], TODAY)).toBeNull();
  });

  test("several rentals: the soonest due", () => {
    const soon = charge("2026-11", 23);
    const later = charge("2026-11", 30);
    const next = nextChargeFor(
      [
        { lease: lease({ dueDay: 30 }), charges: [later] },
        { lease: lease({ dueDay: 23 }), charges: [soon] },
        { lease: lease({ dueDay: 1 }), charges: [charge("2026-11", 1, 0)] },
      ],
      TODAY,
    );
    expect(next?.replaces).toBe(soon);
  });

  test("no rentals, or nothing coming: null", () => {
    expect(nextChargeFor([], TODAY)).toBeNull();
    expect(nextChargeFor([{ lease: lease({ status: "ended", endDate: "2026-10-31" }), charges: [] }], TODAY)).toBeNull();
  });
});
