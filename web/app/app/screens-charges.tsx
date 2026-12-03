"use client";

import { useState } from "react";
import type { ChargeDetail, ChargeHistory, ChargeRow, ChargesPage } from "@/lib/app-types";
import { ledgerLine, segmentsOf, splitCobros } from "@/lib/app-ledger";
import { isDate, pesosToCentavos } from "@/lib/app-validation";
import { formatLongPeriod, formatMoney } from "@/lib/format";
import { useApp, useQuery } from "./app-context";
import { CollectedSummary, Empty, Field, LedgerRow, LoadError, Loading, Row, Screen, SectionTitle, Select, SubmitBar, useAction } from "./ui";

export function chargeTitle(row: Pick<ChargeRow, "kind" | "label" | "period">): string {
  return row.kind === "extra" ? (row.label ?? "Otro cobro") : `Renta de ${formatLongPeriod(row.period)}`;
}

/** A list of a landlord's charges as ledger rows: name, amount, and one quiet detail line. */
export function ChargeList({ rows }: { rows: ChargeRow[] }) {
  const { push, today } = useApp();
  return (
    <ul className="ledger-rows">
      {rows.map((row) => {
        const line = ledgerLine(row, today, row.unitLabel);
        return (
          <LedgerRow
            key={row._id}
            name={row.tenantName}
            amount={formatMoney(row.amountCentavos)}
            detail={line.text}
            late={line.late}
            paid={row.status === "paid"}
            onClick={() => push({ kind: "charge", chargeId: row._id })}
          />
        );
      })}
    </ul>
  );
}

function openAttempt(row: { latestAttempt: ChargeRow["latestAttempt"] }): boolean {
  const a = row.latestAttempt;
  return !!a && (a.status === "created" || a.status === "pending") && (a.expiresAt === undefined || a.expiresAt > Date.now());
}

/** One charge as the landlord: the amount and status, then "Cobrar ahora" while it can be requested, and "Marcar como pagado sin CoDi" as a row. */
export function ChargeScreen({ chargeId }: { chargeId: string }) {
  const { api, push, pop, today } = useApp();
  const { data: charge, error } = useQuery<ChargeDetail>("charges:getForLandlord", { chargeId });
  const undo = useAction();
  const remove = useAction();
  const [confirmDelete, setConfirmDelete] = useState(false);

  if (!charge) {
    return (
      <Screen title="Cobro" back>
        {error ? <LoadError error={error} /> : <Loading />}
      </Screen>
    );
  }
  const title = chargeTitle(charge);
  const paid = charge.status === "paid";
  const open = openAttempt(charge);
  const canCollect = !paid && charge.leaseActive && !charge.leaseEnded;
  const line = ledgerLine(charge, today);
  const sheet = { kind: "pay", by: "landlord", chargeId, title: `${title} · ${charge.unitLabel}`, amountCentavos: charge.amountCentavos, who: `De ${charge.tenantName}` } as const;

  return (
    <Screen title={title} lead={`${charge.tenantName} · ${charge.unitLabel}`} back>
      <CollectedSummary paid={formatMoney(charge.amountCentavos)} total="" prefix={line.text} />
      {canCollect ? (
        <div className="actions app-actions-start">
          <button type="button" className="button primary" disabled={open} onClick={() => push(sheet)}>
            Cobrar ahora
          </button>
        </div>
      ) : null}
      {canCollect && open ? <p className="note">Hay una solicitud de CoDi en camino. Podrás marcar el pago sin CoDi cuando venza.</p> : null}
      {!canCollect && !paid ? <p className="note">Esta renta ya no está activa.</p> : null}

      <ul className="ledger-rows">
        {paid ? <Row title="Ver recibo" onClick={() => push({ kind: "receipt", chargeId })} /> : null}
        {canCollect && !open ? <Row title="Marcar como pagado sin CoDi" onClick={() => push({ kind: "declare", chargeId })} /> : null}
        {paid && charge.declared ? <Row title="Deshacer pago sin CoDi" onClick={() => undo.run(async () => { await api("declared:undo", { chargeId }); })} /> : null}
        {!paid && !open && charge.kind === "extra" ? (
          confirmDelete ? (
            <Row
              title="Sí, eliminar cobro"
              detail="Tu inquilino ya no lo verá ni podrá pagarlo."
              onClick={async () => {
                if (await remove.run(() => api("charges:deleteExtra", { chargeId }))) pop();
              }}
            />
          ) : (
            <Row title="Eliminar cobro" onClick={() => setConfirmDelete(true)} />
          )
        ) : null}
      </ul>
      {paid && charge.declared ? <p className="note">Este mes no cuenta para el puntaje de tu inquilino. Si fue un error, deshazlo.</p> : null}
      {undo.error || remove.error ? <p className="error-text" role="alert">{undo.error ?? remove.error}</p> : null}
    </Screen>
  );
}

/** "Marcar como pagado sin CoDi": cash or a transfer outside CoDi. It does not count for the tenant's score. */
export function DeclareScreen({ chargeId }: { chargeId: string }) {
  const { api, pop, today } = useApp();
  const [date, setDate] = useState(today);
  const [method, setMethod] = useState("efectivo");
  const [note, setNote] = useState("");
  const { working, error, run } = useAction();
  const valid = isDate(date) && date <= today;
  return (
    <Screen question title="Pagado sin CoDi" lead="Úsalo cuando tu inquilino te pagó en efectivo o por transferencia, fuera de CoDi." back>
      <form
        onSubmit={async (e) => {
          e.preventDefault();
          if (await run(() => api("declared:declare", { chargeId, paidDate: date, method, ...(note.trim() ? { note: note.trim() } : {}) }))) pop();
        }}
      >
        <Field label="¿Qué día te pagó?" type="date" value={date} onChange={setDate} max={today} />
        <Select
          label="¿Cómo te pagó?"
          value={method}
          onChange={setMethod}
          options={[
            { value: "efectivo", label: "Efectivo" },
            { value: "transferencia", label: "Transferencia" },
            { value: "otro", label: "Otro" },
          ]}
        />
        <Field label="Nota (opcional)" value={note} onChange={setNote} hint="Solo tú la ves." maxLength={200} />
        <SubmitBar label="Guardar" working={working} disabled={!valid} error={error} onCancel={pop} />
      </form>
    </Screen>
  );
}

const CATEGORIES = [
  { value: "deposit", label: "Depósito" },
  { value: "maintenance", label: "Mantenimiento" },
  { value: "water", label: "Agua" },
  { value: "electricity", label: "Luz" },
  { value: "gas", label: "Gas" },
  { value: "other", label: "Otro" },
];

/** "Nuevo cobro": a one-off charge on an active lease (deposit, water, light...). It does not count for the score. */
export function ExtraScreen({ leaseId }: { leaseId: string }) {
  const { api, pop, today } = useApp();
  const [category, setCategory] = useState("maintenance");
  const [label, setLabel] = useState("");
  const [amount, setAmount] = useState("");
  const [dueDate, setDueDate] = useState(today);
  const { working, error, run } = useAction();
  const centavos = pesosToCentavos(amount);
  const valid = centavos !== null && isDate(dueDate) && (category !== "other" || label.trim().length > 0);
  return (
    <Screen question title="Nuevo cobro" lead="Depósito, agua, luz u otro pago aparte de la renta. No cuenta para el puntaje de tu inquilino." back>
      <form
        onSubmit={async (e) => {
          e.preventDefault();
          if (centavos === null) return;
          const ok = await run(() =>
            api("charges:createExtra", { leaseId, category, amountCentavos: centavos, dueDate, ...(category === "other" ? { label: label.trim() } : {}) }),
          );
          if (ok) pop();
        }}
      >
        <Select label="Concepto" value={category} onChange={setCategory} options={CATEGORIES} />
        {category === "other" ? <Field label="¿De qué es?" value={label} onChange={setLabel} maxLength={40} /> : null}
        <Field label="Monto en pesos" value={amount} onChange={setAmount} inputMode="decimal" placeholder="500" />
        <Field label="Vence el" type="date" value={dueDate} onChange={setDueDate} />
        <SubmitBar label="Agregar cobro" working={working} disabled={!valid} error={error} onCancel={pop} />
      </form>
    </Screen>
  );
}

/** Historial, inline in Inicio: the year's total, then one row per month with charges, newest first. */
export function HistorialSections() {
  const { push } = useApp();
  const { data, error } = useQuery<ChargeHistory>("charges:historyForLandlord");
  if (!data) return error ? <LoadError error={error} /> : <Loading />;
  if (data.months.length === 0) return <p className="note">Todavía no hay meses con cobros.</p>;
  const year = data.period.slice(0, 4);
  const months = data.months.filter((m) => m.period.startsWith(year));
  const collected = months.reduce((sum, m) => sum + m.collectedCentavos, 0);
  const due = months.reduce((sum, m) => sum + m.dueCentavos, 0);
  return (
    <>
      <CollectedSummary label={`Cobrado en ${year}`} paid={formatMoney(collected)} total={formatMoney(due)} prefix="de" />
      <ul className="ledger-rows">
        {data.months.map((m) => {
          const name = formatLongPeriod(m.period);
          const detail = `${m.paidCount} de ${m.chargeCount} ${m.chargeCount === 1 ? "pagada" : "pagadas"}${m.lateCount ? ` · ${m.lateCount} ${m.lateCount === 1 ? "atrasada" : "atrasadas"}` : ""}`;
          return (
            <LedgerRow
              key={m.period}
              name={name.charAt(0).toUpperCase() + name.slice(1)}
              amount={formatMoney(m.collectedCentavos)}
              detail={detail}
              late={m.lateCount > 0}
              paid={m.paidCount === m.chargeCount}
              onClick={() => push({ kind: "month", period: m.period })}
            />
          );
        })}
      </ul>
    </>
  );
}

/** One Historial month: the same ledger as Cobros, without the earlier months' unpaid charges. */
export function MonthScreen({ period }: { period: string }) {
  const { data, error } = useQuery<ChargesPage>("charges:listForLandlordMonth", { period });
  const name = formatLongPeriod(period);
  return (
    <Screen title={name.charAt(0).toUpperCase() + name.slice(1)} back>
      {!data ? error ? <LoadError error={error} /> : <Loading /> : data.rows.length === 0 ? (
        <Empty title="Sin cobros" message="Ese mes no tuvo cobros." />
      ) : (
        <MonthLedger rows={data.rows} />
      )}
    </Screen>
  );
}

/** The total and the sections of one month's charges: Por cobrar, Pagado and Próximas. */
export function MonthLedger({ rows, overdue = [], label }: { rows: ChargeRow[]; overdue?: ChargeRow[]; label?: string }) {
  const sections = splitCobros({ rows, overdue });
  const paid = rows.filter((r) => r.status === "paid").reduce((sum, r) => sum + r.amountCentavos, 0);
  const total = rows.reduce((sum, r) => sum + r.amountCentavos, 0);
  return (
    <>
      <CollectedSummary label={label} paid={formatMoney(paid)} total={formatMoney(total)} segments={segmentsOf(rows)} />
      {sections.due.length > 0 ? (
        <>
          <SectionTitle>{label === undefined ? "Sin pagar" : "Por cobrar"}</SectionTitle>
          <ChargeList rows={sections.due} />
        </>
      ) : null}
      {sections.paid.length > 0 ? (
        <>
          <SectionTitle>Pagado</SectionTitle>
          <ChargeList rows={sections.paid} />
        </>
      ) : null}
      {sections.upcoming.length > 0 ? (
        <>
          <SectionTitle>Próximas</SectionTitle>
          <ChargeList rows={sections.upcoming} />
        </>
      ) : null}
    </>
  );
}
