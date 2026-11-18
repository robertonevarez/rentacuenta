import type { Metadata } from "next";
import Link from "next/link";

export const metadata: Metadata = {
  title: "Reporte de ejemplo",
  description: "Reporte de historial de renta de ejemplo, verificado con CoDi.",
  robots: { index: false, follow: false },
};

export default function ReporteEjemplo() {
  return (
    <main className="simple-page">
      <div className="wrap">
        <p>
          <span className="soon">Próximamente</span>
        </p>
        <h1>Reporte de ejemplo</h1>
        <p>
          Aquí verás el reporte que recibe un prestamista cuando el inquilino comparte su historial: meses pagados con
          CoDi, fechas de pago y el puntaje de renta con su explicación.
        </p>
        <Link className="button primary" href="/">
          Volver al inicio
        </Link>
      </div>
    </main>
  );
}
