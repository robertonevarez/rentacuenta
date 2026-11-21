import type { Metadata } from "next";
import Link from "next/link";
import { ReportView } from "../../_components/report";
import { SiteFooter, SiteHeader } from "../../site-chrome";
import { getSampleReport, reportDescription } from "@/lib/report-data";
import { linkPreview } from "@/lib/site";

export const dynamic = "force-dynamic";

export async function generateMetadata(): Promise<Metadata> {
  const description = `Ejemplo con datos ficticios. ${reportDescription(await getSampleReport())}`;
  return {
    title: "Reporte de ejemplo",
    description,
    robots: { index: false, follow: false },
    ...linkPreview("Reporte de ejemplo", description),
  };
}

export default async function ReporteEjemplo() {
  const report = await getSampleReport();
  return (
    <>
      <SiteHeader />
      <main className="simple-page">
        <div className="wrap">
          <ReportView
            report={report}
            sample
            actions={
              <div className="actions no-print">
                <Link className="button secondary" href="/">
                  Volver al inicio
                </Link>
              </div>
            }
          />
        </div>
      </main>
      <SiteFooter />
    </>
  );
}
