import { REPORT_OG_SIZE, reportOgImage } from "@/lib/report-og";
import { getSampleReport } from "@/lib/report-data";

export const alt = "Reporte de ejemplo: historial de renta verificado con CoDi";
export const size = REPORT_OG_SIZE;
export const contentType = "image/png";
export const dynamic = "force-dynamic";

export default async function Image() {
  return reportOgImage(await getSampleReport());
}
