"use client";

import { useState } from "react";
import type { ChargeDetail, ChargeHistory, ChargeRow, ChargesPage } from "@/lib/app-types";
import { isDate, pesosToCentavos } from "@/lib/app-validation";
import { formatLongPeriod, formatMoney, formatShortDate } from "@/lib/format";
import { useApp, useQuery } from "./app-context";
import { Badge, Empty, Field, LoadError, Loading, Row, Screen, SectionTitle, Select, SubmitBar, useAction } from "./ui";

export function chargeTitle(row: Pick<ChargeRow, "kind" | "label" | "period">): string {
  return row.kind === "extra" ? (row.label ?? "Otro cobro") : `Renta de ${formatLongPeriod(row.period)}`;
}

function dueLine(row: Pick<ChargeRow, "status" | "dueDate" | "paidDate" | "paidVia">, today: string): string {
  if (row.status === "paid") return row.paidVia === "declared" ? "Sin CoDi" : row.paidDate ? `Pagado el ${formatShortDate(row.paidDate)}` : "";
  if (row.dueDate === today) return "Vence hoy";
  return row.dueDate < today ? `Venció el ${formatShortDate(row.dueDate)}` : `Vence el ${formatShortDate(row.dueDate)}`;
}

/** A list of a landlord's charges: who and how much, then the status word and the due line. */
export function ChargeList({ rows }: { rows: ChargeRow[] }) {
  const { push, today } = useApp();
  return (
    <ul className="ledger-rows">
      {rows.map((row) => (
        <Row
          key={row._id}
          title={`${row.tenantName} · ${row.unitLabel}`}
          trailing={formatMoney(row.amountCentavos)}
          status={<Badge badge={row.badge} />}
          detail={`${row.kind === "extra" ? `${row.label ?? "Otro cobro"} · ` : ""}${dueLine(row, today)}`}
          onClick={() => push({ kind: "charge", chargeId: row._id })}
        />
      ))}
    </ul>
  );
}

function openAttempt(row: { latestAttempt: ChargeRow["latestAttempt"] }): boolean {
  const a = row.latestAttempt;
  return !!a && (a.status === "created" || a.status === "pending") && (a.expiresAt === undefined || a.expiresAt > Date.now());
}

/** One charge as the landlord: collect it now, mark it paid without CoDi, open its receipt, or delete an unpaid extra. */
export function ChargeScreen({ chargeId }: { chargeId: string }) {
  const { api, push, pop } = useApp();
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
  const lines: [string, string][] = [
    ["Inquilino", charge.tenantName],
    ["Propiedad", charge.unitLabel],
    ["Vence", formatShortDate(charge.dueDate)],
  ];
  if (paid && charge.paidDate) lines.push(["Pagado", formatShortDate(charge.paidDate)]);
  if (!paid && charge.daysLate) lines.push(["Atraso", `${charge.daysLate} ${charge.daysLate === 1 ? "día" : "días"}`]);

  return (
    <Screen title={title} back>
      <div className="pay-charge">
        <p className="pay-amount">{formatMoney(charge.amountCentavos)}</p>
        <p className="pay-status"><Badge badge={charge.badge} /></p>
      </div>
      <ul className="ledger-rows">
        {lines.map(([label, value]) => (
          <li key={label}>
            <div className="ledger-head">
              <span className="note">{label}</span>
              <span className="amount">{value}</span>
            </div>
          </li>
        ))}
      </ul>

      {canCollect ? (
        <div className="actions app-actions-start">
          <button
            type="button"
            className="button primary"
            disabled={open}
            onClick={() => push({ kind: "pay", by: "landlord", chargeId, payKind: "push", title })}
          >
            Cobrar ahora
          </button>
          <button
            type="button"
            className="button secondary"
            disabled={open}
            onClick={() => push({ kind: "pay", by: "landlord", chargeId, payKind: "qr", title })}
          >
            Mostrar código QR
          </button>
        </div>
      ) : null}
      {canCollect && open ? <p className="note">Hay una solicitud de CoDi en camino. Podrás marcar el pago sin CoDi cuando venza.</p> : null}
      {!canCollect && !paid ? <p className="note">Esta renta ya no está activa.</p> : null}

      {paid ? (
        <>
          {charge.declared ? (
            <p className="note">Pagado sin CoDi ({charge.declared.method}). Este mes no cuenta para el puntaje de tu inquilino. Si fue un error, deshazlo.</p>
          ) : null}
          <div className="actions app-actions-start">
            <button type="button" className="button primary" onClick={() => push({ kind: "receipt", chargeId })}>
              Ver recibo
            </button>
            {charge.declared ? (
              <button type="button" className="button secondary" disabled={undo.working} onClick={() => undo.run(async () => { await api("declared:undo", { chargeId }); })}>
                Deshacer
              </button>
            ) : null}
          </div>
          {undo.error ? <p className="error-text" role="alert">{undo.error}</p> : null}
        </>
      ) : null}

      {!paid && !open && canCollect ? (
        <div className="actions app-actions-start">
          <button type="button" className="button secondary" onClick={() => push({ kind: "declare", chargeId })}>
            Marcar como pagado sin CoDi
          </button>
        </div>
      ) : null}

      {!paid && !open && charge.kind === "extra" ? (
        <div className="actions app-actions-start">
          {confirmDelete ? (
            <>
              <p className="note">Tu inquilino ya no lo verá ni podrá pagarlo.</p>
              <button
                type="button"
                className="button primary"
                disabled={remove.working}
                onClick={async () => {
                  if (await remove.run(() => api("charges:deleteExtra", { chargeId }))) pop();
                }}
              >
                Sí, eliminar cobro
              </button>
              <button type="button" className="button secondary" onClick={() => setConfirmDelete(false)}>Cancelar</button>
            </>
          ) : (
            <button type="button" className="button secondary" onClick={() => setConfirmDelete(true)}>Eliminar cobro</button>
          )}
          {remove.error ? <p className="error-text" role="alert">{remove.error}</p> : null}
        </div>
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
  const { working, error, run } = useAction();
  const valid = isDate(date) && date <= today;
  return (
    <Screen title="Pagado sin CoDi" lead="Úsalo cuando tu inquilino te pagó en efectivo o por transferencia, fuera de CoDi." back>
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
    <Screen title="Nuevo cobro" lead="Depósito, agua, luz u otro pago aparte de la renta. No cuenta para el puntaje de tu inquilino." back>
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

/** Historial: every month with charges, newest first, with what was collected of what was due. */
export function HistoryScreen() {
  const { push } = useApp();
  const { data, error } = useQuery<ChargeHistory>("charges:historyForLandlord");
  return (
    <Screen title="Historial" lead="Lo que has cobrado, mes por mes." back>
      {!data ? error ? <LoadError error={error} /> : <Loading /> : data.months.length === 0 ? (
        <p className="note">Todavía no hay meses con cobros.</p>
      ) : (
        <ul className="ledger-rows">
          {data.months.map((m) => (
            <Row
              key={m.period}
              title={formatLongPeriod(m.period)}
              trailing={`${formatMoney(m.collectedCentavos)} de ${formatMoney(m.dueCentavos)}`}
              detail={`${m.paidCount} de ${m.chargeCount} pagados${m.lateCount ? ` · ${m.lateCount} atrasados` : ""}`}
              onClick={() => push({ kind: "month", period: m.period })}
            />
          ))}
        </ul>
      )}
    </Screen>
  );
}

export function MonthScreen({ period }: { period: string }) {
  const { data, error } = useQuery<ChargesPage>("charges:listForLandlordMonth", { period });
  return (
    <Screen title={formatLongPeriod(period)} back>
      {!data ? error ? <LoadError error={error} /> : <Loading /> : data.rows.length === 0 ? (
        <Empty title="Sin cobros" message="Ese mes no tuvo cobros." />
      ) : (
        <>
          <SectionTitle>Cobros</SectionTitle>
          <ChargeList rows={data.rows} />
        </>
      )}
    </Screen>
  );
}
