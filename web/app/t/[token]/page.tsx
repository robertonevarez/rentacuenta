import type { Metadata } from "next";
import { preloadQuery, preloadedQueryResult } from "convex/nextjs";
import { SiteFooter, SiteHeader } from "../../site-chrome";
import { api, convexOptions } from "@/lib/convex";
import { mexicoToday } from "@/lib/format";
import { SITE_OG_IMAGE, linkPreview } from "@/lib/site";
import { isUrlToken } from "@/lib/tokens";
import { ConvexClientProvider } from "./convex-provider";
import { TenantPageClient } from "./tenant-page";
import { TenantUnavailable } from "./tenant-view";

export const dynamic = "force-dynamic";

// Generic on purpose: the preview of a tenant link never shows names, the unit or amounts.
export const metadata: Metadata = {
  title: "Tu renta",
  description: "Paga tu renta con CoDi.",
  robots: { index: false, follow: false },
  ...linkPreview("Paga tu renta con CoDi", "Paga tu renta desde la app de tu banco y queda confirmada en tu historial.", SITE_OG_IMAGE),
};

export default async function TenantPage({ params }: { params: Promise<{ token: string }> }) {
  const { token } = await params;
  const options = convexOptions();
  const preloaded = isUrlToken(token) ? await preloadQuery(api.tenantPage.get, { token }, options) : null;
  const available = preloaded !== null && preloadedQueryResult(preloaded).status === "ok";
  // Rendered on the server and passed down, so the server and the browser agree on "hoy".
  const today = mexicoToday();

  return (
    <>
      <SiteHeader />
      <main className="simple-page">
        <div className="wrap">
          {preloaded && available ? (
            <ConvexClientProvider url={options.url}>
              <TenantPageClient preloaded={preloaded} token={token} today={today} />
            </ConvexClientProvider>
          ) : (
            <TenantUnavailable />
          )}
        </div>
      </main>
      <SiteFooter />
    </>
  );
}
