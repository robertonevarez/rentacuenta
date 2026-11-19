export const PEY_TEST_CLABE = "012180015826225713";

/** A Mexican national number: 10 digits, never starting with 0 or 1 (numbering plan since 2019). */
export function isValidPhone(phone: string): boolean {
  return /^[2-9][0-9]{9}$/.test(phone);
}

const PHONE_PREFIXES = ["521", "52", "044", "045", "01"];

/**
 * The 10-digit national number inside `text` when there is one, ignoring non-digits and the
 * prefixes people still paste: +52, +52 1, 00 52, 044, 045 and 01. Otherwise its digits, which
 * `isValidPhone` then rejects. Mirrors `Phone.normalize` in the iOS app.
 */
export function normalizePhone(text: string): string {
  let digits = text.replace(/\D/g, "");
  if (digits.length > 12 && digits.startsWith("00")) digits = digits.slice(2);
  for (const prefix of PHONE_PREFIXES) {
    if (digits.length === 10 + prefix.length && digits.startsWith(prefix)) {
      const national = digits.slice(prefix.length);
      if (isValidPhone(national)) return national;
    }
  }
  return digits;
}
const CLABE_WEIGHTS = [3, 7, 1];

export function clabeCheckDigit(first17: string): number {
  let sum = 0;
  for (let i = 0; i < 17; i++) {
    sum += (Number(first17[i]) * CLABE_WEIGHTS[i % 3]) % 10;
  }
  return (10 - (sum % 10)) % 10;
}

export function isValidClabe(clabe: string): boolean {
  if (!/^[0-9]{18}$/.test(clabe)) return false;
  return clabeCheckDigit(clabe.slice(0, 17)) === Number(clabe[17]);
}

export function isValidCentavos(amount: number): boolean {
  return Number.isInteger(amount) && amount > 0;
}
