/**
 * Display formatting shared by the web pages. Money is integer centavos; dates arrive as
 * "YYYY-MM-DD" strings already in Mexico City time; instants are milliseconds since the epoch.
 */

export const TIME_ZONE = "America/Mexico_City";

const SHORT_MONTHS = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"];
const MONTHS = [
  "enero",
  "febrero",
  "marzo",
  "abril",
  "mayo",
  "junio",
  "julio",
  "agosto",
  "septiembre",
  "octubre",
  "noviembre",
  "diciembre",
];

const groupedPesos = new Intl.NumberFormat("es-MX", { maximumFractionDigits: 0, useGrouping: "always" });

/** 1_250_000 -> "$12,500"; 1_250_050 -> "$12,500.50" (centavos only when there are some). */
export function formatMoney(centavos: number): string {
  const rounded = Math.round(centavos);
  const abs = Math.abs(rounded);
  const pesos = groupedPesos.format(Math.floor(abs / 100));
  const cents = abs % 100;
  return `${rounded < 0 ? "-" : ""}$${pesos}${cents ? `.${String(cents).padStart(2, "0")}` : ""}`;
}

function dateParts(date: string) {
  const [year, month, day] = date.split("-").map(Number);
  return { year, month, day };
}

/** "2026-11-05" -> "5 nov" */
export function formatShortDate(date: string): string {
  const { month, day } = dateParts(date);
  return `${day} ${SHORT_MONTHS[month - 1] ?? ""}`.trim();
}

/** "2026-11-05" -> "5 de noviembre de 2026" */
export function formatLongDate(date: string): string {
  const { year, month, day } = dateParts(date);
  return `${day} de ${MONTHS[month - 1] ?? ""} de ${year}`;
}

const instantParts = new Intl.DateTimeFormat("en-US", {
  timeZone: TIME_ZONE,
  year: "numeric",
  month: "numeric",
  day: "numeric",
  hour: "2-digit",
  minute: "2-digit",
  hourCycle: "h23",
});

/** An instant in Mexico City: "20 nov, 11:42". */
export function formatDateTime(ms: number): string {
  const parts = Object.fromEntries(instantParts.formatToParts(new Date(ms)).map((p) => [p.type, p.value]));
  return `${Number(parts.day)} ${SHORT_MONTHS[Number(parts.month) - 1] ?? ""}, ${parts.hour}:${parts.minute}`;
}

/** Time left until an instant, "9:42"; "0:00" once it has passed. */
export function formatCountdown(msLeft: number): string {
  const total = Math.max(0, Math.ceil(msLeft / 1000));
  return `${Math.floor(total / 60)}:${String(total % 60).padStart(2, "0")}`;
}

/** Today's date in Mexico City as "YYYY-MM-DD", the same day the backend's jobs use. */
export function mexicoDate(ms: number): string {
  const parts = Object.fromEntries(instantParts.formatToParts(new Date(ms)).map((p) => [p.type, p.value]));
  return `${parts.year}-${String(parts.month).padStart(2, "0")}-${String(parts.day).padStart(2, "0")}`;
}

/** Today in Mexico City, from the server's clock. */
export function mexicoToday(): string {
  return mexicoDate(Date.now());
}

/** "2026-11" -> "nov 2026" */
export function formatShortPeriod(period: string): string {
  const { year, month } = dateParts(`${period}-01`);
  return `${SHORT_MONTHS[month - 1] ?? ""} ${year}`.trim();
}

/** "2026-11" -> "2026-12" */
export function nextPeriod(period: string): string {
  const { year, month } = dateParts(`${period}-01`);
  return month === 12 ? `${year + 1}-01` : `${year}-${String(month + 1).padStart(2, "0")}`;
}

/** A period's due date with the pay day clamped to the month's last day, like aws/lambdas/rc/lib/time.py. */
export function dueDateFor(period: string, dueDay: number): string {
  const { year, month } = dateParts(`${period}-01`);
  const lastDay = new Date(Date.UTC(year, month, 0)).getUTCDate();
  return `${period}-${String(Math.min(dueDay, lastDay)).padStart(2, "0")}`;
}

/** Scores and points always show one decimal: 83 -> "83.0", 36.9 -> "36.9". */
export function formatPoints(points: number): string {
  return points.toFixed(1);
}

/** "1 mes", "13 meses" */
export function plural(count: number, one: string, many: string): string {
  return `${count} ${count === 1 ? one : many}`;
}

/** "2026-11" -> "noviembre 2026" */
export function formatLongPeriod(period: string): string {
  const { year, month } = dateParts(`${period}-01`);
  return `${MONTHS[month - 1] ?? ""} ${year}`.trim();
}

/** Whole days from `from` to `to` (both "YYYY-MM-DD"); negative when `to` is earlier. */
export function daysBetween(from: string, to: string): number {
  return Math.round((Date.parse(`${to}T00:00:00Z`) - Date.parse(`${from}T00:00:00Z`)) / 86_400_000);
}

/** "2026-11" -> "noviembre" */
export function monthName(period: string): string {
  return formatLongPeriod(period).split(" ")[0] ?? "";
}
