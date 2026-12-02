"use client";

import Link from "next/link";
import { PageLoading } from "../../_components/page-loading";
import { ReportView } from "../../_components/report";
import { SAMPLE_REPORT } from "@/lib/sample-report";
import type { Report } from "@/lib/types";
import { useRpcOnce } from "@/lib/use-rpc-once";

/**
 * `reports:sample`. The sample is the page judges open first, so if the API can't be reached it
 * falls back to the static copy instead of an error page.
 */
export function SampleShell() {
  const { data, error } = useRpcOnce<Report>("reports:sample", {});
  const report = data ?? (error ? SAMPLE_REPORT : null);
  if (!report) return <PageLoading />;
  return (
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
  );
}
