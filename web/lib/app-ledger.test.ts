import { describe, expect, it } from "vitest";
import { ledgerLine, segmentsOf, splitCobros } from "./app-ledger";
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
  it("says when it was paid, and without CoDi", () => {
    expect(ledgerLine(row({ status: "paid", paidDate: "2026-12-02" }), today).text).toBe("pagó el 2 dic");
    expect(ledgerLine(row({ status: "paid", paidDate: "2026-12-02", paidVia: "declared" }), today).text).toBe("pagó el 2 dic · sin CoDi");
  });
  it("names an extra by its label", () => {
    expect(ledgerLine(row({ kind: "extra", label: "Agua" }), today, "Depto 3").text).toBe("Depto 3 · Agua · vence el 5 dic");
  });
});

describe("cobros sections", () => {
  it("puts earlier months first in Por cobrar, then Pagado, then Próximas", () => {
    const page = {
      overdue: [row({ _id: "old", status: "late", dueDate: "2026-11-01", period: "2026-11" })],
      rows: [
        row({ _id: "paid1", status: "paid", paidDate: "2026-12-01" }),
        row({ _id: "due1", dueDate: "2026-12-06" }),
        row({ _id: "next", status: "scheduled", dueDate: "2027-01-05" }),
      ],
    };
    const s = splitCobros(page);
    expect(s.due.map((r) => r._id)).toEqual(["old", "due1"]);
    expect(s.paid.map((r) => r._id)).toEqual(["paid1"]);
    expect(s.upcoming.map((r) => r._id)).toEqual(["next"]);
    expect(segmentsOf(page.rows)).toEqual([true, false, false]);
  });
});
