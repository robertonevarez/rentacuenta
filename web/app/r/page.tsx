import type { Metadata } from "next";
import { SiteFooter, SiteHeader } from "../site-chrome";
import { linkPreview } from "@/lib/site";
import { ReportShell } from "./report-shell";

// The title never carries the tenant's name: link previews and browser history stay generic. The
// page is one static shell for every /r/<token>; the token is read in the browser.
const title = "Historial de renta verificado con CoDi®";
const description = "Pagos de renta verificados con CoDi®.";

export const metadata: Metadata = {
  title,
  description,
  robots: { index: false, follow: false },
  ...linkPreview(title, description),
};

export default function ReportePage() {
  return (
    <>
      <SiteHeader />
      <main className="simple-page">
        <div className="wrap">
          <ReportShell />
        </div>
      </main>
      <SiteFooter />
    </>
  );
}
