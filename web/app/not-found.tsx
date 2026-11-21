import type { Metadata } from "next";
import Link from "next/link";
import { UnavailableState } from "./_components/unavailable";
import { SiteFooter, SiteHeader } from "./site-chrome";

export const metadata: Metadata = {
  title: "Esta página no existe",
  robots: { index: false, follow: false },
};

export default function NotFound() {
  return (
    <>
      <SiteHeader />
      <main className="simple-page">
        <div className="wrap">
          <UnavailableState title="Esta página no existe" body="Revisa la dirección o vuelve al inicio.">
            <Link className="button primary" href="/">
              Volver al inicio
            </Link>
          </UnavailableState>
        </div>
      </main>
      <SiteFooter />
    </>
  );
}
