import type { BankAccount } from "./app-types";

/** Input rules of the signed-in forms, mirroring ios/RentacuentaCore Validation.swift and aws/lambdas/rc/lib/validation.py. */

/** The 10-digit national number when `text` is one, with or without +52 / 52 / 044 / 045; otherwise its digits. */
export function normalizePhone(text: string): string {
  let digits = text.replace(/\D/g, "");
  if (digits.length === 12 && digits.startsWith("52")) digits = digits.slice(2);
  else if (digits.length === 13 && digits.startsWith("521")) digits = digits.slice(3);
  else if (digits.length === 13 && (digits.startsWith("044") || digits.startsWith("045"))) digits = digits.slice(3);
  else if (digits.length === 12 && (digits.startsWith("01") || digits.startsWith("044") || digits.startsWith("045"))) digits = digits.slice(2);
  return digits;
}

export function isValidPhone(text: string): boolean {
  return /^[0-9]{10}$/.test(normalizePhone(text));
}

/** "5512345678" -> "55 1234 5678"; "6641234567" -> "664 123 4567". */
export function displayPhone(phone: string): string {
  const d = normalizePhone(phone);
  if (d.length !== 10) return phone;
  const mexicoCity = /^(55|33|81)/.test(d);
  return mexicoCity ? `${d.slice(0, 2)} ${d.slice(2, 6)} ${d.slice(6)}` : `${d.slice(0, 3)} ${d.slice(3, 6)} ${d.slice(6)}`;
}

const CLABE_WEIGHTS = [3, 7, 1];

export function clabeProblem(raw: string): string | null {
  const clabe = raw.replace(/\s/g, "");
  if (!clabe) return "Escribe tu CLABE de 18 dígitos.";
  if (!/^\d+$/.test(clabe)) return "La CLABE solo lleva números.";
  if (clabe.length !== 18) return `La CLABE tiene 18 dígitos. Llevas ${clabe.length}.`;
  let total = 0;
  for (let i = 0; i < 17; i++) total += (Number(clabe[i]) * CLABE_WEIGHTS[i % 3]) % 10;
  if ((10 - (total % 10)) % 10 !== Number(clabe[17])) return "Revisa la CLABE: el último dígito no coincide.";
  return null;
}

export function maskClabe(clabe: string): string {
  return clabe.length >= 4 ? `•••• ${clabe.slice(-4)}` : clabe;
}

/** "12500" or "12,500.50" pesos -> centavos, or null when it is not a positive amount. */
export function pesosToCentavos(text: string): number | null {
  const clean = text.replace(/[$,\s]/g, "");
  if (!/^\d+(\.\d{1,2})?$/.test(clean)) return null;
  const centavos = Math.round(Number(clean) * 100);
  return centavos > 0 ? centavos : null;
}

export function isDate(text: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(text)) return false;
  const d = new Date(`${text}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === text;
}

export function usableAccount(account: BankAccount): boolean {
  return account.status !== "REGISTER_FAILED" && account.status !== "ERROR";
}
