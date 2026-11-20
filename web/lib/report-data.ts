import { cache } from "react";
import { fetchQuery } from "convex/nextjs";
import { api, convexOptions } from "./convex";
import { SAMPLE_REPORT } from "./sample-report";
import { isUrlToken } from "./tokens";
import type { Report, ReportResult } from "./types";

/** `reports.byToken`, once per request (page, metadata). Malformed tokens never reach the backend. */
export const getReport = cache(async (token: string): Promise<ReportResult> => {
  if (!isUrlToken(token)) return { status: "unavailable" };
  return fetchQuery(api.reports.byToken, { token }, convexOptions());
});

/**
 * `reports.sample()`. The sample is the page judges open first, so if Convex can't be reached it
 * falls back to the static copy instead of an error page.
 */
export const getSampleReport = cache(async (): Promise<Report> => {
  try {
    return await fetchQuery(api.reports.sample, {}, convexOptions());
  } catch (error) {
    console.error("reports.sample failed; showing the static sample", error);
    return SAMPLE_REPORT;
  }
});

/** Description for link previews: tier, score and months only. */
export function reportDescription(report: ReportResult): string {
  if (report.status !== "ok") return "Pagos de renta verificados con CoDi.";
  const score = report.score === null ? "sin puntaje" : `${report.score.toFixed(1)} de 100`;
  const months = `${report.monthsCounted} ${report.monthsCounted === 1 ? "mes verificado" : "meses verificados"}`;
  return `Puntaje de renta ${score} (${report.tier}) · ${months} con CoDi.`;
}
