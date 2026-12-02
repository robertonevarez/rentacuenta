import { REPORT_OG_ALT, REPORT_OG_SIZE, reportOgImage } from "@/lib/report-og";

// Static: a static export cannot render a card per report, so every /r/<token> link previews the
// generic one (the score never appears in a link preview).
export const alt = REPORT_OG_ALT;
export const size = REPORT_OG_SIZE;
export const contentType = "image/png";
export const dynamic = "force-static";

export default async function Image() {
  return reportOgImage(null);
}
