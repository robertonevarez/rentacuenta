import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";
import Home from "./page";

const html = renderToStaticMarkup(<Home />);

describe("landing page", () => {
  it("leads with what it does in Spanish, the ® set as a small mark", () => {
    expect(html).toContain('<h1>Cobra y paga la renta con CoDi<span class="reg">®</span>.</h1>');
  });

  it("uses no slogan: neither the old tagline nor the old pitch", () => {
    expect(html).not.toContain("Tu renta cuenta");
    expect(html).not.toContain("historial crediticio");
  });

  it("links to the sample report and the privacy notice", () => {
    expect(html).toContain('href="/r/ejemplo"');
    expect(html).toContain('href="/privacidad"');
  });

  it("explains the score as a demo model, not a credit score", () => {
    expect(html).toContain("modelo de demostración");
    expect(html).toContain("No es un puntaje de Buró de Crédito");
  });

  it("closes with an app entry point and explains invitation access", () => {
    const closing = html.slice(html.indexOf('<section class="section closing"'));
    expect(closing).toContain('<a class="button secondary" href="/app">Empezar en la web</a>');
    expect(closing).toContain("Entra con tu celular si tienes invitación.");
    expect(closing).toContain('<a class="button secondary" href="https://testflight.apple.com/join/EhExs3YV">');
    expect(html).not.toMatch(/Próximamente|123456|href="\/t\//);
  });

  it("makes the iPhone app the hero's primary CTA, with the web app beside it", () => {
    expect(html.match(/class="button primary"/g)).toHaveLength(1);
    expect(html).toContain(
      '<div class="actions"><a class="button primary" href="https://testflight.apple.com/join/EhExs3YV">Descargar para iPhone</a>' +
        '<a class="button secondary" href="/app">Empezar en la web</a></div>',
    );
    expect(html).toContain('<a class="button primary compact" href="https://testflight.apple.com/join/EhExs3YV">App iPhone</a>');
    expect(html).not.toMatch(/text-link|link-button/);
  });

  it("puts every action group's buttons in .actions as capsules, never text links", () => {
    const groups = [...html.matchAll(/<div class="actions[^"]*">(.*?)<\/div>/g)].map(([, inner]) => inner);
    expect(groups.length).toBeGreaterThanOrEqual(3);
    for (const inner of groups) {
      const links = [...inner.matchAll(/<a class="([^"]*)"/g)].map(([, cls]) => cls);
      expect(links.length, inner).toBeGreaterThan(0);
      expect(links.every((cls) => cls === "button primary" || cls === "button secondary"), inner).toBe(true);
    }
  });

  it("has no eyebrows: the hero opens with the pitch line", () => {
    expect(html).not.toContain("eyebrow");
    expect(html).not.toContain("Renta con CoDi® · Hackatón");
    expect(html).toContain('<div class="hero-copy"><h1>');
  });

  it("lays out the two Cómo funciona topics as flat blocks, not cards, each step numbered", () => {
    expect(html.match(/<article class="block" id="(inquilinos|arrendadores)">/g)).toHaveLength(2);
    expect(html).not.toMatch(/class="cards?"/);
    expect(html.match(/<span class="step-index" aria-hidden="true">0[1-4]<\/span>/g)).toHaveLength(8);
  });

  it("opens each landing section with a split, left-aligned header, editorial-style", () => {
    expect(html.match(/<div class="section-head split">/g)).toHaveLength(4);
    expect(html).not.toContain("centered");
  });

  it("links the landing's sections from the header, with a capsule to the web app", () => {
    const header = html.slice(0, html.indexOf("</header>"));
    for (const id of ["inquilinos", "arrendadores", "puntaje", "preguntas"]) {
      expect(header).toContain(`href="/#${id}"`);
      expect(html).toContain(`id="${id}"`);
    }
    expect(header).toContain('<a class="button secondary compact" href="/app">Entrar</a>');
  });

  it("states the four promises under the hero and answers the common questions in native disclosures", () => {
    expect(html.match(/<ul class="proof"[^>]*>(.*?)<\/ul>/)?.[1].match(/<li>/g)).toHaveLength(4);
    expect(html.match(/<details><summary>/g)).toHaveLength(5);
    expect(html).toContain("CoDi® deposita cada pago directo en la cuenta del arrendador.");
  });

  it("sets the score in the dark band and closes with a plain call to action", () => {
    const band = html.slice(html.indexOf('<section class="section band" aria-labelledby="puntaje"'));
    expect(band.indexOf("Vista previa del reporte de ejemplo")).toBeGreaterThan(0);
    expect(band.indexOf("Vista previa del reporte de ejemplo")).toBeLessThan(band.indexOf("</section>"));
    expect(html).toContain('<h2 id="demo" class="closing-title">Empieza con la renta de este mes.</h2>');
  });

  it("shows the preview's score as 83.0/100, as on iOS", () => {
    expect(html).toContain('83.0<span class="report-score-max">/100</span>');
  });

  it("names the Banxico date with its source", () => {
    expect(html).toContain("14 de diciembre de 2026");
    expect(html).toContain("Circulares 9/2026 y 10/2026");
  });

  it("explains the score parts once, in the report preview, with the backend labels", () => {
    expect(html).toContain("Vista previa del reporte de ejemplo");
    expect(html).toContain("83.0");
    expect(html).toContain("Excelente");
    for (const label of ["Pagos a tiempo", "Historial", "Racha actual", "Días de atraso"]) {
      expect(html.split(`<strong>${label}</strong>`)).toHaveLength(2);
    }
    expect(html).not.toContain("Antigüedad");
  });

  it("shows the demo cast in the hero's sample as an example", () => {
    expect(html).toContain('<p class="ledger-month">Ejemplo · Noviembre 2026</p>');
    expect(html).toContain("Ana López");
    expect(html).toContain("Depto 3");
    expect(html).toContain("$12,500");
    expect(html).toContain("cobrado de $37,300");
    expect(html).not.toContain(".00");
  });

  it("puts the drifting data backdrop behind the hero, hidden from assistive technology", () => {
    const hero = html.slice(html.indexOf('<section class="hero">'), html.indexOf('<ul class="proof"'));
    expect(hero.indexOf('<div class="hero-backdrop" aria-hidden="true">')).toBeGreaterThan(0);
    expect(hero.indexOf("hero-backdrop")).toBeLessThan(hero.indexOf('<div class="wrap">'));
    expect(hero.match(/class="hero-backdrop-row"/g)).toHaveLength(16);
  });

  it("server-renders the sample Cobros in its start state", () => {
    expect(html).toContain('aria-label="Ejemplo de la pantalla Cobros del arrendador"');
    expect(html).toContain('<span class="ledger-total-value" aria-hidden="true">$9,800</span>');
    expect(html).toContain('<span class="visually-hidden">$9,800</span>');
    expect(html).not.toContain("aria-live");
  });

  it("shows each sample status as a colored word starting the row's second level, never a badge", () => {
    expect(html).toContain(
      '<p class="ledger-detail"><span class="status-text late">Atrasado</span> · Casa Coyoacán</p>',
    );
    expect(html).toContain(
      '<p class="ledger-detail"><span class="status-swap"><span><span class="status-text pending">Pendiente</span></span>' +
        '<span aria-hidden="true"><span class="status-text paid">Pagado</span></span></span> · Depto 3</p>',
    );
    expect(html).toContain(
      'Ves en vivo quién ya pagó: <span class="status-text paid">Pagado</span> <span class="status-text pending">Pendiente</span> <span class="status-text late">Atrasado</span>',
    );
    expect(html).not.toContain("badge");
  });

  it("follows the copy rules: a CLABE is agregada, phones are celulares", () => {
    expect(html).toContain("Agregas tu CLABE");
    expect(html).not.toMatch(/registras tu clabe|teléfono/i);
  });

  it("describes how both roles get started in the app", () => {
    expect(html).toContain("invitas a tu arrendador");
    expect(html).toContain("Agregas tu CLABE, la propiedad y a tu inquilino");
    expect(html).toContain("Ves tu recibo en cuanto el banco confirma el pago");
  });

  it("states market figures only with their source from docs/competition.md", () => {
    for (const [figure, source] of [
      ["6.1 millones", "CONAVI con datos de la ENIGH 2024"],
      ["51.4%", "INEGI, ENVI 2020"],
      ["37.3%", "INEGI, ENIF 2024"],
    ]) {
      expect(html).toContain(figure);
      expect(html).toContain(source);
    }
    expect(html.replace(/href="[^"]*"/g, "").match(/\d+(\.\d+)?\s?%/g)).toEqual(["51.4%", "37.3%"]);
  });
});
