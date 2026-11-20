import type { Metadata } from "next";
import { PrintButton } from "../../_components/print-button";
import { ReportUnavailable, ReportView } from "../../_components/report";
import { SiteFooter, SiteHeader } from "../../site-chrome";
import { getReport, reportDescription } from "@/lib/report-data";
import { RecordView } from "./record-view";

export const dynamic = "force-dynamic";

type Props = { params: Promise<{ token: string }> };

// The title never carries the tenant's name: link previews and browser history stay generic.
export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const { token } = await params;
  const report = await getReport(token);
  const title = "Historial de renta verificado con CoDi";
  const description = reportDescription(report);
  return {
    title,
    description,
    robots: { index: false, follow: false },
    openGraph: { title, description, url: undefined },
    twitter: { title, description },
  };
}

export default async function ReportePage({ params }: Props) {
  const { token } = await params;
  const report = await getReport(token);

  return (
    <>
      <SiteHeader />
      <main className="simple-page">
        <div className="wrap">
          {report.status === "ok" ? (
            <>
              <RecordView token={token} />
              <ReportView report={report} actions={<PrintButton />} />
            </>
          ) : (
            <ReportUnavailable />
          )}
        </div>
      </main>
      <SiteFooter />
    </>
  );
}
