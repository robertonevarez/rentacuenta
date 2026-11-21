import { describe, expect, it } from "vitest";
import {
  dueDateFor,
  formatCountdown,
  formatDateTime,
  formatLongDate,
  formatMoney,
  formatPoints,
  formatShortDate,
  formatShortPeriod,
  mexicoDate,
  nextPeriod,
  plural,
} from "./format";

describe("format", () => {
  it("shows pesos without centavos unless there are some", () => {
    expect(formatMoney(1_250_000)).toBe("$12,500");
    expect(formatMoney(1_250_050)).toBe("$12,500.50");
    expect(formatMoney(125_000)).toBe("$1,250");
    expect(formatMoney(1)).toBe("$0.01");
    expect(formatMoney(0)).toBe("$0");
  });

  it("writes dates in Spanish without converting time zones", () => {
    expect(formatShortDate("2026-12-05")).toBe("5 dic");
    expect(formatLongDate("2026-11-01")).toBe("1 de noviembre de 2026");
  });

  it("shows instants in Mexico City time", () => {
    // 2026-11-20T17:42:00Z is 11:42 in Mexico City (UTC-6, no daylight saving time).
    expect(formatDateTime(Date.UTC(2026, 10, 20, 17, 42))).toBe("20 nov, 11:42");
    expect(formatDateTime(Date.UTC(2026, 10, 21, 3, 5))).toBe("20 nov, 21:05");
  });

  it("counts down in minutes and seconds", () => {
    expect(formatCountdown(582_000)).toBe("9:42");
    expect(formatCountdown(500)).toBe("0:01");
    expect(formatCountdown(-1)).toBe("0:00");
  });

  it("always shows one decimal on scores and points", () => {
    expect(formatPoints(83)).toBe("83.0");
    expect(formatPoints(36.9)).toBe("36.9");
  });

  it("takes today's date in Mexico City, not UTC", () => {
    expect(mexicoDate(Date.UTC(2026, 10, 21, 5, 59))).toBe("2026-11-20");
    expect(mexicoDate(Date.UTC(2026, 10, 21, 6, 0))).toBe("2026-11-21");
    expect(mexicoDate(Date.UTC(2027, 0, 1, 3, 0))).toBe("2026-12-31");
  });

  it("moves through periods and clamps the pay day like the backend", () => {
    expect(nextPeriod("2026-11")).toBe("2026-12");
    expect(nextPeriod("2026-12")).toBe("2027-01");
    expect(dueDateFor("2026-12", 21)).toBe("2026-12-21");
    expect(dueDateFor("2027-02", 31)).toBe("2027-02-28");
    expect(dueDateFor("2028-02", 30)).toBe("2028-02-29");
    expect(dueDateFor("2026-11", 31)).toBe("2026-11-30");
    expect(formatShortPeriod("2025-11")).toBe("nov 2025");
  });

  it("pluralizes", () => {
    expect(plural(1, "mes", "meses")).toBe("1 mes");
    expect(plural(13, "mes", "meses")).toBe("13 meses");
  });
});
