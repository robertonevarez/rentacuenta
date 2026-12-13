import type { Metadata } from "next";
import { SiteFooter, SiteHeader } from "../site-chrome";
import { SITE_OG_IMAGE, linkPreview } from "@/lib/site";
import { InviteShell } from "./invite-shell";

// Generic on purpose: a link preview never shows who invited whom.
export const metadata: Metadata = {
  title: "Invitación",
  description: "Te invitaron a cobrar una renta con CoDi® en rentacuenta.",
  robots: { index: false, follow: false },
  ...linkPreview(
    "Invitación para cobrar la renta con CoDi®",
    "Cobra la renta con CoDi®: el pago llega directo a tu cuenta y cada mes queda confirmado por el banco.",
    SITE_OG_IMAGE,
  ),
};

export default function InvitePage() {
  return (
    <>
      <SiteHeader />
      <main className="simple-page">
        <div className="wrap">
          <InviteShell />
        </div>
      </main>
      <SiteFooter />
    </>
  );
}
