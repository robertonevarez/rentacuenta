export const PEY_TEST_CLABE = "012180015826225713";

export function isValidPhone(phone: string): boolean {
  return /^[0-9]{10}$/.test(phone);
}

export function isValidPin(pin: string): boolean {
  return /^[0-9]{6}$/.test(pin);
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
