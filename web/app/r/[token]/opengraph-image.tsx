import { REPORT_OG_ALT, REPORT_OG_SIZE, reportOgImage } from "@/lib/report-og";
import { getReport } from "@/lib/report-data";

export const alt = REPORT_OG_ALT;
export const size = REPORT_OG_SIZE;
export const contentType = "image/png";
export const dynamic = "force-dynamic";

export default async function Image({ params }: { params: Promise<{ token: string }> }) {
  const { token } = await params;
  const report = await getReport(token);
  return reportOgImage(report.status === "ok" ? report : null);
}
