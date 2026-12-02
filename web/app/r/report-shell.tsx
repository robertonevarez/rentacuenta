"use client";

import { PageLoading } from "../_components/page-loading";
import { PrintButton } from "../_components/print-button";
import { ReportUnavailable, ReportView } from "../_components/report";
import { isUrlToken } from "@/lib/tokens";
import type { ReportResult } from "@/lib/types";
import { useRpcOnce } from "@/lib/use-rpc-once";
import { useUrlToken } from "@/lib/use-url-token";
import { RecordView } from "./record-view";

/** `/r/<token>`: reads the token from the address bar and asks `reports:byToken`. */
export function ReportShell() {
  const token = useUrlToken("r");
  const valid = typeof token === "string" && isUrlToken(token);
  const { data: report, error } = useRpcOnce<ReportResult>("reports:byToken", valid ? { token } : "skip");
  if (token === undefined) return <PageLoading />;
  if (!valid) return <ReportUnavailable />;
  if (!report) return error ? <p className="pay-help">No se pudo cargar este reporte. Intenta de nuevo.</p> : <PageLoading />;
  if (report.status !== "ok") return <ReportUnavailable />;
  return (
    <>
      <RecordView token={token} />
      <ReportView report={report} actions={<PrintButton />} />
    </>
  );
}
