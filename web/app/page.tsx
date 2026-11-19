import Link from "next/link";
import { PITCH } from "@/lib/site";
import { SiteFooter, SiteHeader } from "./site-chrome";

const sampleCharges = [
  { name: "Ana López", unit: "Depto 1", amount: "$12,500.00", status: "paid", label: "Pagado" },
  { name: "Luis Ortega", unit: "Depto 2", amount: "$12,500.00", status: "pending", label: "Pendiente" },
  { name: "Marta Ruiz", unit: "Depto 3", amount: "$12,500.00", status: "late", label: "Atrasado" },
];

const scoreParts = [
  { points: 40, title: "Pagar a tiempo", text: "Qué parte de tus meses pagaste a más tardar 3 días después del día de pago." },
  { points: 30, title: "Antigüedad", text: "Cuántos meses de historial tienes, hasta 24." },
  { points: 20, title: "Racha actual", text: "Cuántos meses seguidos llevas pagando a tiempo, hasta 12." },
  { points: 10, title: "Días de atraso", text: "Tu promedio de días de atraso: completo con 0 días, cero con 15 o más." },
];

export default function Home() {
  return (
    <>
      <SiteHeader isHome />

      <main>
        <section className="hero">
          <div className="wrap hero-grid">
            <div>
              <p className="eyebrow">Renta con CoDi · Hackatón Nacional 2026</p>
              <h1>{PITCH}.</h1>
              <p className="lead">
                Cada pago de renta con CoDi queda confirmado por el banco. rentacuenta lo convierte en un historial y en
                un puntaje de renta que el inquilino puede compartir con quien le preste.
              </p>
              <div className="actions">
                <Link className="button primary" href="/r/ejemplo">
                  Ver el reporte de ejemplo
                </Link>
                <a className="button secondary" href="#como-funciona">
                  Cómo funciona
                </a>
              </div>
            </div>

            <aside className="ledger" aria-label="Ejemplo de la pantalla Cobros del casero">
              <p className="eyebrow">Noviembre 2026</p>
              <p className="ledger-total">$12,500.00</p>
              <p className="ledger-sub">cobrado de $37,500.00</p>
              <div className="ledger-bar" aria-hidden="true">
                <span />
              </div>
              <ul className="ledger-rows">
                {sampleCharges.map((charge) => (
                  <li key={charge.unit}>
                    <span className="ledger-who">
                      <strong>{charge.name}</strong>
                      <span>{charge.unit}</span>
                    </span>
                    <span className="ledger-what">
                      <span className="amount">{charge.amount}</span>
                      <span className={`badge ${charge.status}`}>{charge.label}</span>
                    </span>
                  </li>
                ))}
              </ul>
            </aside>
          </div>
        </section>

        <section className="section" aria-labelledby="problema">
          <div className="wrap">
            <h2 id="problema">El problema</h2>
            <p>
              Puedes pagar la renta puntualmente durante años y, cuando pides un crédito, no cuenta para nada. Un pago
              en efectivo o una transferencia suelta no deja una prueba que un prestamista pueda verificar.
            </p>
            <p>
              Del otro lado, el casero cobra mes a mes por mensaje, revisa su banco a mano y no tiene un registro claro
              de quién pagó y cuándo.
            </p>
          </div>
        </section>

        <section className="section" aria-labelledby="como-funciona">
          <div className="wrap">
            <h2 id="como-funciona">Cómo funciona</h2>
            <p className="section-intro">
              Lo que importa no es mover el dinero, es la prueba: cada pago queda confirmado por el banco a través de
              CoDi.
            </p>

            <div className="cards">
              <article className="card">
                <h3>Si eres inquilino</h3>
                <ol className="steps">
                  <li>Pagas desde tu app bancaria con CoDi: una solicitud a tu celular o un código QR.</li>
                  <li>El banco confirma el pago y queda en tu historial de renta.</li>
                  <li>Ves tu puntaje de renta de 0 a 100 y qué lo forma.</li>
                  <li>
                    Lo compartes con un prestamista sólo si tú quieres: un enlace que caduca en 30 días y que puedes
                    revocar.
                  </li>
                </ol>
              </article>

              <article className="card">
                <h3>Si eres casero</h3>
                <ol className="steps">
                  <li>Registras tu CLABE una vez.</li>
                  <li>
                    Con <strong>Cobrar ahora</strong> le llega al inquilino una solicitud de pago CoDi a su celular.
                  </li>
                  <li>La renta llega directo a tu cuenta bancaria.</li>
                  <li>
                    Ves en vivo quién ya pagó: <span className="badge paid">Pagado</span>{" "}
                    <span className="badge pending">Pendiente</span> <span className="badge late">Atrasado</span>
                  </li>
                </ol>
              </article>
            </div>

            <div className="callout">
              <strong>rentacuenta nunca guarda tu dinero.</strong> CoDi liquida cada pago directamente en la cuenta
              bancaria del casero. Nosotros sólo registramos la confirmación.
            </div>
          </div>
        </section>

        <section className="section" aria-labelledby="puntaje">
          <div className="wrap">
            <h2 id="puntaje">El puntaje de renta</h2>
            <p className="section-intro">
              Un número de 0 a 100 que se explica solo. Cada punto viene de una regla que puedes ver:
            </p>
            <ul className="score-parts">
              {scoreParts.map((part) => (
                <li key={part.title}>
                  <span className="points">{part.points}</span>
                  <div>
                    <strong>{part.title}</strong>
                    <p>{part.text}</p>
                  </div>
                </li>
              ))}
            </ul>
            <p>
              <strong>80 o más</strong> es Excelente, <strong>60 a 79</strong> es Bueno. Con menos de 60, o con menos de
              3 meses de historial, el puntaje está En construcción.
            </p>
            <p>
              Sólo cuentan los pagos confirmados con CoDi. Si el casero registra a mano un pago en efectivo, aparece
              como &ldquo;declarado&rdquo; y no cuenta.
            </p>
            <p className="note">
              Es un modelo de demostración. No es un puntaje de buró de crédito ni una calificación oficial.
            </p>
          </div>
        </section>

        <section className="section band" aria-labelledby="por-que-ahora">
          <div className="wrap">
            <h2 id="por-que-ahora">¿Por qué ahora?</h2>
            <p>
              Las reglas de Banxico para pagar con el número de celular entran en vigor el{" "}
              <strong>14 de diciembre de 2026</strong>. Cobrar la renta con una solicitud al celular deja de ser algo
              raro, y cada uno de esos pagos deja un rastro bancario que se puede verificar.
            </p>
          </div>
        </section>

        <section className="section" aria-labelledby="demo">
          <div className="wrap">
            <h2 id="demo">Mira la demo</h2>
            <div className="placeholder video" role="img" aria-label="Video de la demo, próximamente">
              <span className="soon">Próximamente</span>
              <p>Aquí estará el video de la demo en vivo: un cobro con CoDi de principio a fin.</p>
            </div>
          </div>
        </section>

        <section className="section" aria-labelledby="app">
          <div className="wrap">
            <h2 id="app">Prueba la app para iPhone</h2>
            <p>
              <span className="soon">Próximamente</span> Publicaremos aquí el enlace de TestFlight.
            </p>
            <ol className="steps">
              <li>Instala TestFlight desde la App Store en tu iPhone (iOS 26 o posterior).</li>
              <li>Abre el enlace de invitación de rentacuenta desde tu iPhone.</li>
              <li>Instala la app y entra con tu número de celular y un PIN de 6 dígitos.</li>
            </ol>
          </div>
        </section>

        <section className="section" aria-labelledby="reporte">
          <div className="wrap">
            <h2 id="reporte">El reporte para prestamistas</h2>
            <p>
              Así ve un prestamista el historial que el inquilino decide compartir: meses pagados, fechas y puntaje,
              sin teléfonos ni datos del casero.
            </p>
            <Link className="button primary" href="/r/ejemplo">
              Ver el reporte de ejemplo
            </Link>
          </div>
        </section>
      </main>

      <SiteFooter />
    </>
  );
}
