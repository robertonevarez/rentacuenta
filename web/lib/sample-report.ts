import type { Report } from "./types";

const MONTH_NAMES = [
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

/** Thirteen months due on the 1st, from November 2026 back to November 2025; the oldest paid 4 days late. */
function sampleMonths(): Report["months"] {
  return Array.from({ length: 13 }, (_, i) => {
    const index = 2026 * 12 + 10 - i;
    const year = Math.floor(index / 12);
    const month = (index % 12) + 1;
    const period = `${year}-${String(month).padStart(2, "0")}`;
    const late = i === 12;
    return {
      period,
      periodLabel: `${MONTH_NAMES[month - 1]} ${year}`,
      dueDate: `${period}-01`,
      paidDate: `${period}-${late ? "05" : "01"}`,
      paid: true,
      onTime: !late,
      daysLate: late ? 4 : 0,
      amountCentavos: 1_250_000,
    };
  });
}

/**
 * A static copy of `reports.sample()` as of 2026-11-20, for the landing page card and tests. The
 * landing stays a static page that renders even when Convex is unreachable; `/r/ejemplo` fetches
 * the live sample and falls back to this copy. sample-report.test.ts checks it against the score code.
 */
export const SAMPLE_REPORT: Report = {
  status: "ok",
  tenantName: "Ana López",
  score: 83,
  tier: "Excelente",
  monthsCounted: 13,
  onTimeMonths: 12,
  streakMonths: 12,
  totalDaysLate: 4,
  components: [
    {
      key: "onTime",
      label: "Pagos a tiempo",
      points: 36.9,
      maxPoints: 40,
      explanation: "12 de 13 meses pagados a tiempo, a más tardar 3 días después de la fecha de pago.",
    },
    { key: "history", label: "Historial", points: 16.3, maxPoints: 30, explanation: "13 meses de historial; cuentan hasta 24." },
    {
      key: "streak",
      label: "Racha actual",
      points: 20,
      maxPoints: 20,
      explanation: "12 meses seguidos a tiempo; cuentan hasta 12.",
    },
    {
      key: "avgLate",
      label: "Días de atraso",
      points: 9.8,
      maxPoints: 10,
      explanation: "En promedio, 0.3 días de atraso por mes. Con 0 días son 10 puntos; con 15 o más, 0.",
    },
  ],
  months: sampleMonths(),
  verifiedNote: "Verificado con CoDi",
  generatedAt: Date.UTC(2026, 10, 20, 18, 0),
  generatedDate: "2026-11-20",
};
