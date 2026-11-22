import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";
import { SAMPLE_REPORT } from "@/lib/sample-report";
import { ReportPreview, ReportUnavailable, ReportView, reportPeriod } from "./report";

describe("ReportView", () => {
  const html = renderToStaticMarkup(<ReportView report={SAMPLE_REPORT} />);

  it("shows the sample as 83.0 Excelente, verified with CoDi", () => {
    expect(html).toContain('<h1>Ana López</h1><p class="report-kind">Reporte de historial de renta</p>');
    expect(html).toMatch(/83\.0 <span class="report-score-max">de 100<\/span>/);
    expect(html).toContain('<p class="report-tier">Excelente</p>');
    expect(html).toContain('<span class="status-text paid">Verificado con CoDi');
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

  it("names the columns without tú or usted and calls the due date fecha límite", () => {
    expect(html).toContain('<th scope="col">Vencía el</th>');
    expect(html).toContain('<th scope="col">Pagó el</th>');
    expect(html).not.toMatch(/Fecha de pago<|Pagado el/);
    expect(html).toContain("3 días después de la fecha límite");
  });

  it("also lists each month as stacked levels for phones: month, amount, then the result word and the dates", () => {
    const rows = html.match(/<li><strong class="report-month-title">/g) ?? [];
    expect(rows).toHaveLength(13);
    expect(html).toContain(
      '<strong class="report-month-title">noviembre 2025</strong><p class="report-month-amount amount">$12,500</p>' +
        '<p class="report-month-detail"><span class="status-text pending">Con atraso</span> · ' +
        "<span>Vencía el 1 nov · Pagó el 5 nov (4 días después)</span></p>",
    );
  });

  it("shows each month's result in the table as a colored word, not a badge", () => {
    expect(html).toContain('<td><span class="status-text pending">Con atraso</span></td>');
    expect(html).toContain('<td><span class="status-text paid">A tiempo</span></td>');
    expect(html).not.toContain("badge");
  });

  it("shows the period from the oldest to the newest month", () => {
    expect(html).toContain("Periodo: nov 2025 – nov 2026");
    expect(reportPeriod([])).toBeNull();
    expect(reportPeriod(SAMPLE_REPORT.months.slice(0, 1))).toBe("Periodo: nov 2026");
  });

  it("leaves the paid date out of a stacked row for an unpaid month", () => {
    const unpaid = { ...SAMPLE_REPORT.months[0], paid: false, onTime: false, paidDate: undefined, daysLate: 15 };
    const out = renderToStaticMarkup(<ReportView report={{ ...SAMPLE_REPORT, months: [unpaid] }} />);
    expect(out).toContain('<span class="status-text late">Sin pagar</span>');
    expect(out).toMatch(/<span>Vencía el 1 nov<\/span>/);
  });

  it("says what the score means, formally, and that it is not a credit bureau score", () => {
    expect(html).toContain("Qué significa este reporte");
    expect(html).toContain("CoDi");
    expect(html).toContain("No es un puntaje de Buró de Crédito");
  });

  it("labels the sample as an example only when asked, in neutral status text, with the note under the name", () => {
    expect(html).not.toContain("datos ficticios");
    expect(html).not.toContain("Datos de ejemplo");
    const sample = renderToStaticMarkup(<ReportView report={SAMPLE_REPORT} sample />);
    expect(sample).toContain('<span class="status-text neutral">Datos de ejemplo</span>');
    expect(sample).not.toContain("Reporte de historial de renta");
    expect(sample).not.toContain("Verificado con CoDi");
    const header = sample.slice(0, sample.indexOf("</header>"));
    expect(header).toContain("datos ficticios");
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
    expect(html).toContain("Ejemplo: Ana López · 13 meses verificados con CoDi");
  });
});

describe("eyebrows", () => {
  it("are gone from the report and the preview", () => {
    for (const out of [
      renderToStaticMarkup(<ReportView report={SAMPLE_REPORT} />),
      renderToStaticMarkup(<ReportView report={SAMPLE_REPORT} sample />),
      renderToStaticMarkup(<ReportPreview report={SAMPLE_REPORT} />),
    ]) {
      expect(out).not.toContain("eyebrow");
    }
  });
});
