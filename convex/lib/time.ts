const DAY_MS = 86_400_000;
const MEXICO_CITY_OFFSET_MS = 6 * 3_600_000;

export function mexicoDate(nowMs: number): string {
  return new Date(nowMs - MEXICO_CITY_OFFSET_MS).toISOString().slice(0, 10);
}

export function periodOf(date: string): string {
  return date.slice(0, 7);
}

function parseDate(date: string): number {
  return Date.UTC(Number(date.slice(0, 4)), Number(date.slice(5, 7)) - 1, Number(date.slice(8, 10)));
}

function formatDate(utcMs: number): string {
  return new Date(utcMs).toISOString().slice(0, 10);
}

export function addDays(date: string, days: number): string {
  return formatDate(parseDate(date) + days * DAY_MS);
}

export function daysBetween(from: string, to: string): number {
  return Math.round((parseDate(to) - parseDate(from)) / DAY_MS);
}

export function isValidDate(date: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) return false;
  return formatDate(parseDate(date)) === date;
}

/** Due date for a period, with dueDay clamped to the month's last day. */
export function dueDateFor(period: string, dueDay: number): string {
  const year = Number(period.slice(0, 4));
  const month = Number(period.slice(5, 7));
  const lastDay = new Date(Date.UTC(year, month, 0)).getUTCDate();
  const day = Math.min(dueDay, lastDay);
  return `${period}-${String(day).padStart(2, "0")}`;
}

export function nextPeriod(period: string): string {
  const year = Number(period.slice(0, 4));
  const month = Number(period.slice(5, 7));
  return month === 12 ? `${year + 1}-01` : `${year}-${String(month + 1).padStart(2, "0")}`;
}

/** "2026-11" shifted by `months` (negative goes back). */
export function addMonths(period: string, months: number): string {
  const index = Number(period.slice(0, 4)) * 12 + Number(period.slice(5, 7)) - 1 + months;
  return `${Math.floor(index / 12)}-${String((index % 12) + 1).padStart(2, "0")}`;
}

/** The instant it is `hour`:00 in Mexico City on `date`. */
export function mexicoTimeMs(date: string, hour: number): number {
  return parseDate(date) + hour * 3_600_000 + MEXICO_CITY_OFFSET_MS;
}

export const GRACE_DAYS = 3;
