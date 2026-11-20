import { describe, expect, it } from "vitest";
import { computeScore } from "../../convex/lib/score";
import { periodLabel } from "../../convex/lib/payments";
import { sampleCharges } from "../../convex/reports";
import { SAMPLE_REPORT } from "./sample-report";

describe("SAMPLE_REPORT", () => {
  it("matches what reports.sample() computes for 2026-11-20", () => {
    const today = SAMPLE_REPORT.generatedDate;
    const result = computeScore(sampleCharges(today), today);
    expect({
      score: SAMPLE_REPORT.score,
      tier: SAMPLE_REPORT.tier,
      monthsCounted: SAMPLE_REPORT.monthsCounted,
      onTimeMonths: SAMPLE_REPORT.onTimeMonths,
      streakMonths: SAMPLE_REPORT.streakMonths,
      totalDaysLate: SAMPLE_REPORT.totalDaysLate,
      components: SAMPLE_REPORT.components,
    }).toEqual({
      score: result.score,
      tier: result.tier,
      monthsCounted: result.monthsCounted,
      onTimeMonths: result.onTimeMonths,
      streakMonths: result.streakMonths,
      totalDaysLate: result.totalDaysLate,
      components: result.components.map(({ key, label, points, maxPoints, explanation }) => ({
        key,
        label,
        points,
        maxPoints,
        explanation,
      })),
    });
    expect(SAMPLE_REPORT.months).toEqual(result.months.map((m) => ({ ...m, periodLabel: periodLabel(m.period) })));
  });
});
