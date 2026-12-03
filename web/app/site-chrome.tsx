import Link from "next/link";
import { SITE_NAME } from "@/lib/site";

/** The landing's sections, linked from the header (wide screens) and the footer. */
const NAV = [
  { href: "/#inquilinos", label: "Inquilinos" },
  { href: "/#arrendadores", label: "Arrendadores" },
  { href: "/#puntaje", label: "Puntaje" },
  { href: "/#preguntas", label: "Preguntas" },
];

/**
 * The header: the wordmark at the leading edge. The landing (`nav`) adds its section links and a
 * quiet capsule to the sample report; pages behind a link keep only the wordmark, so nothing pulls
 * a tenant away from paying.
 */
export function SiteHeader({ nav = false, children }: { nav?: boolean; children?: React.ReactNode }) {
  return (
    <header className={nav ? "topbar sticky" : "topbar"}>
      <div className="wrap topbar-inner">
        <Link className="wordmark" href="/">
          {SITE_NAME}
        </Link>
        {nav ? (
          <nav className="topnav" aria-label="Secciones">
            <ul className="topnav-links">
              {NAV.map((item) => (
                <li key={item.href}>
                  <a href={item.href}>{item.label}</a>
                </li>
              ))}
            </ul>
            <Link className="button secondary compact" href="/r/ejemplo">
              Ver ejemplo
            </Link>
            <Link className="button secondary compact" href="/app/">
              Entrar
            </Link>
          </nav>
        ) : null}
        {children}
      </div>
    </header>
  );
}

export function SiteFooter() {
  return (
    <footer className="footer">
      <div className="wrap">
        <div className="footer-grid">
          <div className="footer-brand">
            <span className="footer-wordmark">{SITE_NAME}</span>
            <p>Tu renta cuenta. Cobros de renta con CoDi, directo a la cuenta, confirmados por el banco.</p>
          </div>
          <nav aria-label="Producto">
            <p className="footer-heading">Producto</p>
            <ul>
              <li>
                <Link href="/#como-funciona">Cómo funciona</Link>
              </li>
              <li>
                <Link href="/#puntaje">El puntaje de renta</Link>
              </li>
              <li>
                <Link href="/r/ejemplo">Reporte de ejemplo</Link>
              </li>
            </ul>
          </nav>
          <nav aria-label="Legal">
            <p className="footer-heading">Legal</p>
            <ul>
              <li>
                <Link href="/privacidad">Aviso de privacidad</Link>
              </li>
            </ul>
          </nav>
        </div>
        <p className="footer-base">© 2026 {SITE_NAME} · Hecho en México · Hackatón Nacional 2026</p>
      </div>
    </footer>
  );
}
