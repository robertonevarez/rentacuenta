"use client";

import { useState } from "react";
import type { ChargeDetail, ChargeHistory, ChargeRow, ChargesPage } from "@/lib/app-types";
import { ledgerLine, segmentsOf, splitCobros } from "@/lib/app-ledger";
import { isDate, pesosToCentavos } from "@/lib/app-validation";
import { formatLongPeriod, formatMoney, monthName } from "@/lib/format";
import { useApp, useQuery } from "./app-context";
import { ActionRow, BottomBar, CollectedSummary, ErrorLine, Help, Input, LeadingHeader, LedgerRow, LoadError, Loading, NavRow, Options, Primary, QuestionFlow, RentDueSummary, Rows, Screen, SectionTitle, useAction } from "./ui";

/** The payment header's line: "Renta de noviembre" or the extra's name. */
export function chargeTitle(row: Pick<ChargeRow, "kind" | "label" | "period">): string {
  return row.kind === "extra" ? (row.label ?? "Otro cobro") : `Renta de ${monthName(row.period)}`;
}

/** "Noviembre 2026". */
export function monthTitle(period: string): string {
  const name = formatLongPeriod(period);
  return name.charAt(0).toUpperCase() + name.slice(1);
}

/** A list of a landlord's charges as ledger rows: name, amount, and one quiet detail line. */
export function ChargeList({ rows, showMonth = true }: { rows: ChargeRow[]; showMonth?: boolean }) {
  const { push, today } = useApp();
  return (
    <Rows>
      {rows.map((row) => {
        const line = ledgerLine(row, today, row.unitLabel, showMonth);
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
    </Rows>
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
    <Screen title={charge.kind === "extra" ? title : monthTitle(charge.period)} lead={`${charge.tenantName} · ${charge.unitLabel}`} back>
      <RentDueSummary title={charge.kind === "extra" ? (charge.label ?? "Otro cobro") : "Renta"} amount={formatMoney(charge.amountCentavos)} status={line.text.charAt(0).toUpperCase() + line.text.slice(1)} late={line.late} paid={paid} />
      {!canCollect && !paid ? <Help>Esta renta ya no está activa.</Help> : null}
      <Rows>
        {paid ? <NavRow label="Recibo" onClick={() => push({ kind: "receipt", chargeId })} /> : null}
        {canCollect && !open ? <ActionRow label="Marcar como pagado sin CoDi" onClick={() => push({ kind: "declare", chargeId })} /> : null}
        {paid && charge.declared ? <ActionRow destructive label="Deshacer" onClick={() => undo.run(async () => { await api("declared:undo", { chargeId }); })} /> : null}
        {!paid && !open && charge.kind === "extra" ? (
          <ActionRow
            destructive
            label={confirmDelete ? "Sí, eliminar cobro" : "Eliminar cobro"}
            onClick={async () => {
              if (!confirmDelete) return setConfirmDelete(true);
              if (await remove.run(() => api("charges:deleteExtra", { chargeId }))) pop();
            }}
          />
        ) : null}
      </Rows>
      {canCollect && !open ? <Help>Úsalo cuando tu inquilino te pagó en efectivo o por transferencia, fuera de CoDi.</Help> : null}
      {canCollect && open ? <Help>Hay una solicitud de CoDi en camino. Podrás marcar el pago sin CoDi cuando venza.</Help> : null}
      {confirmDelete ? <Help>Tu inquilino ya no lo verá ni podrá pagarlo.</Help> : null}
      {paid && charge.declared ? <Help>Este mes no cuenta para el puntaje de tu inquilino. Si fue un error, deshazlo.</Help> : null}
      <ErrorLine message={undo.error ?? remove.error} />
      {canCollect ? (
        <BottomBar>
          <Primary disabled={open} onClick={() => push(sheet)}>
            Cobrar ahora
          </Primary>
        </BottomBar>
      ) : null}
    </Screen>
  );
}

/** "Marcar como pagado sin CoDi": cash or a transfer outside CoDi. It does not count for the tenant's score. */
export function DeclareScreen({ chargeId }: { chargeId: string }) {
  const { api, pop, today } = useApp();
  const [date, setDate] = useState(today);
  const [method, setMethod] = useState("efectivo");
  const [note, setNote] = useState("");
  const { working, error, code, run } = useAction();
  const valid = isDate(date) && date <= today;
  return (
    <QuestionFlow
      action="Guardar"
      working={working}
      error={error}
      errorCode={code}
      onFinish={async () => {
        if (await run(() => api("declared:declare", { chargeId, paidDate: date, method, ...(note.trim() ? { note: note.trim() } : {}) }))) pop();
      }}
      questions={[
        { id: "date", title: "¿Qué día te pagó?", message: "Fuera de CoDi, en efectivo o por transferencia.", valid, field: <Input label="Fecha de pago" type="date" value={date} onChange={setDate} max={today} /> },
        { id: "method", title: "¿Cómo te pagó?", valid: true, field: <Options value={method} onChange={setMethod} options={[{ value: "efectivo", label: "Efectivo" }, { value: "transferencia", label: "Transferencia" }, { value: "otro", label: "Otro" }]} /> },
        { id: "note", title: "¿Quieres agregar una nota?", message: "Opcional. Solo tú la ves.", valid: true, field: <Input label="Nota" value={note} onChange={setNote} maxLength={200} autoFocus /> },
      ]}
    />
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
  const { working, error, code, run } = useAction();
  const centavos = pesosToCentavos(amount);
  return (
    <QuestionFlow
      action="Crear cobro"
      working={working}
      error={error}
      errorCode={code}
      onFinish={async () => {
        if (centavos === null) return;
        if (await run(() => api("charges:createExtra", { leaseId, category, amountCentavos: centavos, dueDate, ...(category === "other" ? { label: label.trim() } : {}) }))) pop();
      }}
      questions={[
        { id: "category", title: "¿Qué vas a cobrar?", message: "Es aparte de la renta y no cuenta para el puntaje.", valid: true, field: <Options value={category} onChange={setCategory} options={CATEGORIES} /> },
        ...(category === "other" ? [{ id: "label", title: "¿Cómo se llama el cobro?", message: "Por ejemplo, Pintura o Llaves.", valid: label.trim().length > 0, field: <Input label="Nombre del cobro" value={label} onChange={setLabel} maxLength={40} autoFocus /> }] : []),
        { id: "amount", title: "¿Cuánto es?", message: "En pesos.", errors: ["MONTO_NO_PERMITIDO", "CLABE_DE_PRUEBA"], valid: centavos !== null, field: <Input label="Monto" value={amount} onChange={setAmount} inputMode="decimal" placeholder="1500" autoFocus /> },
        { id: "due", title: "¿Para cuándo?", message: "Tiene 3 días de tolerancia, como la renta.", valid: isDate(dueDate), field: <Input label="Fecha límite" type="date" value={dueDate} onChange={setDueDate} /> },
      ]}
    />
  );
}

/** Historial, inline in Inicio: the year's total, then one row per month with charges, newest first. */
export function HistorialSections() {
  const { push } = useApp();
  const { data, error } = useQuery<ChargeHistory>("charges:historyForLandlord");
  if (!data) return error ? <LoadError error={error} /> : <Loading />;
  if (data.months.length === 0) return <p className="help">Todavía no hay meses con cobros.</p>;
  const year = data.period.slice(0, 4);
  const months = data.months.filter((m) => m.period.startsWith(year));
  const collected = months.reduce((sum, m) => sum + m.collectedCentavos, 0);
  const due = months.reduce((sum, m) => sum + m.dueCentavos, 0);
  return (
    <>
      <CollectedSummary label={`Cobrado en ${year}`} paid={formatMoney(collected)} total={formatMoney(due)} prefix="de" />
      <Rows>
        {data.months.map((m) => {
          const name = formatLongPeriod(m.period);
          const detail = `${m.paidCount} de ${m.chargeCount} ${m.chargeCount === 1 ? "pagada" : "pagadas"}${m.lateCount ? ` · ${m.lateCount} ${m.lateCount === 1 ? "atrasada" : "atrasadas"}` : ""}`;
          return (
            <LedgerRow
              key={m.period}
              avatar={false}
              name={name.charAt(0).toUpperCase() + name.slice(1)}
              amount={formatMoney(m.collectedCentavos)}
              detail={detail}
              late={m.lateCount > 0}
              paid={m.paidCount === m.chargeCount}
              onClick={() => push({ kind: "month", period: m.period })}
            />
          );
        })}
      </Rows>
    </>
  );
}

/** One Historial month: the same ledger as Cobros, without the earlier months' unpaid charges. */
export function MonthScreen({ period }: { period: string }) {
  const { data, error } = useQuery<ChargesPage>("charges:listForLandlordMonth", { period });
  return (
    <Screen title={monthTitle(period)} back>
      {!data ? error ? <LoadError error={error} /> : <Loading /> : data.rows.length === 0 ? (
        <LeadingHeader title="Sin cobros" message="Ese mes no tuvo cobros." />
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
          <ChargeList rows={sections.due} showMonth={label !== undefined} />
        </>
      ) : null}
      {sections.paid.length > 0 ? (
        <>
          <SectionTitle>Pagado</SectionTitle>
          <ChargeList rows={sections.paid} showMonth={label !== undefined} />
        </>
      ) : null}
      {sections.upcoming.length > 0 ? (
        <>
          <SectionTitle>Próximas</SectionTitle>
          <ChargeList rows={sections.upcoming} showMonth={label !== undefined} />
        </>
      ) : null}
    </>
  );
}
