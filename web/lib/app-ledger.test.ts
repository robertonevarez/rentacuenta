import { describe, expect, it } from "vitest";
import { isOpenAttempt, leaseLine, ledgerLine, rentStatus, segmentsOf, splitCobros, upcomingLeases } from "./app-ledger";
import type { ChargeRow } from "./app-types";

const row = (over: Partial<ChargeRow>): ChargeRow => ({
  _id: "c",
  leaseId: "l",
  unitLabel: "Depto 3",
  tenantName: "Ana López",
  period: "2026-12",
  dueDate: "2026-12-05",
  amountCentavos: 1_250_000,
  status: "sent",
  badge: "Pendiente",
  latestAttempt: null,
  leaseEnded: false,
  kind: "rent",
  ...over,
});

describe("ledgerLine", () => {
  const today = "2026-12-03";
  it("says when a charge is due", () => {
    expect(ledgerLine(row({}), today, "Depto 3").text).toBe("Depto 3 · vence el 5 dic");
    expect(ledgerLine(row({ dueDate: today }), today).text).toBe("vence hoy");
    expect(ledgerLine(row({ dueDate: "2026-12-01" }), today).text).toBe("venció el 1 dic");
  });
  it("marks late charges with the days and adds the month of an earlier one", () => {
    expect(ledgerLine(row({ status: "late", period: "2026-10", dueDate: "2026-10-29" }), today, "Depto 3")).toEqual({
      text: "Depto 3 · octubre · 35 días tarde",
      late: true,
    });
  });
  it("says when it was paid, and without CoDi®", () => {
    expect(ledgerLine(row({ status: "paid", paidDate: "2026-12-02" }), today).text).toBe("pagó el 2 dic");
    expect(ledgerLine(row({ status: "paid", paidDate: "2026-12-02", paidVia: "declared" }), today).text).toBe("pagó el 2 dic · sin CoDi®");
  });
  it("names an extra by its label", () => {
    expect(ledgerLine(row({ kind: "extra", label: "Agua" }), today, "Depto 3").text).toBe("Depto 3 · Agua · vence el 5 dic");
  });
});

describe("cobros sections", () => {
  it("puts earlier months first in Por cobrar, every unpaid charge of the month after them, then Pagado", () => {
    const page = {
      overdue: [row({ _id: "old", status: "late", dueDate: "2026-11-01", period: "2026-11" })],
      rows: [
        row({ _id: "paid1", status: "paid", paidDate: "2026-12-01" }),
        row({ _id: "due1", dueDate: "2026-12-06" }),
        row({ _id: "sched", status: "scheduled", dueDate: "2026-12-01" }),
      ],
    };
    const s = splitCobros(page);
    expect(s.due.map((r) => r._id)).toEqual(["old", "sched", "due1"]);
    expect(s.paid.map((r) => r._id)).toEqual(["paid1"]);
    expect(segmentsOf(page.rows)).toEqual([true, false, false]);
  });

  it("lists as Próximas the active rentals with no rent charge this month", () => {
    const leases = [
      { _id: "l", status: "active" },
      { _id: "new", status: "active" },
      { _id: "old", status: "ended" },
    ];
    const rows = [row({ leaseId: "l" }), row({ leaseId: "new", kind: "extra" })];
    expect(upcomingLeases(leases, rows).map((l) => l._id)).toEqual(["new"]);
    expect(leaseLine({ unitLabel: "Casa", dueDay: 5, startDate: "2027-01-01" }, "2026-12-03")).toBe("Casa · empieza el 1 ene");
    expect(leaseLine({ unitLabel: "Casa", dueDay: 5, startDate: "2026-01-01" }, "2026-12-03")).toBe("Casa · día 5");
  });
});

describe("rentStatus (TenantRental.status)", () => {
  const charge = (period: string, status: "paid" | "sent" | "late", extra = {}) => ({
    _id: period, period, dueDate: `${period}-01`, amountCentavos: 980000, status, paidDate: status === "paid" ? `${period}-02` : undefined,
    latestAttempt: null, payable: status !== "paid", kind: "rent" as const, ...extra,
  });
  const rental = (charges: ReturnType<typeof charge>[], extra = {}) => ({ rentCentavos: 980000, dueDay: 1, startDate: "2026-01-01", status: "active", charges, ...extra });

  it("says when it was paid and when the next one is due", () => {
    expect(rentStatus(rental([charge("2026-12", "paid"), charge("2026-11", "paid")]), "2026-12-03")).toEqual({
      amountCentavos: 980000, text: "Pagada el 2 dic · la próxima vence el 1 ene", late: false, paid: true,
    });
  });

  it("adds up every unpaid month behind the earliest", () => {
    const s = rentStatus(rental([charge("2026-12", "sent"), charge("2026-11", "late")]), "2026-12-03");
    expect(s).toEqual({ amountCentavos: 1960000, text: "32 días tarde · 2 meses por pagar", late: true, paid: false });
  });

  it("names the first payment before any charge", () => {
    expect(rentStatus(rental([], { startDate: "2027-01-01" }), "2026-12-03").text).toBe("Tu primer pago vence el 1 ene");
  });
});

describe("isOpenAttempt", () => {
  const attempt = { _id: "payment", kind: "qr", status: "pending", expiresAt: 2000 } as const;

  it("keeps a pending request available until it expires", () => {
    expect(isOpenAttempt(attempt, 1999)).toBe(true);
    expect(isOpenAttempt(attempt, 2000)).toBe(false);
  });

  it("can resume a request still being created but never a settled request", () => {
    expect(isOpenAttempt({ ...attempt, status: "created", expiresAt: undefined }, 2000)).toBe(true);
    expect(isOpenAttempt({ ...attempt, status: "paid" }, 1000)).toBe(false);
    expect(isOpenAttempt(null, 1000)).toBe(false);
  });
});
