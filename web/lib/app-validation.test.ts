import { describe, expect, it } from "vitest";
import { clabeProblem, displayPhone, isDate, isValidPhone, maskClabe, normalizePhone, pesosToCentavos } from "./app-validation";

describe("phones", () => {
  it("reduces prefixes to the 10-digit national number", () => {
    expect(normalizePhone("+52 55 1234 5678")).toBe("5512345678");
    expect(normalizePhone("55-1234-5678")).toBe("5512345678");
    expect(normalizePhone("045 55 1234 5678")).toBe("5512345678");
    expect(isValidPhone("5512345678")).toBe(true);
    expect(isValidPhone("551234")).toBe(false);
  });

  it("groups by area code", () => {
    expect(displayPhone("5512345678")).toBe("55 1234 5678");
    expect(displayPhone("6641234567")).toBe("664 123 4567");
  });
});

describe("CLABE", () => {
  it("accepts the demo CLABE and rejects bad ones", () => {
    expect(clabeProblem("012180001234567899")).toBeNull();
    expect(clabeProblem("0121 8000 1234 5678 99")).toBeNull();
    expect(clabeProblem("")).toMatch(/18 dígitos/);
    expect(clabeProblem("12345")).toMatch(/Llevas 5/);
    expect(clabeProblem("01218000123456789a")).toMatch(/solo lleva números/);
    expect(clabeProblem("012180001234567898")).toMatch(/último dígito/);
  });

  it("masks all but the last four digits", () => {
    expect(maskClabe("012180001234567899")).toBe("•••• 7899");
  });
});

describe("amounts and dates", () => {
  it("turns pesos into centavos", () => {
    expect(pesosToCentavos("8,500")).toBe(850000);
    expect(pesosToCentavos("$12.50")).toBe(1250);
    expect(pesosToCentavos("0.01")).toBe(1);
    expect(pesosToCentavos("0")).toBeNull();
    expect(pesosToCentavos("abc")).toBeNull();
    expect(pesosToCentavos("1.234")).toBeNull();
  });

  it("checks calendar dates", () => {
    expect(isDate("2026-12-12")).toBe(true);
    expect(isDate("2026-02-30")).toBe(false);
    expect(isDate("12/12/2026")).toBe(false);
  });
});
