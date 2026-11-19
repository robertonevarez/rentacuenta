import type { Metadata } from "next";
import Link from "next/link";
import { SiteFooter, SiteHeader } from "../../site-chrome";

export const metadata: Metadata = {
  title: "Reporte de ejemplo",
  description: "Reporte de historial de renta de ejemplo, verificado con CoDi.",
  robots: { index: false, follow: false },
};

export default function ReporteEjemplo() {
  return (
    <>
      <SiteHeader />
      <main className="simple-page">
        <div className="wrap column centered">
          <p>
            <span className="soon">Próximamente</span>
          </p>
          <h1>Reporte de ejemplo</h1>
          <p className="lead">
            El reporte que recibe un banco o una financiera cuando el inquilino comparte su historial: meses pagados con CoDi,
            fechas y el puntaje de renta explicado.
          </p>
          <div className="actions">
            <Link className="button secondary" href="/">
              Volver al inicio
            </Link>
          </div>
        </div>
      </main>
      <SiteFooter />
    </>
  );
}
