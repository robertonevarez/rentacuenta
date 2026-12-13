import { REPORT_OG_SIZE, reportOgImage } from "@/lib/report-og";
import { SAMPLE_REPORT } from "@/lib/sample-report";

export const alt = "Reporte de ejemplo: historial de renta verificado con CoDi®";
export const size = REPORT_OG_SIZE;
export const contentType = "image/png";
export const dynamic = "force-static";

export default async function Image() {
  return reportOgImage(SAMPLE_REPORT);
}
