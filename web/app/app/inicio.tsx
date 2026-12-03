"use client";

import { useState } from "react";
import type { ChargesPage, SentInvite, TenantRental } from "@/lib/app-types";
import { formatLongPeriod, formatMoney } from "@/lib/format";
import { ledgerLine } from "@/lib/app-ledger";
import { useApp, useQuery } from "./app-context";
import { HistorialSections, MonthLedger } from "./screens-charges";
import { Empty, LoadError, Loading, Row, Screen, SectionTitle, TextTabs } from "./ui";

/** Inicio: one home. "Tu renta" (rents you pay) first, then "Cobros" (rents you collect), each only when it applies. */
export function Inicio() {
  const { me, push } = useApp();
  const landlord = !!me?.isLandlord;
  const tenant = !!me?.isTenant;
  const [tab, setTab] = useState<"month" | "history">("month");
  const { data: page, error: pageError } = useQuery<ChargesPage>("charges:listForLandlord", landlord ? {} : "skip");
  const { data: rentals, error: rentalsError } = useQuery<TenantRental[]>("charges:listForTenant", tenant ? {} : "skip");
  const invites = me?.pendingInvites ?? [];
  const activeRentals = (rentals ?? []).filter((r) => r.status === "active");
  const showTenant = tenant && activeRentals.length > 0;
  const nothing = !showTenant && !landlord;

  return (
    <Screen title="Inicio">
      {invites.length > 0 ? (
        <>
          <SectionTitle>Te invitan a cobrar</SectionTitle>
          <ul className="ledger-rows">
            {invites.map((invite) => (
              <Row
                key={invite._id}
                title={invite.fromName}
                trailing={formatMoney(invite.rentCentavos)}
                detail={`Quiere pagarte la renta de ${invite.unitLabel} con CoDi`}
                onClick={() => push({ kind: "received", inviteId: invite._id })}
              />
            ))}
          </ul>
        </>
      ) : null}

      {tenant && !rentals ? (rentalsError ? <LoadError error={rentalsError} /> : <Loading />) : null}
      {showTenant ? <TenantRentals rentals={activeRentals} primary={!landlord} /> : null}

      {landlord ? (
        <>
          {showTenant ? <SectionTitle>Cobros</SectionTitle> : null}
          {!page ? (
            pageError ? <LoadError error={pageError} /> : <Loading />
          ) : (
            <>
              {page.hasHistory ? (
                <TextTabs
                  tabs={[
                    { id: "month", label: "Este mes" },
                    { id: "history", label: "Historial" },
                  ]}
                  value={tab}
                  onChange={setTab}
                />
              ) : null}
              {tab === "history" && page.hasHistory ? (
                <HistorialSections />
              ) : page.rows.length === 0 && page.overdue.length === 0 ? (
                <p className="note">Cuando agregues una renta, aquí verás lo que cobras cada mes.</p>
              ) : (
                <MonthLedger rows={page.rows} overdue={page.overdue} label={formatLongPeriod(page.period)} />
              )}
            </>
          )}
        </>
      ) : null}

      {me && me.sentInvitesPending > 0 ? <SentInviteRows /> : null}

      {nothing && invites.length === 0 && me && me.sentInvitesPending === 0 ? (
        <Empty title="¿Cobras o pagas una renta?" message="Con la misma cuenta puedes hacer las dos cosas.">
          <ul className="ledger-rows">
            <Row title="Cobro una renta" detail="Tu inquilino te paga con CoDi, directo a tu cuenta." onClick={() => push({ kind: "newLease" })} />
            <Row title="Pago una renta" detail="Paga con CoDi y arma tu historial de buen inquilino." onClick={() => push({ kind: "inviteLandlord" })} />
          </ul>
        </Empty>
      ) : null}
    </Screen>
  );
}

function SentInviteRows() {
  const { push } = useApp();
  const { data } = useQuery<SentInvite[]>("invites:listMine");
  const pending = (data ?? []).filter((i) => i.status === "pending");
  if (pending.length === 0) return null;
  return (
    <ul className="ledger-rows">
      {pending.map((i) => (
        <Row key={i._id} title={`Invitación enviada a ${i.landlordName || "tu arrendador"}`} detail={`${i.unitLabel} · Pendiente`} onClick={() => push({ kind: "sentInvites" })} />
      ))}
    </ul>
  );
}

/** "Tu renta": RentDueSummary per rental you pay: the amount, one status line, "unit · landlord", and Pagar. */
function TenantRentals({ rentals, primary }: { rentals: TenantRental[]; primary: boolean }) {
  const { push, today } = useApp();
  return (
    <>
      {rentals.map((rental) => {
        const unpaid = rental.charges.filter((c) => c.status !== "paid" && c.payable).sort((a, b) => a.dueDate.localeCompare(b.dueDate));
        const next = unpaid[0];
        const label = rentals.length > 1 ? rental.unitLabel : "Tu renta";
        const line = next ? ledgerLine({ ...next, paidDate: next.paidDate }, today) : null;
        const subtitle = `${rental.unitLabel} · ${rental.landlordName}`;
        return (
          <section key={rental.leaseId} className="app-due">
            <p className="ledger-month">{label}</p>
            <button type="button" className="row-link" onClick={() => push({ kind: "rental", leaseId: rental.leaseId, paying: true })}>
              <span className="ledger-total">{formatMoney(next ? next.amountCentavos : rental.rentCentavos)}</span>
              <span className={line?.late ? "ledger-detail app-late" : "ledger-detail"}>
                {line?.late ? <span className="app-dot" aria-hidden="true" /> : null}
                {line ? (next?.kind === "extra" ? `${next.label ?? "Otro cobro"} · ${line.text}` : line.text) : "Estás al corriente"}
              </span>
              <span className="ledger-detail">{subtitle}</span>
            </button>
            {next ? (
              <div className="actions app-actions-start">
                <button
                  type="button"
                  className={primary && rentals.length === 1 ? "button primary" : "button secondary"}
                  onClick={() => push({ kind: "pay", by: "tenant", chargeId: next._id, title: `${next.kind === "extra" ? (next.label ?? "Otro cobro") : `Renta de ${formatLongPeriod(next.period)}`} · ${rental.unitLabel}`, amountCentavos: next.amountCentavos, who: `Para ${rental.landlordName}` })}
                >
                  Pagar
                </button>
              </div>
            ) : null}
          </section>
        );
      })}
    </>
  );
}
