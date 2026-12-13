"use client";

import { useState } from "react";
import { ReportView, ScoreComponents } from "../_components/report";
import type { MyScore, ShareLinkItem } from "@/lib/app-types";
import type { Report } from "@/lib/types";
import { formatPoints, formatShortDate, plural } from "@/lib/format";
import { usePolledQuery } from "@/lib/use-polled-query";
import { useApp, useQuery } from "./app-context";
import { ScoreTrendChart } from "./score-chart";
import { ActionRow, BottomBar, CopyRow, ErrorLine, Help, Input, LeadingHeader, LoadError, Loading, NavRow, Primary, QuestionFlow, Rows, Screen, SectionTitle, Sheet, StatusRow, useAction } from "./ui";

/** ScoreHero: the score and its scale on one line, then the tier. */
function ScoreHero({ score, tier, eyebrow, footnote }: { score: number; tier: string; eyebrow?: string; footnote?: string }) {
  return (
    <div className="app-score">
      {eyebrow ? <p className="ledger-month">{eyebrow}</p> : null}
      <p className="report-score">
        <span aria-hidden="true">
          {formatPoints(score)}
          <span className="report-score-max">/100</span>
        </span>
        <span className="visually-hidden">{formatPoints(score)} de 100</span>
      </p>
      <p className="app-tier">{tier}</p>
      {footnote ? <p className="note">{footnote}</p> : null}
    </div>
  );
}

/** Puntaje: the number and its tier, how it changed, then a few plain rows and at most one primary button. */
export function Puntaje() {
  const { push, base } = useApp();
  const { data, error } = useQuery<MyScore>("score:mine");
  const { data: links } = useQuery<ShareLinkItem[]>("shareLinks:listMine");
  const { data: sample } = usePolledQuery<Report>("reports:sample", {}, base);
  if (!data) return <Screen title="Puntaje">{error ? <LoadError error={error} /> : <Loading />}</Screen>;
  const activeLinks = (links ?? []).filter((l) => l.status === "active").length;

  const calc = <NavRow label="Cómo se calcula" onClick={() => push({ kind: "calc" })} />;
  const sampleRow = sample && sample.status === "ok" ? <NavRow label="Lo que ve el banco" onClick={() => push({ kind: "report", sample: true })} /> : null;

  // Someone who pays no rent: the sample, so they can see what a score is.
  if (!data.hasRentals) {
    return (
      <Screen title="Puntaje">
        <div className="score-section">
          <LeadingHeader title="Tu renta puede ser tu historial" message="Cada mes que pagas con CoDi® suma a un puntaje de 0 a 100 que puedes compartir con un banco o una financiera." />
          {sample && sample.status === "ok" && sample.score !== null ? (
            <ScoreHero eyebrow="Ejemplo" score={sample.score} tier={sample.tier} footnote={`${sample.tenantName} · ${sample.monthsCounted} meses verificados con CoDi®`} />
          ) : null}
        </div>
        <Rows>
          {sampleRow}
          {calc}
        </Rows>
        <BottomBar>
          <Primary onClick={() => push({ kind: "inviteLandlord" })}>Pago una renta</Primary>
        </BottomBar>
      </Screen>
    );
  }

  // Rentals but no counted month yet.
  if (data.score === null) {
    return (
      <Screen title="Puntaje">
        <div className="score-section">
          <LeadingHeader title="En construcción" message="Tu primer pago a tiempo abre tu puntaje." />
        </div>
        <Rows>
          {calc}
          {sampleRow}
        </Rows>
      </Screen>
    );
  }

  return (
    <Screen title="Puntaje">
      <div className="score-section">
        <ScoreHero score={data.score} tier={data.tier} />
      </div>
      <ScoreTrendChart history={data.history} />
      <Rows>
        <NavRow label="Lo que ve el banco" onClick={() => push({ kind: "report" })} />
        {calc}
        {(links ?? []).length > 0 ? <NavRow label="Enlaces" value={activeLinks > 0 ? `${activeLinks} ${activeLinks === 1 ? "activo" : "activos"}` : "Ninguno activo"} onClick={() => push({ kind: "share" })} /> : null}
      </Rows>
      <BottomBar>
        <Primary onClick={() => push({ kind: "newShare" })}>Compartir mi puntaje</Primary>
      </BottomBar>
    </Screen>
  );
}

/** The lender report as a bank will see it at /r/<token>: the person's own, built from their score (nothing is shared until they make a link), or the sample. */
export function ReportScreen({ sample = false }: { sample?: boolean }) {
  const { me, today, base } = useApp();
  const { data, error } = useQuery<MyScore>("score:mine", sample ? "skip" : {});
  const { data: example, error: exampleError } = usePolledQuery<Report>("reports:sample", sample ? {} : "skip", base);
  const title = sample ? "Reporte de ejemplo" : "Lo que ve el banco";
  const report: Report | null = sample
    ? example && example.status === "ok" ? example : null
    : data && me
      ? {
          status: "ok",
          tenantName: me.user.name,
          score: data.score,
          tier: data.tier as Report["tier"],
          monthsCounted: data.monthsCounted,
          onTimeMonths: data.onTimeMonths,
          streakMonths: data.streakMonths,
          totalDaysLate: data.totalDaysLate,
          components: data.components,
          months: data.months,
          verifiedNote: "Verificado con CoDi®",
          generatedAt: 0,
          generatedDate: today,
        }
      : null;
  return (
    <Screen title={title} back>
      {!report ? (
        error || exampleError ? <LoadError error={error ?? exampleError} /> : <Loading />
      ) : (
        <>
          {sample ? null : <p className="help">Vista previa. Así verá tu reporte un banco o una financiera cuando le mandes un enlace. No se comparte nada hasta que crees uno.</p>}
          <div className="app-report">
            <ReportView report={report} sample={sample} />
          </div>
        </>
      )}
    </Screen>
  );
}
/** "Cómo se calcula": four parts add up to a score of 0 to 100, and the verified months behind it. */
export function CalcScreen() {
  const { data, error } = useQuery<MyScore>("score:mine");
  if (!data) return <Screen title="Cómo se calcula" back>{error ? <LoadError error={error} /> : <Loading />}</Screen>;
  return (
    <Screen title="Cómo se calcula" lead="Cuatro partes suman un puntaje de 0 a 100." back>
      {data.components.length > 0 ? <ScoreComponents components={data.components} /> : null}
      <p className="help">80 o más es Excelente y de 60 a 79 es Bueno. Debajo de 60 es En construcción.</p>
      {data.months.length > 0 ? (
        <>
          <SectionTitle>Pagos verificados</SectionTitle>
          <Rows>
            {data.months.map((m) => (
              <StatusRow
                key={m.period}
                title={m.periodLabel.charAt(0).toUpperCase() + m.periodLabel.slice(1)}
                status={!m.paid ? "Sin pagar" : m.onTime ? "A tiempo" : "Con atraso"}
                tone={!m.paid ? "late" : m.onTime ? "paid" : "pending"}
                detail={`${m.paidDate ? `Pagó el ${formatShortDate(m.paidDate)}` : `Vencía el ${formatShortDate(m.dueDate)}`}${m.daysLate > 0 ? ` (${plural(m.daysLate, "día", "días")} después)` : ""}`}
              />
            ))}
          </Rows>
        </>
      ) : null}
    </Screen>
  );
}

/** "Enlaces": the lender links you made, each with its status, copy and switch off. */
export function ShareScreen() {
  const { api, push } = useApp();
  const { data: links, error } = useQuery<ShareLinkItem[]>("shareLinks:listMine");
  const revoke = useAction();
  return (
    <Screen title="Enlaces" lead="Quien recibe un enlace ve tu puntaje y tus meses pagados, sin tu celular, CLABE ni dirección." back>
      {!links ? error ? <LoadError error={error} /> : <Loading /> : links.length === 0 ? (
        <Help>Todavía no has creado enlaces.</Help>
      ) : (
        links.map((l) => (
          <Rows key={l._id}>
            <StatusRow
              title={l.label || "Enlace"}
              status={l.status === "active" ? "Activo" : l.status === "expired" ? "Vencido" : "Desactivado"}
              tone={l.status === "active" ? "paid" : "neutral"}
              detail={`${l.status === "revoked" ? "" : `${l.status === "expired" ? "Venció" : "Vence"} el ${formatShortDate(new Date(l.expiresAt).toISOString().slice(0, 10))} · `}${l.viewCount === 0 ? "Sin vistas" : plural(l.viewCount, "vista", "vistas")}`}
            />
            {l.status === "active" ? (
              <>
                <CopyRow text={l.url} />
                <ActionRow destructive label="Desactivar" disabled={revoke.working} onClick={() => revoke.run(() => api("shareLinks:revoke", { shareLinkId: l._id }))} />
              </>
            ) : null}
          </Rows>
        ))
      )}
      <ErrorLine message={revoke.error} />
      <BottomBar>
        <Primary onClick={() => push({ kind: "newShare" })}>Crear enlace</Primary>
      </BottomBar>
    </Screen>
  );
}

/** A new lender link, as a sheet: an optional name, then the consent with an explicit "Acepto", then the link. */
export function NewShareScreen() {
  const { api, pop } = useApp();
  const { data: consent, error: consentError } = useQuery<{ version: string; text: string }>("shareLinks:consent", {});
  const [label, setLabel] = useState("");
  const [agreed, setAgreed] = useState(false);
  const [created, setCreated] = useState<{ url: string; expiresAt: number } | null>(null);
  const { working, error, code, run } = useAction();
  if (created) {
    return (
      <Sheet onClose={pop}>
        <div className="question-head">
          <h1>Enlace listo</h1>
          <p>Mándalo al banco o a la financiera. Vence el {formatShortDate(new Date(created.expiresAt).toISOString().slice(0, 10))} y lo puedes desactivar cuando quieras.</p>
        </div>
        <p className="app-link">{created.url}</p>
        <Rows>
          <CopyRow text={created.url} />
        </Rows>
        <BottomBar>
          <Primary onClick={pop}>Listo</Primary>
        </BottomBar>
      </Sheet>
    );
  }
  if (!consent) {
    return (
      <Sheet onClose={pop}>
        {consentError ? <LoadError error={consentError} /> : <Loading />}
      </Sheet>
    );
  }
  return (
    <QuestionFlow
      action="Crear enlace"
      working={working}
      error={error}
      errorCode={code}
      onFinish={() => {
        void run(async () => setCreated(await api<{ url: string; expiresAt: number }>("shareLinks:create", { consent: true, ...(label.trim() ? { label: label.trim() } : {}) })));
      }}
      questions={[
        { id: "label", title: "¿Con quién lo vas a compartir?", message: "Opcional. Solo tú ves este nombre, para reconocer el enlace.", valid: true, field: <Input label="Nombre" value={label} onChange={setLabel} maxLength={40} placeholder="Por ejemplo, Banco Azteca" autoFocus /> },
        {
          id: "consent",
          title: "¿Autorizas compartir tu historial?",
          valid: agreed,
          errors: ["CONSENTIMIENTO_REQUERIDO"],
          field: (
            <>
              <p className="consent-text">{consent.text}</p>
              <label className="consent-accept">
                <span>Acepto</span>
                <input type="checkbox" checked={agreed} onChange={(e) => setAgreed(e.target.checked)} />
              </label>
            </>
          ),
        },
      ]}
    />
  );
}
