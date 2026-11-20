import type { Doc } from "../_generated/dataModel";
import { daysBetween } from "./time";

/**
 * The rent score (docs/architecture.md section 7). Pure: no I/O, so vitest checks it directly and
 * every caller (score.mine, reports.byToken, reports.sample) shares it. Landlord queries and the
 * tenant web page must never import this module.
 */

export type ScoreCharge = Pick<
  Doc<"charges">,
  "period" | "dueDate" | "graceEndDate" | "amountCentavos" | "status" | "paidVia" | "paidDate"
>;

export type Tier = "Excelente" | "Bueno" | "En construcción";

export type ScoreMonth = {
  period: string;
  dueDate: string;
  paidDate?: string;
  paid: boolean;
  onTime: boolean;
  daysLate: number;
  amountCentavos: number;
};

export type ScoreComponent = {
  key: "onTime" | "history" | "streak" | "avgLate";
  label: string;
  points: number;
  maxPoints: number;
  explanation: string;
};

export type ScoreResult = {
  score: number | null;
  tier: Tier;
  monthsCounted: number;
  onTimeMonths: number;
  streakMonths: number;
  totalDaysLate: number;
  components: ScoreComponent[];
  months: ScoreMonth[];
};

export const MAX_DAYS_LATE = 15;
const HISTORY_CAP = 24;
const STREAK_CAP = 12;

/**
 * The month as the score sees it, or null when it does not count: declared payments, months still
 * inside grace and anything not paid through CoDi are left out.
 */
function countedMonth(charge: ScoreCharge, today: string): ScoreMonth | null {
  const base = { period: charge.period, dueDate: charge.dueDate, amountCentavos: charge.amountCentavos };
  if (charge.status === "paid") {
    if (charge.paidVia !== "codi" || !charge.paidDate) return null;
    const daysLate = Math.min(MAX_DAYS_LATE, Math.max(0, daysBetween(charge.dueDate, charge.paidDate)));
    return {
      ...base,
      paidDate: charge.paidDate,
      paid: true,
      onTime: charge.paidDate <= charge.graceEndDate,
      daysLate,
    };
  }
  if (today > charge.graceEndDate) return { ...base, paid: false, onTime: false, daysLate: MAX_DAYS_LATE };
  return null;
}

/** Round half up to one decimal of the exact fraction `num / den` (both non-negative integers). */
function roundHalfUp1(num: number, den: number): number {
  return Math.floor((20 * num + den) / (2 * den)) / 10;
}

function tierFor(score: number | null, monthsCounted: number): Tier {
  if (score === null || monthsCounted < 3 || score < 60) return "En construcción";
  return score >= 80 ? "Excelente" : "Bueno";
}

const plural = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`;

/** One decimal at most, with a period as Mexico writes it ("0.3"). */
function formatDays(value: number): string {
  return String(Math.round(value * 10) / 10);
}

/**
 * Score, tier, components and the counted months (newest first). The total is computed from exact
 * fractions and rounded half up once, so it can differ by 0.1 from the sum of the rounded components.
 */
export function computeScore(charges: readonly ScoreCharge[], today: string): ScoreResult {
  const months = charges
    .map((c) => countedMonth(c, today))
    .filter((m): m is ScoreMonth => m !== null)
    .sort((a, b) => b.dueDate.localeCompare(a.dueDate) || b.period.localeCompare(a.period));
  const n = months.length;
  const o = months.filter((m) => m.onTime).length;
  const firstNotOnTime = months.findIndex((m) => !m.onTime);
  const s = firstNotOnTime === -1 ? n : firstNotOnTime;
  const l = months.reduce((sum, m) => sum + m.daysLate, 0);
  const counts = { monthsCounted: n, onTimeMonths: o, streakMonths: s, totalDaysLate: l };
  if (n === 0) return { score: null, tier: "En construcción", ...counts, components: [], months };

  const h = Math.min(n, HISTORY_CAP);
  const st = Math.min(s, STREAK_CAP);
  // Every component over the common denominator 360·N (40·O/N, 30·h/24, 20·st/12, 10·(15N−L)/15N).
  const den = 360 * n;
  const parts = {
    onTime: 40 * o * 360,
    history: 30 * h * 15 * n,
    streak: 20 * st * 30 * n,
    avgLate: 10 * (MAX_DAYS_LATE * n - l) * 24,
  };
  const score = roundHalfUp1(parts.onTime + parts.history + parts.streak + parts.avgLate, den);
  const points = (key: keyof typeof parts) => roundHalfUp1(parts[key], den);
  const avgDaysLate = l / n;
  const components: ScoreComponent[] = [
    {
      key: "onTime",
      label: "Pagos a tiempo",
      points: points("onTime"),
      maxPoints: 40,
      explanation: `${o} de ${plural(n, "mes pagado", "meses pagados")} a tiempo, a más tardar 3 días después de la fecha de pago.`,
    },
    {
      key: "history",
      label: "Historial",
      points: points("history"),
      maxPoints: 30,
      explanation: `${plural(n, "mes", "meses")} de historial; cuentan hasta 24.`,
    },
    {
      key: "streak",
      label: "Racha actual",
      points: points("streak"),
      maxPoints: 20,
      explanation: `${plural(s, "mes seguido", "meses seguidos")} a tiempo; cuentan hasta 12.`,
    },
    {
      key: "avgLate",
      label: "Días de atraso",
      points: points("avgLate"),
      maxPoints: 10,
      explanation: `En promedio, ${formatDays(avgDaysLate)} ${avgDaysLate === 1 ? "día" : "días"} de atraso por mes. Con 0 días son 10 puntos; con 15 o más, 0.`,
    },
  ];
  return { score, tier: tierFor(score, n), ...counts, components, months };
}
