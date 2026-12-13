import type { ReportResult } from "./types";

/** Description for link previews: tier, score and months only. */
export function reportDescription(report: ReportResult): string {
  if (report.status !== "ok") return "Pagos de renta verificados con CoDi®.";
  const score = report.score === null ? "sin puntaje" : `${report.score.toFixed(1)} de 100`;
  const months = `${report.monthsCounted} ${report.monthsCounted === 1 ? "mes verificado" : "meses verificados"}`;
  return `Puntaje de renta ${score} (${report.tier}) · ${months} con CoDi®.`;
}
