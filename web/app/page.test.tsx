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

  it("marks unfinished pieces as Próximamente and names the Banxico date", () => {
    expect(html.match(/Próximamente/g)?.length ?? 0).toBeGreaterThanOrEqual(2);
    expect(html).toContain("14 de diciembre de 2026");
  });

  it("previews the sample report card", () => {
    expect(html).toContain("Vista previa del reporte de ejemplo");
    expect(html).toContain("83.0");
    expect(html).toContain("Excelente");
  });

  it("follows the copy rules: a CLABE is agregada, phones are celulares", () => {
    expect(html).toContain("Agregas tu CLABE");
    expect(html).not.toMatch(/registras tu clabe|teléfono/i);
  });

  it("states no market statistics", () => {
    expect(html).not.toMatch(/\d+(\.\d+)?\s?%|millones/i);
  });
});
