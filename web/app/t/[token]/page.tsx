import type { Metadata } from "next";
import { preloadQuery, preloadedQueryResult } from "convex/nextjs";
import { SiteFooter, SiteHeader } from "../../site-chrome";
import { api, convexOptions } from "@/lib/convex";
import { isUrlToken } from "@/lib/tokens";
import { ConvexClientProvider } from "./convex-provider";
import { TenantPageClient } from "./tenant-page";
import { TenantUnavailable } from "./tenant-view";

export const dynamic = "force-dynamic";

export const metadata: Metadata = {
  title: "Tu renta",
  description: "Paga tu renta con CoDi.",
  robots: { index: false, follow: false },
};

export default async function TenantPage({ params }: { params: Promise<{ token: string }> }) {
  const { token } = await params;
  const options = convexOptions();
  const preloaded = isUrlToken(token) ? await preloadQuery(api.tenantPage.get, { token }, options) : null;
  const available = preloaded !== null && preloadedQueryResult(preloaded).status === "ok";

  return (
    <>
      <SiteHeader />
      <main className="simple-page">
        <div className="wrap">
          {preloaded && available ? (
            <ConvexClientProvider url={options.url}>
              <TenantPageClient preloaded={preloaded} token={token} />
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
