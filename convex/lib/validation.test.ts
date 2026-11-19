import { describe, expect, test } from "vitest";
import { addDays, daysBetween, dueDateFor, isValidDate, mexicoDate } from "./time";
import { PEY_TEST_CLABE, clabeCheckDigit, isValidClabe, isValidPhone, normalizePhone } from "./validation";

describe("CLABE", () => {
  test("accepts Pey's test CLABE and other valid check digits", () => {
    expect(isValidClabe(PEY_TEST_CLABE)).toBe(true);
    expect(isValidClabe("012180001234567899")).toBe(true);
    expect(isValidClabe("002010077777777771")).toBe(true);
  });

  test("rejects wrong check digit, length and non-digits", () => {
    const body = PEY_TEST_CLABE.slice(0, 17);
    const wrong = (clabeCheckDigit(body) + 1) % 10;
    expect(isValidClabe(body + wrong)).toBe(false);
    expect(isValidClabe(PEY_TEST_CLABE.slice(0, 17))).toBe(false);
    expect(isValidClabe(PEY_TEST_CLABE + "0")).toBe(false);
    expect(isValidClabe("01218001582622571A")).toBe(false);
    expect(isValidClabe("")).toBe(false);
  });
});

describe("phone", () => {
  test("10-digit national numbers only", () => {
    expect(isValidPhone("5512345678")).toBe(true);
    expect(isValidPhone("6641234567")).toBe(true);
    expect(isValidPhone("+525512345678")).toBe(false);
    expect(isValidPhone("551234567")).toBe(false);
    expect(isValidPhone("0551234567")).toBe(false);
    expect(isValidPhone("1551234567")).toBe(false);
  });

  test.each([
    "5512345678", "55 1234 5678", "(55) 1234-5678", "55.1234.5678", "+52 55 1234 5678", "+52 1 55 1234 5678",
    "0052 55 1234 5678", "00 52 1 55 1234 5678", "044 55 1234 5678", "045 55 1234 5678", "01 55 1234 5678",
  ])("normalizes %s", (text) => {
    expect(normalizePhone(text)).toBe("5512345678");
  });

  test.each(["551234567", "55123456789", "+1 415 555 0100", "52 1551234567"])("leaves %s invalid", (text) => {
    expect(isValidPhone(normalizePhone(text))).toBe(false);
  });
});

describe("Mexico City dates", () => {
  test("today switches at 06:00 UTC", () => {
    expect(mexicoDate(Date.UTC(2026, 10, 18, 5, 59))).toBe("2026-11-17");
    expect(mexicoDate(Date.UTC(2026, 10, 18, 6, 0))).toBe("2026-11-18");
  });

  test("due dates clamp to the end of short months", () => {
    expect(dueDateFor("2026-02", 31)).toBe("2026-02-28");
    expect(dueDateFor("2028-02", 30)).toBe("2028-02-29");
    expect(dueDateFor("2026-11", 5)).toBe("2026-11-05");
    expect(addDays("2026-02-27", 3)).toBe("2026-03-02");
    expect(daysBetween("2026-11-15", "2026-11-19")).toBe(4);
    expect(isValidDate("2026-02-30")).toBe(false);
  });
});
