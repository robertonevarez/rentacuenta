import type { Metadata } from "next";
import Link from "next/link";
import { SiteFooter, SiteHeader } from "../site-chrome";

export const metadata: Metadata = {
  title: "Aviso de privacidad",
  robots: { index: false, follow: false },
};

export default function Privacidad() {
  return (
    <>
      <SiteHeader />
      <main className="simple-page">
        <div className="wrap">
          <p>
            <span className="soon">Próximamente</span>
          </p>
          <h1>Aviso de privacidad</h1>
          <p className="lead">
            Estamos preparando el aviso de privacidad conforme a la LFPDPPP. Lo publicaremos aquí antes de abrir la app
            a más personas.
          </p>
          <Link className="button secondary" href="/">
            Volver al inicio
          </Link>
        </div>
      </main>
      <SiteFooter />
    </>
  );
}
