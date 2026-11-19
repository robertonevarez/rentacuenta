import Link from "next/link";
import { SITE_NAME } from "@/lib/site";

export function SiteHeader({ isHome = false }: { isHome?: boolean }) {
  return (
    <header className="topbar">
      <div className="wrap topbar-inner">
        {isHome ? (
          <span className="wordmark">{SITE_NAME}</span>
        ) : (
          <Link className="wordmark" href="/">
            {SITE_NAME}
          </Link>
        )}
        <Link className="topbar-link" href="/r/ejemplo">
          Reporte de ejemplo
        </Link>
      </div>
    </header>
  );
}

export function SiteFooter() {
  return (
    <footer className="footer">
      <div className="wrap footer-inner">
        <span>
          <span className="footer-wordmark">{SITE_NAME}</span> · Hackatón Nacional 2026
        </span>
        <Link href="/privacidad">Aviso de privacidad</Link>
      </div>
    </footer>
  );
}
