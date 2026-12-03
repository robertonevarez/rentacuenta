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

/** The promises under the hero, each one a fact the product keeps. */
const proofPoints = [
  { title: "Confirmado por el banco", text: "Cada pago CoDi queda con su rastro bancario." },
  { title: "Directo a la cuenta", text: "La renta llega a la CLABE del arrendador." },
  { title: "Puntaje de 0 a 100", text: "Ves qué lo forma y cómo sube mes con mes." },
  { title: "Tú decides", text: "Lo compartes con un enlace que puedes desactivar." },
];

const tenantSteps = [
  "Pagas con CoDi desde la app de tu banco: una solicitud a tu celular o un código QR.",
  "El banco confirma el pago y queda en tu historial.",
  "Ves tu puntaje de renta de 0 a 100 y qué lo forma.",
  "Lo compartes solo si quieres, con un enlace que dura 30 días y puedes desactivar.",
];

const questions = [
  {
    q: "¿Qué es CoDi?",
    a: "Es el sistema de cobros digitales de Banxico. El pago sale de la app de tu banco y llega en segundos a la cuenta de quien cobra, sin tarjeta ni efectivo.",
  },
  {
    q: "¿rentacuenta toca mi dinero?",
    a: "No. CoDi deposita cada pago directo en la cuenta del arrendador. rentacuenta solo registra que el banco lo confirmó.",
  },
  {
    q: "¿Quién puede ver mi historial?",
    a: "Nadie, hasta que tú lo compartes. El enlace dura 30 días, puedes desactivarlo cuando quieras y no muestra tu celular ni los datos de tu arrendador.",
  },
  {
    q: "¿El puntaje de renta es mi Buró?",
    a: "No. Es un modelo propio, basado solo en pagos confirmados con CoDi, para que un banco o una financiera vea cómo pagas la renta.",
  },
  {
    q: "¿Qué necesita el arrendador?",
    a: "Una cuenta en un banco con CoDi y su CLABE. La agrega una vez y desde ahí cobra cada mes.",
  },
];

const pad = (n: number) => String(n).padStart(2, "0");

export default function Home() {
  return (
    <>
      <SiteHeader nav />

      <main className="landing">
        <section className="hero">
          <HeroBackdrop />
          <div className="wrap">
            <div className="hero-grid">
              <div className="hero-copy">
                <h1>{PITCH}.</h1>
                <p className="lead">Cobra o paga la renta con CoDi, directo a la cuenta. El banco confirma cada pago.</p>
                <div className="actions">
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
          </div>
        </section>

        <div className="wrap">
          <ul className="proof" aria-label="Lo que garantiza rentacuenta">
            {proofPoints.map((point) => (
              <li key={point.title}>
                <strong>{point.title}</strong>
                <span>{point.text}</span>
              </li>
            ))}
          </ul>
        </div>

        <section className="section" aria-labelledby="problema">
          <div className="wrap">
            <div className="section-head split">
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

        <section className="section band" id="como-funciona" aria-labelledby="como-funciona-title">
          <div className="wrap">
            <div className="section-head split">
              <h2 id="como-funciona-title">Cómo funciona</h2>
              <p className="section-intro">
                Un pago, dos lados. El inquilino construye su historial y el arrendador cobra sin perseguir a nadie. El
                banco confirma cada pago con CoDi.
              </p>
            </div>

            <div className="blocks">
              <article className="block" id="inquilinos">
                <div className="block-head">
                  <SketchIcon name="house" />
                  <h3>Si eres inquilino</h3>
                </div>
                <ol className="steps">
                  {tenantSteps.map((step, index) => (
                    <li key={step}>
                      <span className="step-index" aria-hidden="true">
                        {pad(index + 1)}
                      </span>
                      <span>{step}</span>
                    </li>
                  ))}
                </ol>
              </article>

              <article className="block" id="arrendadores">
                <div className="block-head">
                  <SketchIcon name="building-2" />
                  <h3>Si eres arrendador</h3>
                </div>
                <ol className="steps">
                  <li>
                    <span className="step-index" aria-hidden="true">
                      01
                    </span>
                    <span>Agregas tu CLABE una vez.</span>
                  </li>
                  <li>
                    <span className="step-index" aria-hidden="true">
                      02
                    </span>
                    <span>
                      Con <strong>Cobrar ahora</strong> le llega al inquilino una solicitud de pago CoDi.
                    </span>
                  </li>
                  <li>
                    <span className="step-index" aria-hidden="true">
                      03
                    </span>
                    <span>La renta llega directo a tu cuenta.</span>
                  </li>
                  <li>
                    <span className="step-index" aria-hidden="true">
                      04
                    </span>
                    <span>
                      Ves en vivo quién ya pagó: <StatusText tone="paid">Pagado</StatusText>{" "}
                      <StatusText tone="pending">Pendiente</StatusText> <StatusText tone="late">Atrasado</StatusText>
                    </span>
                  </li>
                </ol>
              </article>
            </div>

            <p className="callout">
              <strong>rentacuenta nunca guarda tu dinero.</strong> CoDi deposita cada pago directo en la cuenta del
              arrendador.
            </p>
          </div>
        </section>

        <section className="section band" aria-labelledby="puntaje">
          <div className="wrap">
            <div className="score-grid">
              <div className="score-copy">
                <h2 id="puntaje">El puntaje de renta</h2>
                <p className="section-intro">
                  Cada mes que pagas con CoDi suma a un puntaje de 0 a 100. Lo compartes con un banco o una financiera
                  como un reporte, sin tu celular ni datos de tu arrendador.
                </p>
                <p className="note">
                  80 o más es Excelente y de 60 a 79 es Bueno. Solo cuentan los pagos con CoDi; un pago en efectivo
                  registrado a mano no cuenta.
                </p>
                <p className="note">
                  Es un modelo de demostración. No es un puntaje de Buró de Crédito ni una calificación oficial.
                </p>
                <div className="actions">
                  <Link className="button secondary" href="/r/ejemplo">
                    Ver el reporte de ejemplo
                  </Link>
                </div>
              </div>
              <ReportPreview report={SAMPLE_REPORT} />
            </div>
          </div>
        </section>

        <section className="section" aria-labelledby="por-que-ahora">
          <div className="wrap">
            <div className="section-head split">
              <h2 id="por-que-ahora">¿Por qué ahora?</h2>
              <div>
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
          </div>
        </section>

        <section className="section" id="preguntas" aria-labelledby="preguntas-title">
          <div className="wrap">
            <div className="section-head split">
              <h2 id="preguntas-title">Preguntas frecuentes</h2>
              <p className="section-intro">Lo que inquilinos y arrendadores nos preguntan antes de empezar.</p>
            </div>
            <div className="faq">
              {questions.map(({ q, a }) => (
                <details key={q}>
                  <summary>{q}</summary>
                  <p>{a}</p>
                </details>
              ))}
            </div>
          </div>
        </section>

        <section className="section closing" aria-labelledby="demo">
          <div className="wrap">
            <h2 id="demo" className="closing-title">
              Tu renta cuenta.
            </h2>
            <div className="placeholder">
              <p>
                Próximamente, el video de un cobro con CoDi y el enlace de TestFlight (iOS 26 o posterior). Entra con tu
                celular y el código 123456; durante el hackatón no enviamos SMS.
              </p>
            </div>
            <div className="actions">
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
