import type { Metadata } from "next";
import { SiteFooter, SiteHeader } from "../../site-chrome";
import { reportDescription } from "@/lib/report-data";
import { SAMPLE_REPORT } from "@/lib/sample-report";
import { linkPreview } from "@/lib/site";
import { SampleShell } from "./sample-shell";

const description = `Ejemplo con datos ficticios. ${reportDescription(SAMPLE_REPORT)}`;

export const metadata: Metadata = {
  title: "Reporte de ejemplo",
  description,
  robots: { index: false, follow: false },
  ...linkPreview("Reporte de ejemplo", description),
};

export default function ReporteEjemplo() {
  return (
    <>
      <SiteHeader />
      <main className="simple-page">
        <div className="wrap">
          <SampleShell />
        </div>
      </main>
      <SiteFooter />
    </>
  );
}
