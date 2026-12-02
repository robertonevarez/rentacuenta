import { describe, expect, it } from "vitest";
import { SAMPLE_REPORT } from "./sample-report";

// The static copy is only the landing card and the offline fallback of /r/ejemplo. Its numbers must
// agree with each other the way the backend's score does (aws/lambdas/rc/lib/score.py, whose own
// tests pin the algorithm); this catches a hand edit that breaks them.
describe("SAMPLE_REPORT", () => {
  it("is Ana at 83.0 Excelente over 13 months, 12 of them on time", () => {
    expect(SAMPLE_REPORT).toMatchObject({ tenantName: "Ana López", score: 83, tier: "Excelente", monthsCounted: 13 });
    expect(SAMPLE_REPORT.months).toHaveLength(13);
    expect(SAMPLE_REPORT.months.filter((m) => m.onTime)).toHaveLength(SAMPLE_REPORT.onTimeMonths);
    expect(SAMPLE_REPORT.months.reduce((sum, m) => sum + m.daysLate, 0)).toBe(SAMPLE_REPORT.totalDaysLate);
    expect(SAMPLE_REPORT.months.every((m) => m.paid && m.paidDate)).toBe(true);
  });

  it("scores the components to the headline score, out of 100", () => {
    const points = SAMPLE_REPORT.components.reduce((sum, c) => sum + c.points, 0);
    const max = SAMPLE_REPORT.components.reduce((sum, c) => sum + c.maxPoints, 0);
    expect(max).toBe(100);
    expect(Math.round(points)).toBe(SAMPLE_REPORT.score);
  });

  it("lists months newest first, each due on the 1st", () => {
    const periods = SAMPLE_REPORT.months.map((m) => m.period);
    expect(periods).toEqual([...periods].sort().reverse());
    expect(SAMPLE_REPORT.months.every((m) => m.dueDate === `${m.period}-01`)).toBe(true);
  });
});
