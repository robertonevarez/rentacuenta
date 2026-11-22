import Link from "next/link";
import { formatMoney } from "@/lib/format";
import { SAMPLE_REPORT } from "@/lib/sample-report";
import { PITCH } from "@/lib/site";
import { ReportPreview } from "./_components/report";
import { StatusText } from "./_components/status-text";
import { SiteFooter, SiteHeader } from "./site-chrome";

/** Three of the demo rentals (docs/architecture.md, "Demo data as built"), paid first like the bar. */
const sampleCharges = [
  { name: "Luis Hernández", unit: "Depto 1", centavos: 980_000, status: "paid", label: "Pagado" },
  { name: "Ana López", unit: "Depto 3", centavos: 1_250_000, status: "pending", label: "Pendiente" },
  { name: "Jorge Ruiz", unit: "Casa Coyoacán", centavos: 1_500_000, status: "late", label: "Atrasado" },
] as const;

const sampleCollected = sampleCharges.filter((c) => c.status === "paid").reduce((sum, c) => sum + c.centavos, 0);
const sampleTotal = sampleCharges.reduce((sum, c) => sum + c.centavos, 0);

/** Figures and sources from docs/competition.md ("Market numbers"). */
const problemStats = [
  {
    figure: "6.1 millones",
    text: "de hogares en México rentan su vivienda.",
    source: "CONAVI con datos de la ENIGH 2024",
    href: "https://siesco.conavi.gob.mx/doc/analisis/2025/Principales_caracter%C3%ADsticas_de_las_viviendas_en_M%C3%A9xico.pdf",
  },
  {
    figure: "51.4%",
    text: "de quienes rentan lo hacen sobre todo porque no tienen acceso a crédito o dinero.",
    source: "INEGI, ENVI 2020",
    href: "https://www.inegi.org.mx/contenidos/saladeprensa/boletines/2021/envi/ENVI2020.pdf",
  },
  {
    figure: "37.3%",
    text: "de los adultos de 18 a 70 años tiene algún crédito formal.",
    source: "INEGI, ENIF 2024",
    href: "https://www.inegi.org.mx/contenidos/saladeprensa/boletines/2025/enif/ENIF2024_CP.pdf",
  },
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
              <p className="eyebrow">Ejemplo · Noviembre 2026</p>
              <p className="ledger-total">{formatMoney(sampleCollected)}</p>
              <p className="ledger-sub">cobrado de {formatMoney(sampleTotal)}</p>
              <div className="ledger-bar" aria-hidden="true">
                <span />
              </div>
              <ul className="ledger-rows">
                {sampleCharges.map((charge) => (
                  <li key={charge.unit}>
                    <div className="ledger-head">
                      <strong>{charge.name}</strong>
                      <span className="amount">{formatMoney(charge.centavos)}</span>
                    </div>
                    <p className="ledger-detail">
                      <StatusText tone={charge.status}>{charge.label}</StatusText> · {charge.unit}
                    </p>
                  </li>
                ))}
              </ul>
            </aside>
          </div>
        </section>

        <section className="section" aria-labelledby="problema">
          <div className="wrap column">
            <div className="centered">
              <h2 id="problema">El problema</h2>
              <p className="section-intro">
                Pagas la renta a tiempo durante años y, cuando pides un crédito, no cuenta. El efectivo o una
                transferencia suelta no dejan una prueba que un banco pueda verificar. Y el arrendador cobra por WhatsApp
                y revisa a mano su estado de cuenta.
              </p>
            </div>
            <ul className="stats">
              {problemStats.map((stat) => (
                <li key={stat.figure}>
                  <p className="stat-figure">{stat.figure}</p>
                  <p>{stat.text}</p>
                  <p className="stat-source">
                    Fuente: <a href={stat.href}>{stat.source}</a>
                  </p>
                </li>
              ))}
            </ul>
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
                  <li>Agregas tu CLABE una vez.</li>
                  <li>
                    Con <strong>Cobrar ahora</strong> le llega al inquilino una solicitud de pago CoDi.
                  </li>
                  <li>La renta llega directo a tu cuenta.</li>
                  <li>
                    Ves en vivo quién ya pagó: <StatusText tone="paid">Pagado</StatusText>{" "}
                    <StatusText tone="pending">Pendiente</StatusText> <StatusText tone="late">Atrasado</StatusText>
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
          <div className="wrap column centered">
            <h2 id="puntaje">El puntaje de renta</h2>
            <p className="section-intro">
              Un número de 0 a 100 que se explica solo. El inquilino lo comparte con un banco o una financiera como un
              reporte: meses pagados, fechas y puntaje, sin celulares ni datos del arrendador.
            </p>
            <ReportPreview report={SAMPLE_REPORT} />
            <p>
              <strong>80 o más</strong> es Excelente y <strong>60 a 79</strong> es Bueno. Con menos de 60, o menos de 3
              meses de historial, está En construcción. Solo cuentan los pagos confirmados con CoDi; un pago en
              efectivo registrado a mano aparece como &ldquo;sin CoDi&rdquo; y no cuenta.
            </p>
            <p className="note">
              Es un modelo de demostración. No es un puntaje de Buró de Crédito ni una calificación oficial.
            </p>
            <div className="actions">
              <Link className="button primary" href="/r/ejemplo">
                Ver el reporte de ejemplo
              </Link>
            </div>
          </div>
        </section>

        <section className="section band" aria-labelledby="por-que-ahora">
          <div className="wrap column centered">
            <h2 id="por-que-ahora">¿Por qué ahora?</h2>
            <p>
              El <strong>14 de diciembre de 2026</strong> entran en vigor las reglas de Banxico para que todos los bancos
              muestren igual las transferencias desde el celular, con un código QR para recibir. Pagar desde la app del
              banco será igual en todos los bancos, y cada pago con CoDi deja un rastro bancario verificable.
            </p>
            <p className="stat-source">
              Fuente: Banxico, Circulares 9/2026 y 10/2026, según{" "}
              <a href="https://www.informabtl.com/pagos-qr-mexico-14-diciembre-2026-pey-codi/">InformaBTL</a>
            </p>
          </div>
        </section>

        <section className="section" aria-labelledby="demo">
          <div className="wrap column centered">
            <h2 id="demo">La demo y la app para iPhone</h2>
            <div className="placeholder">
              <span className="soon">Próximamente</span>
              <p>
                Aquí publicaremos el video de un cobro con CoDi de principio a fin y el enlace de TestFlight (iOS 26 o
                posterior). Para entrar a la app usa tu celular y el código 123456: mientras dura el hackatón no enviamos
                SMS.
              </p>
            </div>
            <div className="actions">
              <Link className="text-link" href="/r/ejemplo">
                Mientras tanto, abre el reporte de ejemplo
              </Link>
            </div>
          </div>
        </section>
      </main>

      <SiteFooter />
    </>
  );
}
