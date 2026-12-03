"use client";

import { useState } from "react";
import { ScoreComponents } from "../_components/report";
import { StatusText } from "../_components/status-text";
import type { MyScore, ShareLinkItem } from "@/lib/app-types";
import { formatMoney, formatPoints, formatShortDate, plural } from "@/lib/format";
import { useApp, useQuery } from "./app-context";
import { CopyButton, Empty, Field, LoadError, Loading, Row, Screen, SectionTitle, useAction } from "./ui";

/** Puntaje: the tenant's explainable 0-100 rent score, how it is made, and what happens next month. */
export function Puntaje() {
  const { push } = useApp();
  const { data, error } = useQuery<MyScore>("score:mine");
  if (!data) return <Screen title="Puntaje">{error ? <LoadError error={error} /> : <Loading />}</Screen>;
  if (!data.hasRentals) {
    return (
      <Screen title="Puntaje">
        <Empty title="Aquí verás tu puntaje de renta" message="Cuando pagues una renta con CoDi, cada pago confirmado por el banco suma a tu historial." />
      </Screen>
    );
  }
  const next = data.nextStep;
  return (
    <Screen title="Puntaje" lead="Tu historial de renta, confirmado por el banco.">
      {data.score === null ? (
        <p className="note">Todavía no hay meses que contar. Tu puntaje aparece con tu primer pago a tiempo.</p>
      ) : (
        <>
          <p className="report-score">
            <span aria-hidden="true">
              {formatPoints(data.score)}
              <span className="report-score-max">/100</span>
            </span>
            <span className="visually-hidden">{formatPoints(data.score)} de 100</span>
          </p>
          <p className="pay-status">{data.tier}</p>
        </>
      )}
      <ul className="ledger-rows">
        <Row title="Meses contados" trailing={String(data.monthsCounted)} />
        <Row title="Meses a tiempo" trailing={String(data.onTimeMonths)} />
        <Row title="Racha" trailing={plural(data.streakMonths, "mes", "meses")} />
        <Row title="Días de atraso" trailing={String(data.totalDaysLate)} />
      </ul>
      {next ? (
        <p className="note">
          Si pagas {next.periodLabel} a tiempo (hasta el {formatShortDate(next.graceEndDate)}), tu puntaje sube a {formatPoints(next.scoreIfOnTime)} ({next.tierIfOnTime}). Si no, baja a {formatPoints(next.scoreIfLate)}.
        </p>
      ) : null}
      <div className="actions app-actions-start">
        <button type="button" className="button primary" onClick={() => push({ kind: "share" })}>Compartir con un banco o arrendador</button>
      </div>
      {data.components.length > 0 ? (
        <>
          <SectionTitle>Cómo se calcula</SectionTitle>
          <ScoreComponents components={data.components} />
        </>
      ) : null}
      {data.months.length > 0 ? (
        <>
          <SectionTitle>Mes por mes</SectionTitle>
          <ul className="report-months">
            {data.months.map((m) => (
              <li key={m.period}>
                <div className="ledger-head">
                  <span className="amount">{m.periodLabel}</span>
                  <span className="amount">{formatMoney(m.amountCentavos)}</span>
                </div>
                <p className="ledger-detail">
                  {!m.paid ? (
                    <StatusText tone="late">Sin pagar</StatusText>
                  ) : m.onTime ? (
                    <StatusText tone="paid">A tiempo</StatusText>
                  ) : (
                    <StatusText tone="pending">Con atraso</StatusText>
                  )}{" "}
                  {m.paidDate ? `Pagado el ${formatShortDate(m.paidDate)}` : `Vencía el ${formatShortDate(m.dueDate)}`}
                  {m.daysLate > 0 ? ` (${plural(m.daysLate, "día", "días")} después)` : ""}
                </p>
              </li>
            ))}
          </ul>
        </>
      ) : null}
    </Screen>
  );
}

/** Lender links: you decide who sees your record. A link needs your consent and can be switched off at any time. */
export function ShareScreen() {
  const { api } = useApp();
  const { data: consent } = useQuery<{ version: string; text: string }>("shareLinks:consent", {});
  const { data: links, error } = useQuery<ShareLinkItem[]>("shareLinks:listMine");
  const [agreed, setAgreed] = useState(false);
  const [label, setLabel] = useState("");
  const create = useAction();
  const revoke = useAction();
  return (
    <Screen title="Compartir mi puntaje" lead="Un enlace que tú generas, con tu autorización. Quien lo recibe ve tu puntaje y tus meses pagados, sin tu celular, CLABE ni dirección." back>
      {consent ? (
        <form
          onSubmit={async (e) => {
            e.preventDefault();
            if (await create.run(() => api("shareLinks:create", { consent: true, ...(label.trim() ? { label: label.trim() } : {}) }))) {
              setLabel("");
              setAgreed(false);
            }
          }}
        >
          <Field label="¿Para quién es? (opcional)" value={label} onChange={setLabel} maxLength={40} placeholder="Banco, arrendador nuevo…" />
          <label className="app-check">
            <input type="checkbox" checked={agreed} onChange={(e) => setAgreed(e.target.checked)} />
            <span>{consent.text}</span>
          </label>
          {create.error ? <p className="error-text" role="alert">{create.error}</p> : null}
          <div className="actions app-actions-start">
            <button type="submit" className="button primary" disabled={!agreed || create.working}>{create.working ? "Creando…" : "Crear enlace"}</button>
          </div>
        </form>
      ) : (
        <Loading />
      )}
      <SectionTitle>Tus enlaces</SectionTitle>
      {!links ? error ? <LoadError error={error} /> : <Loading /> : links.length === 0 ? (
        <p className="note">Todavía no has compartido tu puntaje.</p>
      ) : (
        <ul className="ledger-rows">
          {links.map((l) => (
            <li key={l._id}>
              <div className="ledger-head">
                <span className="amount">{l.label || "Enlace"}</span>
                <StatusText tone={l.status === "active" ? "paid" : "neutral"}>{l.status === "active" ? "Activo" : l.status === "expired" ? "Vencido" : "Desactivado"}</StatusText>
              </div>
              <p className="ledger-detail">
                {l.status === "revoked" ? "Desactivado" : `${l.status === "expired" ? "Venció" : "Vence"} el ${formatShortDate(new Date(l.expiresAt).toISOString().slice(0, 10))}`} · {l.viewCount === 0 ? "Sin vistas" : plural(l.viewCount, "vista", "vistas")}
              </p>
              {l.status === "active" ? (
                <div className="actions app-actions-start">
                  <CopyButton text={l.url} />
                  <button type="button" className="button secondary" disabled={revoke.working} onClick={() => revoke.run(() => api("shareLinks:revoke", { shareLinkId: l._id }))}>
                    Desactivar
                  </button>
                </div>
              ) : null}
            </li>
          ))}
        </ul>
      )}
      {revoke.error ? <p className="error-text" role="alert">{revoke.error}</p> : null}
    </Screen>
  );
}
