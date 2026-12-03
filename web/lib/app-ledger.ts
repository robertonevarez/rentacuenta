/**
 * The wording of a landlord's ledger (design-system.md, "Ledger rows" and "Cobros"): one detail line per
 * charge, and the sections Por cobrar, Pagado and Próximas.
 */
import type { ChargeRow } from "./app-types";
import { daysBetween, formatShortDate, monthName, plural } from "./format";

type LineInput = Pick<ChargeRow, "status" | "dueDate" | "paidDate" | "paidVia" | "period" | "kind" | "label">;

/** "Depto 3 · vence el 5 dic", "vence hoy", "venció el 5 dic", "3 días tarde" (late), "pagó el 2 dic · sin CoDi". */
export function ledgerLine(row: LineInput, today: string, prefix?: string, showMonth = true): { text: string; late: boolean } {
  const parts: string[] = [];
  if (prefix) parts.push(prefix);
  if (row.kind === "extra") parts.push(row.label ?? "Otro cobro");
  else if (showMonth && row.period !== today.slice(0, 7)) parts.push(monthName(row.period));
  let late = false;
  if (row.status === "paid") {
    parts.push(`${row.paidDate ? `pagó el ${formatShortDate(row.paidDate)}` : "pagó"}${row.paidVia === "declared" ? " · sin CoDi" : ""}`);
  } else if (row.status === "late") {
    late = true;
    parts.push(`${plural(Math.max(1, daysBetween(row.dueDate, today)), "día", "días")} tarde`);
  } else if (row.dueDate === today) {
    parts.push("vence hoy");
  } else {
    parts.push(row.dueDate < today ? `venció el ${formatShortDate(row.dueDate)}` : `vence el ${formatShortDate(row.dueDate)}`);
  }
  return { text: parts.join(" · "), late };
}

export type Cobros = { due: ChargeRow[]; paid: ChargeRow[]; upcoming: ChargeRow[]; month: ChargeRow[] };

/** Por cobrar (earlier months first, then this month by due date), Pagado (latest first), Próximas; `month` is this month's rows, which the summary counts. */
export function splitCobros(page: { rows: ChargeRow[]; overdue: ChargeRow[] }): Cobros {
  const byDue = (a: ChargeRow, b: ChargeRow) => a.dueDate.localeCompare(b.dueDate);
  const upcoming = page.rows.filter((r) => r.status === "scheduled").sort(byDue);
  const paid = page.rows.filter((r) => r.status === "paid").sort((a, b) => (b.paidDate ?? "").localeCompare(a.paidDate ?? ""));
  const dueNow = page.rows.filter((r) => r.status !== "paid" && r.status !== "scheduled").sort(byDue);
  const earlier = [...page.overdue].sort(byDue);
  return { due: [...earlier, ...dueNow], paid, upcoming, month: page.rows };
}

/** Segments of the month's bar: one per rent, paid first. */
export function segmentsOf(rows: ChargeRow[]): boolean[] {
  const paid = rows.filter((r) => r.status === "paid").length;
  return rows.map((_, i) => i < paid);
}
