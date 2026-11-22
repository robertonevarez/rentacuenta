import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";
import Home from "./page";

const html = renderToStaticMarkup(<Home />);

describe("landing page", () => {
  it("leads with the pitch line in Spanish", () => {
    expect(html).toContain("<h1>Tu renta ya es tu historial crediticio.</h1>");
  });

  it("links to the sample report and the privacy notice", () => {
    expect(html).toContain('href="/r/ejemplo"');
    expect(html).toContain('href="/privacidad"');
  });

  it("explains the score as a demo model, not a credit score", () => {
    expect(html).toContain("modelo de demostración");
    expect(html).toContain("No es un puntaje de Buró de Crédito");
  });

  it("has one Próximamente placeholder, with the sample report meanwhile", () => {
    expect(html.match(/Próximamente/g)).toHaveLength(1);
    expect(html).toContain("Mientras tanto, abre el reporte de ejemplo");
    expect(html).not.toMatch(/href="\/t\//);
  });

  it("names the Banxico date with its source", () => {
    expect(html).toContain("14 de diciembre de 2026");
    expect(html).toContain("Circulares 9/2026 y 10/2026");
  });

  it("explains the score parts once, in the report card, with the backend labels", () => {
    expect(html).toContain("Vista previa del reporte de ejemplo");
    expect(html).toContain("83.0");
    expect(html).toContain("Excelente");
    for (const label of ["Pagos a tiempo", "Historial", "Racha actual", "Días de atraso"]) {
      expect(html.split(`<strong>${label}</strong>`)).toHaveLength(2);
    }
    expect(html).not.toContain("Antigüedad");
  });

  it("shows the demo cast on the hero card as an example", () => {
    expect(html).toContain("Ejemplo · Noviembre 2026");
    expect(html).toContain("Ana López");
    expect(html).toContain("Depto 3");
    expect(html).toContain("$12,500");
    expect(html).toContain("cobrado de $37,300");
    expect(html).not.toContain(".00");
  });

  it("puts the drifting data backdrop behind the hero, hidden from assistive technology", () => {
    const hero = html.slice(html.indexOf('<section class="hero">'), html.indexOf('<section class="section"'));
    expect(hero.indexOf('<div class="hero-backdrop" aria-hidden="true">')).toBeGreaterThan(0);
    expect(hero.indexOf("hero-backdrop")).toBeLessThan(hero.indexOf('<div class="wrap">'));
    expect(hero.match(/class="hero-backdrop-row"/g)).toHaveLength(16);
  });

  it("server-renders the sample Cobros card in its start state", () => {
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
