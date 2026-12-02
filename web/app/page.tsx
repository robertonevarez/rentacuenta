import Link from "next/link";
import { SAMPLE_REPORT } from "@/lib/sample-report";
import { PITCH } from "@/lib/site";
import { HeroBackdrop } from "./_components/hero-backdrop";
import { ReportPreview } from "./_components/report";
import { SampleCobros } from "./_components/sample-cobros";
import { SketchIcon } from "./_components/sketch-icon";
import { StatusText } from "./_components/status-text";
import { SiteFooter, SiteHeader } from "./site-chrome";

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
          <HeroBackdrop />
          <div className="wrap">
            <div className="hero-copy centered">
              <h1>{PITCH}.</h1>
              <p className="lead">Cobra o paga la renta con CoDi, directo a la cuenta. El banco confirma cada pago.</p>
              <div className="actions centered">
                <Link className="button primary" href="/r/ejemplo">
                  Ver el reporte de ejemplo
                </Link>
                <a className="button secondary" href="#como-funciona">
                  Cómo funciona
                </a>
              </div>
            </div>

            <SampleCobros />
          </div>
        </section>

        <section className="section" aria-labelledby="problema">
          <div className="wrap">
            <div className="section-head centered">
              <h2 id="problema">El problema</h2>
              <p className="section-intro">
                Pagar la renta a tiempo por años no cuenta para un crédito: no queda una prueba que un banco pueda
                verificar. Y el arrendador cobra por WhatsApp y revisa su estado de cuenta a mano.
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

        <section className="section" id="como-funciona" aria-labelledby="como-funciona-title">
          <div className="wrap">
            <div className="section-head centered">
              <h2 id="como-funciona-title">Cómo funciona</h2>
              <p className="section-intro">El banco confirma cada pago con CoDi.</p>
            </div>

            <div className="blocks">
              <article className="block">
                <div className="block-head">
                  <SketchIcon name="smartphone" />
                  <h3>Si eres inquilino</h3>
                </div>
                <ol className="steps">
                  <li>Pagas con CoDi desde la app de tu banco: una solicitud a tu celular o un código QR.</li>
                  <li>El banco confirma el pago y queda en tu historial.</li>
                  <li>Ves tu puntaje de renta de 0 a 100 y qué lo forma.</li>
                  <li>Lo compartes solo si quieres, con un enlace que dura 30 días y puedes desactivar.</li>
                </ol>
              </article>

              <article className="block">
                <div className="block-head">
                  <SketchIcon name="landmark" />
                  <h3>Si eres arrendador</h3>
                </div>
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
              arrendador.
            </p>
          </div>
        </section>

        <section className="section" aria-labelledby="puntaje">
          <div className="wrap">
            <div className="section-head centered">
              <h2 id="puntaje">El puntaje de renta</h2>
              <p className="section-intro">
                Cada mes que pagas con CoDi suma a un puntaje de 0 a 100. Lo compartes con un banco o una financiera como
                un reporte, sin tu celular ni datos de tu arrendador.
              </p>
            </div>
            <ReportPreview report={SAMPLE_REPORT} />
            <div className="centered">
              <p className="note">
                80 o más es Excelente y de 60 a 79 es Bueno. Solo cuentan los pagos con CoDi; un pago en efectivo
                registrado a mano no cuenta.
              </p>
              <p className="note">
                Es un modelo de demostración. No es un puntaje de Buró de Crédito ni una calificación oficial.
              </p>
              <div className="actions centered">
                <Link className="button secondary" href="/r/ejemplo">
                  Ver el reporte de ejemplo
                </Link>
              </div>
            </div>
          </div>
        </section>

        <section className="section band" aria-labelledby="por-que-ahora">
          <div className="wrap">
            <div className="section-head centered">
              <h2 id="por-que-ahora">¿Por qué ahora?</h2>
              <p className="statement">
                El <strong>14 de diciembre de 2026</strong> entran en vigor las reglas de Banxico: todos los bancos
                mostrarán igual los pagos desde el celular, con un código QR para recibir. Cada pago con CoDi deja un
                rastro bancario verificable.
              </p>
              <p className="stat-source">
                Fuente: Banxico, Circulares 9/2026 y 10/2026, según{" "}
                <a href="https://www.informabtl.com/pagos-qr-mexico-14-diciembre-2026-pey-codi/">InformaBTL</a>
              </p>
            </div>
          </div>
        </section>

        <section className="section" aria-labelledby="demo">
          <div className="wrap">
            <div className="section-head centered">
              <h2 id="demo">La demo y la app para iPhone</h2>
            </div>
            <div className="placeholder centered">
              <p>
                Próximamente, el video de un cobro con CoDi y el enlace de TestFlight (iOS 26 o posterior). Entra con tu
                celular y el código 123456; durante el hackatón no enviamos SMS.
              </p>
            </div>
            <div className="actions centered">
              <Link className="button secondary" href="/r/ejemplo">
                Mientras tanto, abre el ejemplo
              </Link>
            </div>
          </div>
        </section>
      </main>

      <SiteFooter />
    </>
  );
}
