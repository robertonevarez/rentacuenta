"use client";

import { useState } from "react";
import type { ChargesPage, SentInvite, TenantRental } from "@/lib/app-types";
import { formatLongPeriod, formatMoney, monthName } from "@/lib/format";
import { ledgerLine } from "@/lib/app-ledger";
import { useApp, useQuery } from "./app-context";
import { HistorialSections, MonthLedger } from "./screens-charges";
import { BottomBar, ChoiceRow, LeadingHeader, LedgerRow, LoadError, Loading, Primary, RentDueSummary, Rows, Screen, Secondary, SectionTitle, TextTabs } from "./ui";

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
  const nothingToCollect = !!page && page.rows.length === 0 && page.overdue.length === 0;
  const history = tab === "history" && !!page?.hasHistory;

  return (
    <Screen title="Inicio">
      {landlord && page?.hasHistory ? (
        <TextTabs
          tabs={[
            { id: "month", label: "Este mes" },
            { id: "history", label: "Historial" },
          ]}
          value={tab}
          onChange={setTab}
        />
      ) : null}

      {history ? (
        <HistorialSections />
      ) : (
        <>
          {invites.length > 0 ? (
            <>
              <SectionTitle>Te invitan a cobrar</SectionTitle>
              <Rows>
                {invites.map((invite) => (
                  <LedgerRow
                    key={invite._id}
                    name={invite.fromName}
                    amount={formatMoney(invite.rentCentavos)}
                    detail={`Quiere pagarte la renta de ${invite.unitLabel} con CoDi`}
                    onClick={() => push({ kind: "received", inviteId: invite._id })}
                  />
                ))}
              </Rows>
            </>
          ) : null}
          {tenant && !rentals ? (rentalsError ? <LoadError error={rentalsError} /> : <Loading />) : null}
          {showTenant ? <TenantRentals rentals={activeRentals} pinned={activeRentals.length === 1 && !(landlord && nothingToCollect)} /> : null}
          {me && me.sentInvitesPending > 0 ? <SentInviteRows /> : null}

          {landlord ? (
            <>
              {showTenant ? <SectionTitle>Cobros</SectionTitle> : null}
              {!page ? (
                pageError ? <LoadError error={pageError} /> : <Loading />
              ) : nothingToCollect ? (
                <>
                  <LeadingHeader title="No tienes rentas activas" message="Cuando agregues una renta, aquí verás lo que cobras cada mes." />
                  <BottomBar>
                    <Primary onClick={() => push({ kind: "newLease" })}>Nueva renta</Primary>
                  </BottomBar>
                </>
              ) : (
                <MonthLedger rows={page.rows} overdue={page.overdue} label={formatLongPeriod(page.period)} />
              )}
            </>
          ) : null}

          {nothing && invites.length === 0 && me && me.sentInvitesPending === 0 ? (
            <>
              <LeadingHeader title="¿Cobras o pagas una renta?" message="Con la misma cuenta puedes hacer las dos cosas." />
              <Rows>
                <ChoiceRow icon="banknote" title="Cobro una renta" detail="Tu inquilino te paga con CoDi, directo a tu cuenta." onClick={() => push({ kind: "newLease" })} />
                <ChoiceRow icon="house" title="Pago una renta" detail="Paga con CoDi y arma tu historial de buen inquilino." onClick={() => push({ kind: "inviteLandlord" })} />
              </Rows>
            </>
          ) : null}
        </>
      )}
    </Screen>
  );
}

function SentInviteRows() {
  const { push } = useApp();
  const { data } = useQuery<SentInvite[]>("invites:listMine");
  const pending = (data ?? []).filter((i) => i.status === "pending");
  if (pending.length === 0) return null;
  return (
    <Rows>
      {pending.map((i) => (
        <LedgerRow key={i._id} avatar={false} name={`Invitación enviada a ${i.landlordName || "tu arrendador"}`} detail={`${i.unitLabel} · Pendiente`} amount={formatMoney(i.rentCentavos)} onClick={() => push({ kind: "sentInvites" })} />
      ))}
    </Rows>
  );
}

/** "Tu renta": RentDueSummary per rental you pay. One rent due pins "Pagar"; otherwise it sits under its amount. */
function TenantRentals({ rentals, pinned }: { rentals: TenantRental[]; pinned: boolean }) {
  const { push, today } = useApp();
  return (
    <>
      {rentals.map((rental) => {
        const unpaid = rental.charges.filter((c) => c.status !== "paid" && c.payable).sort((a, b) => a.dueDate.localeCompare(b.dueDate));
        const next = unpaid[0];
        const line = next ? ledgerLine({ ...next, paidDate: next.paidDate }, today) : null;
        const status = line ? (next?.kind === "extra" ? `${next.label ?? "Otro cobro"} · ${line.text}` : line.text) : "Estás al corriente";
        const pay = next
          ? () => push({ kind: "pay", by: "tenant", chargeId: next._id, title: `${next.kind === "extra" ? (next.label ?? "Otro cobro") : `Renta de ${monthName(next.period)}`} · ${rental.unitLabel}`, amountCentavos: next.amountCentavos, who: `Para ${rental.landlordName}` })
          : null;
        return (
          <section key={rental.leaseId} className="due-block">
            <RentDueSummary
              title={rentals.length > 1 ? rental.unitLabel : "Tu renta"}
              amount={formatMoney(next ? next.amountCentavos : rental.rentCentavos)}
              status={status.charAt(0).toUpperCase() + status.slice(1)}
              detail={`${rental.unitLabel} · ${rental.landlordName}`}
              late={line?.late}
              paid={!next}
              onClick={() => push({ kind: "rental", leaseId: rental.leaseId, paying: true })}
            />
            {pay ? (
              pinned ? (
                <BottomBar>
                  <Primary onClick={pay}>Pagar</Primary>
                </BottomBar>
              ) : (
                <Secondary onClick={pay}>Pagar</Secondary>
              )
            ) : null}
          </section>
        );
      })}
    </>
  );
}
