import type { Metadata } from "next";
import { fetchQuery } from "convex/nextjs";
import { SiteFooter, SiteHeader } from "../../site-chrome";
import { api, convexOptions } from "@/lib/convex";
import { SITE_OG_IMAGE, linkPreview } from "@/lib/site";
import { isUrlToken } from "@/lib/tokens";
import type { InviteResult } from "@/lib/types";
import { InviteView } from "./invite-view";

export const dynamic = "force-dynamic";

// Generic on purpose: a link preview never shows who invited whom.
export const metadata: Metadata = {
  title: "Invitación",
  description: "Te invitaron a cobrar una renta con CoDi en rentacuenta.",
  robots: { index: false, follow: false },
  ...linkPreview(
    "Invitación para cobrar la renta con CoDi",
    "Cobra la renta con CoDi: el pago llega directo a tu cuenta y cada mes queda confirmado por el banco.",
    SITE_OG_IMAGE,
  ),
};

export default async function InvitePage({ params }: { params: Promise<{ token: string }> }) {
  const { token } = await params;
  const invite: InviteResult = isUrlToken(token)
    ? await fetchQuery(api.invites.getPublic, { token }, convexOptions())
    : { status: "unavailable" };

  return (
    <>
      <SiteHeader />
      <main className="simple-page">
        <div className="wrap">
          <InviteView invite={invite} />
        </div>
      </main>
      <SiteFooter />
    </>
  );
}
