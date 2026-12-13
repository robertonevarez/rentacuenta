import type { Metadata } from "next";
import { SiteFooter, SiteHeader } from "../site-chrome";
import { SITE_OG_IMAGE, linkPreview } from "@/lib/site";
import { TenantShell } from "./tenant-page";

// Generic on purpose: the preview of a tenant link never shows names, the unit or amounts. The
// page is one static shell for every /t/<token>; the token is read in the browser.
export const metadata: Metadata = {
  title: "Tu renta",
  description: "Paga tu renta con CoDi®.",
  robots: { index: false, follow: false },
  ...linkPreview("Paga tu renta con CoDi®", "Paga tu renta desde la app de tu banco y queda confirmada en tu historial.", SITE_OG_IMAGE),
};

export default function TenantPage() {
  return (
    <>
      <SiteHeader />
      <main className="simple-page">
        <div className="wrap">
          <TenantShell />
        </div>
      </main>
      <SiteFooter />
    </>
  );
}
