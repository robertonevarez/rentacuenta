"use client";

import { useState } from "react";
import { ScoreComponents } from "../_components/report";
import type { MyScore, ShareLinkItem } from "@/lib/app-types";
import type { Report } from "@/lib/types";
import { formatPoints, formatShortDate, plural } from "@/lib/format";
import { usePolledQuery } from "@/lib/use-polled-query";
import { useApp, useQuery } from "./app-context";
import { ActionRow, BottomBar, CopyRow, ErrorLine, Help, Input, LeadingHeader, LoadError, Loading, NavRow, Primary, Rows, Screen, SectionTitle, StatusRow, useAction } from "./ui";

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

/** Puntaje: the number and its tier, then a few plain rows and at most one primary button. */
export function Puntaje() {
  const { push, base } = useApp();
  const { data, error } = useQuery<MyScore>("score:mine");
  const { data: links } = useQuery<ShareLinkItem[]>("shareLinks:listMine");
  const { data: sample } = usePolledQuery<Report>("reports:sample", {}, base);
  if (!data) return <Screen title="Puntaje">{error ? <LoadError error={error} /> : <Loading />}</Screen>;
  const activeLinks = (links ?? []).filter((l) => l.status === "active").length;

  const calc = <NavRow label="Cómo se calcula" onClick={() => push({ kind: "calc" })} />;
  const bank = <NavRow label="Lo que ve el banco" onClick={() => window.open("/r/ejemplo/", "_blank")} />;

  // Someone who pays no rent: the sample, so they can see what a score is.
  if (!data.hasRentals) {
    return (
      <Screen title="Puntaje">
        <LeadingHeader title="Tu renta puede ser tu historial" message="Cada mes que pagas con CoDi suma a un puntaje de 0 a 100 que puedes compartir con un banco o una financiera." />
        {sample && sample.status === "ok" && sample.score !== null ? (
          <ScoreHero eyebrow="Ejemplo" score={sample.score} tier={sample.tier} footnote={`${sample.tenantName} · ${sample.monthsCounted} meses verificados con CoDi`} />
        ) : null}
        <Rows>
          {bank}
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
        <LeadingHeader title="En construcción" message="Tu primer pago a tiempo abre tu puntaje." />
        <Rows>
          {calc}
          {bank}
        </Rows>
      </Screen>
    );
  }

  return (
    <Screen title="Puntaje">
      <ScoreHero score={data.score} tier={data.tier} />
      <Rows>
        {bank}
        {calc}
        <NavRow label="Enlaces" value={activeLinks > 0 ? `${activeLinks} ${activeLinks === 1 ? "activo" : "activos"}` : undefined} onClick={() => push({ kind: "share" })} />
      </Rows>
      <BottomBar>
        <Primary onClick={() => push({ kind: "share" })}>Compartir mi puntaje</Primary>
      </BottomBar>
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
          <Input label="¿Para quién es? (opcional)" value={label} onChange={setLabel} maxLength={40} placeholder="¿Para quién es? (opcional)" />
          <label className="app-check">
            <input type="checkbox" checked={agreed} onChange={(e) => setAgreed(e.target.checked)} />
            <span>{consent.text}</span>
          </label>
          <ErrorLine message={create.error} />
          <Primary type="submit" disabled={!agreed || create.working}>{create.working ? "Creando…" : "Crear enlace"}</Primary>
        </form>
      ) : (
        <Loading />
      )}
      <SectionTitle>Tus enlaces</SectionTitle>
      {!links ? error ? <LoadError error={error} /> : <Loading /> : links.length === 0 ? (
        <Help>Todavía no has compartido tu puntaje.</Help>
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
    </Screen>
  );
}
