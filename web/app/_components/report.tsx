import type { ReactNode } from "react";
import { formatLongDate, formatMoney, formatPoints, formatShortDate, formatShortPeriod, plural } from "@/lib/format";
import type { Report, ScoreComponent, ScoreMonth, Tier } from "@/lib/types";
import { StatusText } from "./status-text";
import { UnavailableState } from "./unavailable";

/** One sentence per tier, impersonal, for the lender report and the landing preview. */
export const TIER_TEXT: Record<Tier, string> = {
  Excelente: "80 puntos o más: pagos de renta puntuales y constantes.",
  Bueno: "De 60 a 79 puntos: la mayoría de los pagos llegaron a tiempo.",
  "En construcción": "El historial todavía es corto (menos de 3 meses) o el puntaje es menor a 60.",
};

/**
 * The score as on iOS (ScoreHero): "83.0/100", the scale in sans on the number's baseline. Screen
 * readers get "83.0 de 100", since "/100" reads as a fraction.
 */
function ScoreNumber({ score }: { score: number | null }) {
  if (score === null) return <p className="report-score none">Sin puntaje</p>;
  const points = formatPoints(score);
  return (
    <p className="report-score">
      <span aria-hidden="true">
        {points}
        <span className="report-score-max">/100</span>
      </span>
      <span className="visually-hidden">{points} de 100</span>
    </p>
  );
}

/** A thin bar for points out of a maximum, drawn in SVG so no inline percentage is needed. */
function PointsBar({ points, maxPoints }: { points: number; maxPoints: number }) {
  return (
    <svg className="points-bar" viewBox={`0 0 ${maxPoints} 1`} preserveAspectRatio="none" aria-hidden="true">
      <rect className="points-bar-track" width={maxPoints} height="1" />
      <rect className="points-bar-fill" width={Math.min(points, maxPoints)} height="1" />
    </svg>
  );
}

export function ScoreComponents({
  components,
  notes,
}: {
  components: ScoreComponent[];
  /** Shorter lines by component, for the landing preview; the report keeps the backend's explanation. */
  notes?: Partial<Record<ScoreComponent["key"], string>>;
}) {
  return (
    <ul className="report-components">
      {components.map((c) => (
        <li key={c.key}>
          <div className="report-component-head">
            <strong>{c.label}</strong>
            <span className="report-component-points">
              {formatPoints(c.points)} de {c.maxPoints}
            </span>
          </div>
          <PointsBar points={c.points} maxPoints={c.maxPoints} />
          <p>{notes?.[c.key] ?? c.explanation}</p>
        </li>
      ))}
    </ul>
  );
}

function monthResult(month: ScoreMonth): { label: string; tone: "paid" | "pending" | "late" } {
  if (!month.paid) return { label: "Sin pagar", tone: "late" };
  if (month.onTime) return { label: "A tiempo", tone: "paid" };
  return { label: "Con atraso", tone: "pending" };
}

function paidLine(month: ScoreMonth): string {
  if (!month.paidDate) return "—";
  const date = formatShortDate(month.paidDate);
  return month.daysLate > 0 ? `${date} (${plural(month.daysLate, "día", "días")} después)` : date;
}

/** "Periodo: nov 2025 – nov 2026", from the oldest to the newest month listed. */
export function reportPeriod(months: ScoreMonth[]): string | null {
  if (months.length === 0) return null;
  const periods = months.map((m) => m.period).sort();
  const first = formatShortPeriod(periods[0]);
  const last = formatShortPeriod(periods[periods.length - 1]);
  return first === last ? `Periodo: ${first}` : `Periodo: ${first} – ${last}`;
}

/**
 * The months twice: a table for wide screens and print, and rows for phones, where five columns
 * don't fit. CSS shows one of them, so assistive tech only meets the visible one. A phone row is the
 * iOS row: the month with the amount trailing, then "Resultado · dates".
 */
function MonthsTable({ months }: { months: ScoreMonth[] }) {
  return (
    <>
      <table className="report-table">
        <thead>
          <tr>
            <th scope="col">Mes</th>
            <th scope="col">Vencía el</th>
            <th scope="col">Pagó el</th>
            <th scope="col">Resultado</th>
            <th scope="col" className="numeric">
              Monto
            </th>
          </tr>
        </thead>
        <tbody>
          {months.map((month) => {
            const result = monthResult(month);
            return (
              <tr key={month.period}>
                <th scope="row">{month.periodLabel}</th>
                <td>{formatShortDate(month.dueDate)}</td>
                <td>{paidLine(month)}</td>
                <td>
                  <StatusText tone={result.tone}>{result.label}</StatusText>
                </td>
                <td className="numeric amount">{formatMoney(month.amountCentavos)}</td>
              </tr>
            );
          })}
        </tbody>
      </table>
      <ul className="report-months">
        {months.map((month) => {
          const result = monthResult(month);
          return (
            <li key={month.period}>
              <div className="ledger-head">
                <strong>{month.periodLabel}</strong>
                <span className="amount">{formatMoney(month.amountCentavos)}</span>
              </div>
              <p className="ledger-detail">
                <StatusText tone={result.tone}>{result.label}</StatusText> ·{" "}
                <span>
                  Vencía el {formatShortDate(month.dueDate)}
                  {month.paidDate ? ` · Pagó el ${paidLine(month)}` : ""}
                </span>
              </p>
            </li>
          );
        })}
      </ul>
    </>
  );
}
/**
 * The lender report ("usted", formal, printable). It renders only what `reports.byToken` /
 * `reports.sample` return: never phones, the landlord, the unit or any id.
 */
export function ReportView({ report, sample = false, actions }: { report: Report; sample?: boolean; actions?: ReactNode }) {
  return (
    <article className="report">
      <header className="report-header">
        <h1>{report.tenantName}</h1>
        {sample ? null : <p className="report-kind">Reporte de historial de renta</p>}
        <p>
          {sample ? (
            <StatusText tone="neutral">Datos de ejemplo</StatusText>
          ) : (
            <StatusText tone="paid">{report.verifiedNote}</StatusText>
          )}
        </p>
        {sample ? (
          <p className="note">
            Este es un ejemplo con datos ficticios. Así ve un banco o una financiera el historial que un inquilino
            comparte desde rentacuenta.
          </p>
        ) : null}
      </header>

      <section className="report-summary" aria-label="Puntaje de renta">
        <ScoreNumber score={report.score} />
        <p className="report-tier">{report.tier}</p>
        <p className="report-tier-text">{TIER_TEXT[report.tier]}</p>
      </section>

      <dl className="report-stats">
        <div>
          <dt>Meses considerados</dt>
          <dd>{report.monthsCounted}</dd>
        </div>
        <div>
          <dt>Pagados a tiempo</dt>
          <dd>
            {report.onTimeMonths} de {report.monthsCounted}
          </dd>
        </div>
        <div>
          <dt>Racha actual</dt>
          <dd>{plural(report.streakMonths, "mes", "meses")}</dd>
        </div>
        <div>
          <dt>Días de atraso en total</dt>
          <dd>{report.totalDaysLate}</dd>
        </div>
      </dl>

      {report.components.length > 0 ? (
        <section className="report-section" aria-labelledby="componentes">
          <h2 id="componentes">Cómo se forma el puntaje</h2>
          <ScoreComponents components={report.components} />
        </section>
      ) : null}

      <section className="report-section" aria-labelledby="meses">
        <h2 id="meses">Pagos verificados</h2>
        {report.months.length > 0 ? (
          <>
            <p className="report-period">{reportPeriod(report.months)}</p>
            <MonthsTable months={report.months} />
          </>
        ) : (
          <p className="section-intro">Todavía no hay meses verificados con CoDi®.</p>
        )}
      </section>

      <section className="report-section report-meaning" aria-labelledby="significado">
        <h2 id="significado">Qué significa este reporte</h2>
        <p>
          El puntaje de renta va de 0 a 100 y resume cuatro aspectos de los pagos: cuántos llegaron a tiempo, cuánto
          historial hay, la racha actual de pagos puntuales y los días de atraso. Un pago cuenta a tiempo si llegó a más
          tardar 3 días después de la fecha límite. 80 o más es Excelente y de 60 a 79 es Bueno; con menos de 60 puntos,
          o menos de 3 meses de historial, aparece En construcción.
        </p>
        <p>
          Cada mes de este reporte se pagó con CoDi®, el sistema de cobros digitales de Banco de México: el banco confirmó
          el pago y rentacuenta registró esa confirmación. Los pagos que el arrendador registra a mano no aparecen ni
          cuentan.
        </p>
        <p>
          La persona compartió este reporte con su consentimiento. No incluye su celular, su dirección ni datos de su
          arrendador.
        </p>
        <p className="note">Es un modelo de demostración. No es un puntaje de Buró de Crédito ni una calificación oficial.</p>
      </section>

      <footer className="report-footer">
        <p>Generado el {formatLongDate(report.generatedDate)} con rentacuenta.</p>
        {actions}
      </footer>
    </article>
  );
}

/** The same page for unknown, revoked and expired links, so it never reveals which. */
export function ReportUnavailable() {
  return (
    <UnavailableState
      title="Este reporte no está disponible"
      body="Puede que el enlace haya vencido o se haya desactivado. Pida uno nuevo a quien se lo compartió."
    />
  );
}

/** The compact sample on the landing page, like the iOS Puntaje sample: score, tier, attribution and the four components. */
export function ReportPreview({ report }: { report: Report }) {
  return (
    <aside className="report-preview" aria-label="Vista previa del reporte de ejemplo">
      <ScoreNumber score={report.score} />
      <p className="report-tier">{report.tier}</p>
      <p className="report-preview-sub">
        Ejemplo: {report.tenantName} · {plural(report.monthsCounted, "mes verificado", "meses verificados")} con CoDi®
      </p>
      <ScoreComponents
        components={report.components}
        notes={{
          onTime: `${report.onTimeMonths} de ${report.monthsCounted} meses a tiempo.`,
          history: `${plural(report.monthsCounted, "mes", "meses")} de historial.`,
          streak: `${plural(report.streakMonths, "mes seguido", "meses seguidos")} a tiempo.`,
          avgLate: `${plural(report.totalDaysLate, "día", "días")} de atraso en total.`,
        }}
      />
    </aside>
  );
}
