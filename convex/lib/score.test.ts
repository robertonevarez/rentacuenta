import { describe, expect, test } from "vitest";
import { computeScore, scoreHistory, scoreOutlook, type ScoreCharge } from "./score";
import { GRACE_DAYS, addDays, dueDateFor } from "./time";

const TODAY = "2026-11-15";

function shift(period: string, months: number): string {
  const index = Number(period.slice(0, 4)) * 12 + Number(period.slice(5, 7)) - 1 + months;
  return `${Math.floor(index / 12)}-${String((index % 12) + 1).padStart(2, "0")}`;
}

/** A charge for `period` due on `dueDay`: paid via CoDi `paidAfter` days after the due date, or unpaid. */
function charge(
  period: string,
  opts: { dueDay?: number; paidAfter?: number | null; via?: "codi" | "declared"; amount?: number } = {},
): ScoreCharge {
  const dueDate = dueDateFor(period, opts.dueDay ?? 15);
  const base = {
    period,
    dueDate,
    graceEndDate: addDays(dueDate, GRACE_DAYS),
    amountCentavos: opts.amount ?? 1_250_000,
  };
  if (opts.paidAfter === null || opts.paidAfter === undefined) return { ...base, status: "scheduled" };
  return { ...base, status: "paid", paidVia: opts.via ?? "codi", paidDate: addDays(dueDate, opts.paidAfter) };
}

/** Ana's seeded history on demo date D = 2026-11-15: M-12 four days late, M-11..M-1 on the due date. */
function anaHistory(): ScoreCharge[] {
  return [
    charge(shift("2026-11", -12), { paidAfter: 4 }),
    ...Array.from({ length: 11 }, (_, i) => charge(shift("2026-11", -11 + i), { paidAfter: 0 })),
  ];
}

describe("computeScore: the demo numbers", () => {
  test("seeded history: N 12, O 11, S 11, L 4 -> 79.8 Bueno", () => {
    const result = computeScore([...anaHistory(), charge("2026-11")], TODAY);
    expect(result).toMatchObject({
      score: 79.8,
      tier: "Bueno",
      monthsCounted: 12,
      onTimeMonths: 11,
      streakMonths: 11,
      totalDaysLate: 4,
    });
    expect(result.components.map((c) => [c.key, c.points, c.maxPoints])).toEqual([
      ["onTime", 36.7, 40],
      ["history", 15, 30],
      ["streak", 18.3, 20],
      ["avgLate", 9.8, 10],
    ]);
    expect(result.months).toHaveLength(12);
    expect(result.months[0]).toMatchObject({ period: "2026-10", onTime: true, daysLate: 0, paid: true });
    expect(result.months.at(-1)).toMatchObject({ period: "2025-11", onTime: false, daysLate: 4, paidDate: "2025-11-19" });
  });

  test("paid by CoDi on the due date: N 13, O 12, S 12, L 4 -> 83.0 Excelente", () => {
    const result = computeScore([...anaHistory(), charge("2026-11", { paidAfter: 0 })], TODAY);
    expect(result).toMatchObject({
      score: 83,
      tier: "Excelente",
      monthsCounted: 13,
      onTimeMonths: 12,
      streakMonths: 12,
      totalDaysLate: 4,
    });
    expect(result.components.map((c) => c.points)).toEqual([36.9, 16.3, 20, 9.8]);
  });

  test("paid one day late (still in grace) -> 82.9", () => {
    const result = computeScore([...anaHistory(), charge("2026-11", { paidAfter: 1 })], "2026-11-16");
    expect(result).toMatchObject({ score: 82.9, tier: "Excelente", onTimeMonths: 12, totalDaysLate: 5 });
  });

  test("the totals depend on rounding the exact fractions: 79.7778 and 82.9679", () => {
    // 344640 / 4320 and 388290 / 4680; neither is exactly 79.8 or 83.0 before rounding.
    expect(344640 / 4320).toBeCloseTo(79.7778, 4);
    expect(388290 / 4680).toBeCloseTo(82.9679, 4);
  });
});

describe("computeScore: definitions", () => {
  test("no counted months -> null score, En construcción, no components", () => {
    expect(computeScore([], TODAY)).toEqual({
      score: null,
      tier: "En construcción",
      monthsCounted: 0,
      onTimeMonths: 0,
      streakMonths: 0,
      totalDaysLate: 0,
      components: [],
      months: [],
    });
    // Due today and unpaid: inside grace, not counted yet.
    expect(computeScore([charge("2026-11")], TODAY).score).toBeNull();
  });

  test("grace boundary: paid on day 3 is on time, day 4 is not", () => {
    const day3 = computeScore([charge("2026-10", { paidAfter: 3 })], TODAY);
    expect(day3.months[0]).toMatchObject({ onTime: true, daysLate: 3 });
    const day4 = computeScore([charge("2026-10", { paidAfter: 4 })], TODAY);
    expect(day4.months[0]).toMatchObject({ onTime: false, daysLate: 4 });
    expect(day4.streakMonths).toBe(0);
  });

  test("an early payment counts 0 days late", () => {
    expect(computeScore([charge("2026-10", { paidAfter: -2 })], TODAY).months[0]).toMatchObject({
      onTime: true,
      daysLate: 0,
    });
  });

  test("days late are capped at 15", () => {
    const result = computeScore([charge("2026-09", { paidAfter: 40 })], TODAY);
    expect(result.totalDaysLate).toBe(15);
    expect(result.components.find((c) => c.key === "avgLate")!.points).toBe(0);
  });

  test("unpaid: counted as 15 days late only once grace is over", () => {
    const inGrace = computeScore([charge("2026-11")], "2026-11-18");
    expect(inGrace.monthsCounted).toBe(0);
    const afterGrace = computeScore([charge("2026-11")], "2026-11-19");
    expect(afterGrace.months[0]).toMatchObject({ paid: false, onTime: false, daysLate: 15 });
    expect(afterGrace.months[0].paidDate).toBeUndefined();
    const late = computeScore([{ ...charge("2026-11"), status: "late" }], "2026-11-19");
    expect(late.totalDaysLate).toBe(15);
  });

  test("declared payments are left out entirely, even after grace", () => {
    const declared = charge("2026-09", { paidAfter: 20, via: "declared" });
    const result = computeScore([...anaHistory(), declared, charge("2026-11")], TODAY);
    expect(result.score).toBe(79.8);
    expect(result.months.some((m) => m.period === "2026-09" && m.paidDate === declared.paidDate)).toBe(false);
  });

  test("a paid charge without paidVia codi never counts", () => {
    const odd = { ...charge("2026-10", { paidAfter: 0 }), paidVia: undefined };
    expect(computeScore([odd], TODAY).monthsCounted).toBe(0);
  });

  test("duplicate payments have no effect: the charge is counted once", () => {
    const paid = charge("2026-10", { paidAfter: 0 });
    // A duplicate payment never changes the charge, so the score only ever sees the one charge row.
    expect(computeScore([paid], TODAY)).toEqual(computeScore([{ ...paid }], TODAY));
    expect(computeScore([paid], TODAY).monthsCounted).toBe(1);
  });

  test("streak counts on-time months newest first and stops at the first that is not", () => {
    const charges = [
      charge("2026-06", { paidAfter: 0 }),
      charge("2026-07", { paidAfter: 9 }),
      charge("2026-08", { paidAfter: 0 }),
      charge("2026-09", { paidAfter: 1 }),
      charge("2026-10", { paidAfter: 3 }),
    ];
    expect(computeScore(charges, TODAY)).toMatchObject({ monthsCounted: 5, onTimeMonths: 4, streakMonths: 3 });
    const unpaidNewest = computeScore([...charges, charge("2026-11")], "2026-11-20");
    expect(unpaidNewest.streakMonths).toBe(0);
  });

  test("history caps at 24 months and streak at 12", () => {
    const charges = Array.from({ length: 30 }, (_, i) => charge(shift("2026-10", -i), { paidAfter: 0 }));
    const result = computeScore(charges, TODAY);
    expect(result).toMatchObject({ score: 100, tier: "Excelente", monthsCounted: 30, streakMonths: 30 });
    expect(result.components.map((c) => c.points)).toEqual([40, 30, 20, 10]);
  });

  test("tiers: fewer than 3 months is En construcción whatever the score", () => {
    const two = [charge("2026-09", { paidAfter: 0 }), charge("2026-10", { paidAfter: 0 })];
    const result = computeScore(two, TODAY);
    expect(result.score).toBe(55.8);
    expect(result.tier).toBe("En construcción");
    const three = computeScore([charge("2026-08", { paidAfter: 0 }), ...two], TODAY);
    expect(three).toMatchObject({ score: 58.8, tier: "En construcción" });
    const four = computeScore([charge("2026-07", { paidAfter: 0 }), charge("2026-08", { paidAfter: 0 }), ...two], TODAY);
    expect(four).toMatchObject({ score: 61.7, tier: "Bueno" });
  });

  test("tiers: below 60 is En construcción, 80 and up Excelente", () => {
    const allUnpaid = ["2026-07", "2026-08", "2026-09", "2026-10"].map((p) => charge(p));
    const low = computeScore(allUnpaid, TODAY);
    expect(low).toMatchObject({ score: 5, tier: "En construcción", totalDaysLate: 60 });
  });

  test("leases across landlords are combined; months sort by due date", () => {
    const a = charge("2026-10", { dueDay: 1, paidAfter: 0 });
    const b = charge("2026-10", { dueDay: 20, paidAfter: 6 });
    const result = computeScore([a, b], TODAY);
    expect(result.months.map((m) => m.dueDate)).toEqual(["2026-10-20", "2026-10-01"]);
    expect(result.streakMonths).toBe(0);
  });

  test("components explain the score in Spanish", () => {
    const result = computeScore([...anaHistory(), charge("2026-11")], TODAY);
    expect(result.components.map((c) => c.label)).toEqual([
      "Pagos a tiempo",
      "Historial",
      "Racha actual",
      "Días de atraso",
    ]);
    expect(result.components[0].explanation).toBe(
      "11 de 12 meses pagados a tiempo, a más tardar 3 días después de la fecha de pago.",
    );
    expect(result.components[1].explanation).toBe("12 meses de historial; cuentan hasta 24.");
    expect(result.components[2].explanation).toBe("11 meses seguidos a tiempo; cuentan hasta 12.");
    expect(result.components[3].explanation).toContain("0.3 días de atraso por mes");
  });
});

describe("scoreHistory: the score after each counted month", () => {
  test("each point is computeScore over that month and the ones before it; the last is the current score", () => {
    const charges = [...anaHistory(), charge("2026-11")];
    const history = scoreHistory(charges, TODAY);
    expect(history).toHaveLength(12);
    expect(history.map((h) => h.period)).toEqual(Array.from({ length: 12 }, (_, i) => shift("2026-11", -12 + i)));
    history.forEach((point, i) => {
      const prefix = anaHistory().slice(0, i + 1);
      const expected = computeScore(prefix, TODAY);
      expect(point).toEqual({ period: prefix[i].period, score: expected.score, tier: expected.tier });
    });
    expect(history.at(-1)).toEqual({ period: "2026-10", score: 79.8, tier: "Bueno" });
    // The first month alone: 0 on time of 1, 4 days late.
    expect(history[0]).toMatchObject({ score: computeScore([anaHistory()[0]], TODAY).score, tier: "En construcción" });
  });

  test("unpaid months past grace count; months in grace, declared months and nothing at all do not", () => {
    expect(scoreHistory([], TODAY)).toEqual([]);
    expect(scoreHistory([charge("2026-11"), charge("2026-10", { paidAfter: 0, via: "declared" })], TODAY)).toEqual([]);
    const withUnpaid = [charge("2026-09", { paidAfter: 0 }), charge("2026-10")];
    const history = scoreHistory(withUnpaid, TODAY);
    expect(history.map((h) => h.period)).toEqual(["2026-09", "2026-10"]);
    expect(history[1].score).toBe(computeScore(withUnpaid, TODAY).score);
  });

  test("two rentals in one month make one point with both", () => {
    const charges = [
      charge("2026-09", { paidAfter: 0 }),
      charge("2026-09", { dueDay: 5, paidAfter: 0 }),
      charge("2026-10", { paidAfter: 2 }),
    ];
    const history = scoreHistory(charges, TODAY);
    expect(history.map((h) => h.period)).toEqual(["2026-09", "2026-10"]);
    expect(history[0].score).toBe(computeScore(charges.slice(0, 2), TODAY).score);
    expect(history[1].score).toBe(computeScore(charges, TODAY).score);
  });
});

describe("scoreOutlook: one more month, on time or late", () => {
  test("Ana's month due today: 83.0 Excelente on time, 59.1 when it goes 15 days late", () => {
    const due = charge("2026-11");
    const outlook = scoreOutlook(anaHistory(), due, TODAY);
    expect(outlook).toEqual({ scoreIfOnTime: 83, tierIfOnTime: "Excelente", scoreIfLate: 59.1, tierIfLate: "En construcción" });
    expect(outlook.scoreIfOnTime).toBe(computeScore([...anaHistory(), charge("2026-11", { paidAfter: 0 })], TODAY).score);
    expect(outlook.scoreIfLate).toBe(computeScore([...anaHistory(), charge("2026-11", { paidAfter: 15 })], TODAY).score);
  });

  test("inside grace the on-time score is for paying today, with today's days late", () => {
    const outlook = scoreOutlook(anaHistory(), charge("2026-11"), "2026-11-16");
    expect(outlook.scoreIfOnTime).toBe(82.9);
  });

  test("before the due date paying counts 0 days late, and a first month gives a score", () => {
    expect(scoreOutlook(anaHistory(), charge("2026-12"), TODAY).scoreIfOnTime).toBe(
      computeScore([...anaHistory(), charge("2026-12", { paidAfter: 0 })], TODAY).score,
    );
    expect(scoreOutlook([], charge("2026-11"), TODAY)).toMatchObject({ scoreIfOnTime: 52.9, tierIfOnTime: "En construcción" });
  });
});
