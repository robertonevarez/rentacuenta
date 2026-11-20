import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";
import { SAMPLE_REPORT } from "@/lib/sample-report";
import { ReportPreview, ReportUnavailable, ReportView } from "./report";

describe("ReportView", () => {
  const html = renderToStaticMarkup(<ReportView report={SAMPLE_REPORT} />);

  it("shows the sample as 83.0 Excelente, verified with CoDi", () => {
    expect(html).toContain("<h1>Ana López</h1>");
    expect(html).toMatch(/83\.0 <span class="report-score-max">de 100<\/span>/);
    expect(html).toContain('<p class="report-tier">Excelente</p>');
    expect(html).toContain("Verificado con CoDi");
  });

  it("explains the four components and the summary numbers", () => {
    for (const label of ["Pagos a tiempo", "Historial", "Racha actual", "Días de atraso"]) expect(html).toContain(label);
    expect(html).toContain("36.9");
    expect(html).toContain("12 de 13");
    expect(html).toContain("12 meses");
  });

  it("lists every counted month with dates and amounts", () => {
    expect(html.match(/<tr>/g)).toHaveLength(14);
    expect(html).toContain("noviembre 2025");
    expect(html).toContain("5 nov (4 días después)");
    expect(html).toContain("Con atraso");
    expect(html).toContain("$12,500");
    expect(html).toContain("Generado el 20 de noviembre de 2026");
  });

  it("says what the score means, formally, and that it is not a credit bureau score", () => {
    expect(html).toContain("Qué significa este reporte");
    expect(html).toContain("CoDi");
    expect(html).toContain("No es un puntaje de Buró de Crédito");
  });

  it("labels the sample as an example only when asked", () => {
    expect(html).not.toContain("datos ficticios");
    const sample = renderToStaticMarkup(<ReportView report={SAMPLE_REPORT} sample />);
    expect(sample).toContain("Reporte de ejemplo");
    expect(sample).toContain("datos ficticios");
  });

  it("handles a report without a score", () => {
    const empty = renderToStaticMarkup(
      <ReportView
        report={{ ...SAMPLE_REPORT, score: null, tier: "En construcción", components: [], months: [], monthsCounted: 0 }}
      />,
    );
    expect(empty).toContain("Sin puntaje");
    expect(empty).toContain("En construcción");
    expect(empty).not.toContain("Cómo se forma el puntaje");
  });
});

describe("ReportUnavailable", () => {
  it("is one generic message with no details", () => {
    const html = renderToStaticMarkup(<ReportUnavailable />);
    expect(html).toContain("Este reporte no está disponible");
    expect(html).not.toMatch(/revoc|desconocid/i);
  });
});

describe("ReportPreview", () => {
  it("shows the score, tier and months", () => {
    const html = renderToStaticMarkup(<ReportPreview report={SAMPLE_REPORT} />);
    expect(html).toContain("83.0");
    expect(html).toContain("Excelente");
    expect(html).toContain("13 meses verificados con CoDi");
  });
});
