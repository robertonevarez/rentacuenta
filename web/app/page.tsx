import Link from "next/link";
import { SAMPLE_REPORT } from "@/lib/sample-report";
import { PITCH } from "@/lib/site";
import { ReportPreview } from "./_components/report";
import { SiteFooter, SiteHeader } from "./site-chrome";

const sampleCharges = [
  { name: "Ana López", unit: "Depto 1", amount: "$12,500.00", status: "paid", label: "Pagado" },
  { name: "Luis Ortega", unit: "Depto 2", amount: "$12,500.00", status: "pending", label: "Pendiente" },
  { name: "Marta Ruiz", unit: "Depto 3", amount: "$12,500.00", status: "late", label: "Atrasado" },
];

const scoreParts = [
  { points: 40, title: "Pagar a tiempo", text: "Meses pagados dentro de los 3 días de tolerancia." },
  { points: 30, title: "Antigüedad", text: "Meses de historial, hasta 24." },
  { points: 20, title: "Racha actual", text: "Meses seguidos pagando a tiempo, hasta 12." },
  { points: 10, title: "Días de atraso", text: "Completo con 0 días de atraso en promedio, cero con 15 o más." },
];

export default function Home() {
  return (
    <>
      <SiteHeader />

      <main>
        <section className="hero">
          <div className="wrap">
            <div className="column centered">
              <p className="eyebrow">Renta con CoDi · Hackatón Nacional 2026</p>
              <h1>{PITCH}.</h1>
              <p className="lead">
                Cada pago con CoDi queda confirmado por el banco y se vuelve un historial y un puntaje de renta que el
                inquilino comparte con un banco o una financiera.
              </p>
              <div className="actions">
                <Link className="button primary" href="/r/ejemplo">
                  Ver el reporte de ejemplo
                </Link>
                <a className="text-link" href="#como-funciona">
                  Cómo funciona
                </a>
              </div>
            </div>

            <aside className="ledger" aria-label="Ejemplo de la pantalla Cobros del arrendador">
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
          <div className="wrap column centered">
            <h2 id="problema">El problema</h2>
            <p className="section-intro">
              Pagas la renta a tiempo durante años y, cuando pides un crédito, no cuenta. El efectivo o una
              transferencia suelta no dejan una prueba que un banco pueda verificar. Y el arrendador cobra por WhatsApp y
              revisa a mano su estado de cuenta.
            </p>
          </div>
        </section>

        <section className="section" aria-labelledby="como-funciona">
          <div className="wrap column">
            <div className="centered">
              <h2 id="como-funciona">Cómo funciona</h2>
              <p className="section-intro">Lo que importa es la prueba: el banco confirma cada pago a través de CoDi.</p>
            </div>

            <div className="cards">
              <article className="card">
                <h3>Si eres inquilino</h3>
                <ol className="steps">
                  <li>Pagas con CoDi desde la app de tu banco: una solicitud a tu celular o un código QR.</li>
                  <li>El banco confirma el pago y queda en tu historial.</li>
                  <li>Ves tu puntaje de renta de 0 a 100 y qué lo forma.</li>
                  <li>Lo compartes solo si quieres, con un enlace que vence en 30 días y que puedes revocar.</li>
                </ol>
              </article>

              <article className="card">
                <h3>Si eres arrendador</h3>
                <ol className="steps">
                  <li>Registras tu CLABE una vez.</li>
                  <li>
                    Con <strong>Cobrar ahora</strong> le llega al inquilino una solicitud de pago CoDi.
                  </li>
                  <li>La renta llega directo a tu cuenta.</li>
                  <li>
                    Ves en vivo quién ya pagó: <span className="badge paid">Pagado</span>{" "}
                    <span className="badge pending">Pendiente</span> <span className="badge late">Atrasado</span>
                  </li>
                </ol>
              </article>
            </div>

            <p className="callout centered">
              <strong>rentacuenta nunca guarda tu dinero.</strong> CoDi deposita cada pago directo en la cuenta del
              arrendador; solo registramos la confirmación.
            </p>
          </div>
        </section>

        <section className="section" aria-labelledby="puntaje">
          <div className="wrap column">
            <div className="centered">
              <h2 id="puntaje">El puntaje de renta</h2>
              <p className="section-intro">Un número de 0 a 100 que se explica solo:</p>
            </div>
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
            <p className="centered">
              <strong>80 o más</strong> es Excelente y <strong>60 a 79</strong> es Bueno. Con menos de 60, o menos de 3
              meses de historial, está En construcción. Solo cuentan los pagos confirmados con CoDi; un pago en
              efectivo registrado a mano aparece como &ldquo;sin CoDi&rdquo; y no cuenta.
            </p>
            <p className="note centered">
              Es un modelo de demostración. No es un puntaje de Buró de Crédito ni una calificación oficial.
            </p>
          </div>
        </section>

        <section className="section band" aria-labelledby="por-que-ahora">
          <div className="wrap column centered">
            <h2 id="por-que-ahora">¿Por qué ahora?</h2>
            <p>
              Las reglas de Banxico para pagar con el número de celular entran en vigor el{" "}
              <strong>14 de diciembre de 2026</strong>. Cobrar la renta con una solicitud al celular se vuelve normal, y
              cada pago deja un rastro bancario verificable.
            </p>
          </div>
        </section>

        <section className="section" aria-labelledby="demo">
          <div className="wrap column centered">
            <h2 id="demo">Mira la demo</h2>
            <div className="placeholder video" role="img" aria-label="Video de la demo, próximamente">
              <span className="soon">Próximamente</span>
              <p>Un cobro con CoDi de principio a fin, en vivo.</p>
            </div>
          </div>
        </section>

        <section className="section" aria-labelledby="app">
          <div className="wrap column centered">
            <h2 id="app">Prueba la app para iPhone</h2>
            <p>
              <span className="soon">Próximamente</span>
            </p>
            <p className="section-intro">
              Publicaremos aquí el enlace de TestFlight. Necesitas iOS 26 o posterior. Entra con tu celular y el código
              123456: mientras dura el hackatón no enviamos SMS.
            </p>
          </div>
        </section>

        <section className="section" aria-labelledby="reporte">
          <div className="wrap column centered">
            <h2 id="reporte">El reporte para bancos y financieras</h2>
            <p className="section-intro">
              Meses pagados, fechas y puntaje, sin teléfonos ni datos del arrendador. Así lo ve un banco o una financiera.
            </p>
            <ReportPreview report={SAMPLE_REPORT} />
            <div className="actions">
              <Link className="button primary" href="/r/ejemplo">
                Ver el reporte de ejemplo
              </Link>
            </div>
          </div>
        </section>
      </main>

      <SiteFooter />
    </>
  );
}
