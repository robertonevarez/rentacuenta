import { describe, expect, it } from "vitest";
import { axisIndexes, chartDomain, chartPoints, chartSummary } from "./score-chart";

const point = (period: string, score: number) => ({ period, score, tier: "Bueno" });

describe("score chart (ScoreInsights.chartPoints, ScoreChartScale)", () => {
  it("starts at the third counted month and needs two points", () => {
    const history = [point("2026-01", 8.6), point("2026-02", 30.1), point("2026-03", 42.9), point("2026-04", 51.3)];
    expect(chartPoints(history).map((p) => p.period)).toEqual(["2026-03", "2026-04"]);
    expect(chartPoints(history.slice(0, 2))).toEqual([]);
    expect(chartPoints(undefined)).toEqual([]);
  });

  it("fits the y range with a quarter of the range (at least 2) inside 0-100", () => {
    expect(chartDomain([42.9, 79.8])).toEqual([33, 90]);
    expect(chartDomain([80, 80])).toEqual([78, 82]);
    expect(chartDomain([1, 99])).toEqual([0, 100]);
  });

  it("labels about four months", () => {
    expect(axisIndexes(3)).toEqual([0, 1, 2]);
    expect(axisIndexes(9)).toEqual([0, 3, 6]);
    expect(axisIndexes(12)).toEqual([0, 3, 6, 9]);
  });

  it("says how the score moved", () => {
    expect(chartSummary([point("2026-01", 42.9), point("2026-10", 79.8)])).toBe(
      "Tu puntaje subió de 42.9 en enero 2026 a 79.8 en octubre 2026. El más alto fue 79.8.",
    );
  });
});
