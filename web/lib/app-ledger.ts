/**
 * The wording of a landlord's ledger (design-system.md, "Ledger rows" and "Cobros"): one detail line per
 * charge, and the sections Por cobrar, Pagado and Próximas.
 */
import type { AttemptSummary, ChargeRow, LeaseCharge, TenantRental } from "./app-types";
import { daysBetween, dueDateFor, formatShortDate, monthName, nextPeriod, plural } from "./format";

type LineInput = Pick<ChargeRow, "status" | "dueDate" | "paidDate" | "paidVia" | "period" | "kind" | "label">;

/** "Depto 3 · vence el 5 dic", "vence hoy", "venció el 5 dic", "3 días tarde" (late), "pagó el 2 dic · sin CoDi®". */
export function ledgerLine(row: LineInput, today: string, prefix?: string, showMonth = true): { text: string; late: boolean } {
  const parts: string[] = [];
  if (prefix) parts.push(prefix);
  if (row.kind === "extra") parts.push(row.label ?? "Otro cobro");
  else if (showMonth && row.period !== today.slice(0, 7)) parts.push(monthName(row.period));
  let late = false;
  if (row.status === "paid") {
    parts.push(`${row.paidDate ? `pagó el ${formatShortDate(row.paidDate)}` : "pagó"}${row.paidVia === "declared" ? " · sin CoDi®" : ""}`);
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

export type Cobros = { due: ChargeRow[]; paid: ChargeRow[]; month: ChargeRow[] };

/** Por cobrar (earlier months first, then every unpaid charge of this month by due date, so late ones lead), Pagado (latest first); `month` is this month's rows, which the summary counts (MonthLedger.swift). */
export function splitCobros(page: { rows: ChargeRow[]; overdue: ChargeRow[] }): Cobros {
  const byDue = (a: ChargeRow, b: ChargeRow) => a.dueDate.localeCompare(b.dueDate);
  const paid = page.rows.filter((r) => r.status === "paid").sort((a, b) => (b.paidDate ?? "").localeCompare(a.paidDate ?? ""));
  const dueNow = page.rows.filter((r) => r.status !== "paid").sort(byDue);
  const earlier = [...page.overdue].sort(byDue);
  return { due: [...earlier, ...dueNow], paid, month: page.rows };
}

/** "Próximas": active rentals with no rent charge this month, such as one that starts next month. An extra doesn't count (CobrosViewModel.upcomingLeases). */
export function upcomingLeases<L extends { _id: string; status: string }>(leases: L[], rows: ChargeRow[]): L[] {
  const charged = new Set(rows.filter((r) => r.kind !== "extra").map((r) => r.leaseId));
  return leases.filter((l) => l.status === "active" && !charged.has(l._id));
}

/** "Casa · día 5", or "Casa · empieza el 1 ene" before it starts (RentasViewModel.detail). */
export function leaseLine(lease: { unitLabel: string; dueDay: number; startDate: string }, today: string): string {
  return lease.startDate > today ? `${lease.unitLabel} · empieza el ${formatShortDate(lease.startDate)}` : `${lease.unitLabel} · día ${lease.dueDay}`;
}

/** Segments of the month's bar: one per rent, paid first. */
export function segmentsOf(rows: ChargeRow[]): boolean[] {
  const paid = rows.filter((r) => r.status === "paid").length;
  return rows.map((_, i) => i < paid);
}

type RentalInput = Pick<TenantRental, "rentCentavos" | "dueDay" | "startDate" | "endDate" | "status" | "charges">;
export type RentStatus = { amountCentavos: number; text: string; late: boolean; paid: boolean };

/** An unpaid charge: "Vence el 5 dic", "Vence hoy", "Venció el 5 dic" or "3 días tarde" (RentStatus(due:today:)). */
function dueStatus(due: LeaseCharge, today: string): RentStatus {
  const days = daysBetween(due.dueDate, today);
  const late = due.status === "late";
  const text = late
    ? `${plural(Math.max(days, 1), "día", "días")} tarde`
    : days === 0
      ? "Vence hoy"
      : `${days > 0 ? "Venció" : "Vence"} el ${formatShortDate(due.dueDate)}`;
  return { amountCentavos: due.amountCentavos, text, late, paid: false };
}

/** The month after the newest rent charge; before any, the first due date on or after the start (TenantRental.nextDueDate). */
export function nextDueDate(rental: RentalInput, today: string): string {
  const rents = rental.charges.filter((c) => c.kind !== "extra").sort((a, b) => b.period.localeCompare(a.period));
  if (rents[0]) return dueDateFor(nextPeriod(rents[0].period), rental.dueDay);
  const from = rental.startDate > today ? rental.startDate : today;
  const due = dueDateFor(from.slice(0, 7), rental.dueDay);
  return due >= from ? due : dueDateFor(nextPeriod(from.slice(0, 7)), rental.dueDay);
}

/** The rent a tenant pays first: the earliest unpaid month the backend still lets them pay. */
export function dueRent(rental: RentalInput): LeaseCharge | undefined {
  return rental.charges.filter((c) => c.kind !== "extra" && c.status !== "paid" && c.payable).sort((a, b) => a.dueDate.localeCompare(b.dueDate))[0];
}

/**
 * What "Tu renta" says (TenantRental.status): the earliest unpaid month leads, and with more than one the amount is
 * everything owed; with none, the last payment and the next due date, or the end of the rental.
 */
export function rentStatus(rental: RentalInput, today: string): RentStatus {
  const rents = rental.charges.filter((c) => c.kind !== "extra").sort((a, b) => b.period.localeCompare(a.period));
  const unpaid = rents.filter((c) => c.status !== "paid");
  const due = dueRent(rental);
  const active = rental.status === "active";
  const sum = (cs: LeaseCharge[]) => cs.reduce((n, c) => n + c.amountCentavos, 0);
  const months = (n: number) => (n === 1 ? "1 mes por pagar" : `${n} meses por pagar`);
  if (!active && due) {
    const payable = rents.filter((c) => c.status !== "paid" && c.payable);
    const ended = rental.endDate ? `Terminó el ${formatShortDate(rental.endDate)}` : "Terminó";
    return { amountCentavos: sum(payable), text: `${ended} · ${months(payable.length)}`, late: false, paid: false };
  }
  if (due) {
    const lead = dueStatus(due, today);
    return unpaid.length > 1 ? { ...lead, amountCentavos: sum(unpaid), text: `${lead.text} · ${months(unpaid.length)}` } : lead;
  }
  const next = nextDueDate(rental, today);
  const ends = rental.endDate && next > rental.endDate ? rental.endDate : undefined;
  const paid = rents.find((c) => c.status === "paid");
  if (paid) {
    const when = paid.paidDate ? `Pagada el ${formatShortDate(paid.paidDate)}` : "Pagada";
    const after = ends ? `tu renta termina el ${formatShortDate(ends)}` : `la próxima vence el ${formatShortDate(next)}`;
    return { amountCentavos: paid.amountCentavos, text: `${when} · ${after}`, late: false, paid: true };
  }
  if (ends) return { amountCentavos: rental.rentCentavos, text: `Tu renta termina el ${formatShortDate(ends)}`, late: false, paid: false };
  return { amountCentavos: rental.rentCentavos, text: `Tu primer pago vence el ${formatShortDate(next)}`, late: false, paid: false };
}

/** A request can be reopened until it settles or its expiry passes. */
export function isOpenAttempt(attempt: AttemptSummary | null | undefined, now: number): attempt is AttemptSummary {
  return !!attempt && (attempt.status === "created" || attempt.status === "pending") &&
    (attempt.expiresAt === undefined || attempt.expiresAt > now);
}
