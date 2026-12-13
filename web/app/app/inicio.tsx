"use client";

import { useState } from "react";
import type { BankAccount, ChargesPage, LeaseCharge, LeaseItem, SentInvite, TenantRental } from "@/lib/app-types";
import { formatLongPeriod, formatMoney } from "@/lib/format";
import { dueRent, leaseLine, ledgerLine, rentStatus, upcomingLeases } from "@/lib/app-ledger";
import { maskClabe, usableAccount } from "@/lib/app-validation";
import { paymentRoute, useApp, useQuery } from "./app-context";
import { HistorialSections, MonthLedger } from "./screens-charges";
import { ActionRow, BottomBar, ChoiceRow, ErrorLine, Help, LeadingHeader, LedgerRow, LoadError, Loading, Primary, RentDueSummary, Rows, Screen, Secondary, SectionTitle, StatusRow, TextTabs } from "./ui";

/** Inicio: one home. "Tu renta" (rents you pay) first, then "Cobros" (rents you collect), each only when it applies. */
export function Inicio() {
  const { me, push, setTab: navigate } = useApp();
  const landlord = !!me?.isLandlord;
  const tenant = !!me?.isTenant;
  const [tab, setTab] = useState<"month" | "history">("month");
  const { data: page, error: pageError } = useQuery<ChargesPage>("charges:listForLandlord", landlord ? {} : "skip");
  const { data: rentals, error: rentalsError } = useQuery<TenantRental[]>("charges:listForTenant", tenant ? {} : "skip");
  const { data: leases, error: leasesError } = useQuery<LeaseItem[]>("leases:list", landlord ? {} : "skip");
  const { data: accounts, error: accountsError } = useQuery<BankAccount[]>("bankAccounts:listMine", landlord ? {} : "skip");
  const invites = me?.pendingInvites ?? [];
  const extras = (rentals ?? []).flatMap((rental) =>
    rental.charges.filter((c) => c.kind === "extra" && c.status !== "paid" && c.payable).map((charge) => ({ rental, charge }))
  ).sort((a, b) => a.charge.dueDate.localeCompare(b.charge.dueDate) || a.rental.unitLabel.localeCompare(b.rental.unitLabel));
  const payingRentals = (rentals ?? []).filter((r) => r.status === "active" || dueRent(r) || extras.some(({ rental }) => rental === r));
  const showTenant = payingRentals.length > 0;
  const nothing = (!tenant || !!rentals) && !showTenant && !landlord;
  const settingUp = leases?.length === 0;
  const rejectedAccount = accounts?.find((a) => a.activeLeaseCount > 0 && !usableAccount(a));
  const upcoming = page && leases ? upcomingLeases(leases, page.rows) : [];
  const nothingToCollect = !!page && !!leases && page.rows.length === 0 && page.overdue.length === 0 && upcoming.length === 0;
  const pinsRent = payingRentals.filter(dueRent).length === 1 && !(landlord && (settingUp || nothingToCollect));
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
          {rejectedAccount ? (
            <>
              <ErrorLine message={`CoDi® no aceptó la CLABE de ${rejectedAccount.alias} ${maskClabe(rejectedAccount.clabe)}.`} />
              <Rows>
                <ActionRow label="Agregar otra CLABE" onClick={() => push({ kind: "newBank" })} />
                <ActionRow label="Ver rentas" onClick={() => navigate("rentas")} />
              </Rows>
              <Help>Después, cambia la cuenta de cobro en las rentas que usan esa CLABE.</Help>
            </>
          ) : null}
          {invites.length > 0 ? (
            <>
              <SectionTitle>Te invitan a cobrar</SectionTitle>
              <Rows>
                {invites.map((invite) => (
                  <LedgerRow
                    key={invite._id}
                    name={invite.fromName}
                    amount={formatMoney(invite.rentCentavos)}
                    detail={`Quiere pagarte la renta de ${invite.unitLabel} con CoDi®`}
                    onClick={() => push({ kind: "received", inviteId: invite._id })}
                  />
                ))}
              </Rows>
            </>
          ) : null}
          {tenant && !rentals ? (rentalsError ? <LoadError error={rentalsError} /> : <Loading />) : null}
          {showTenant ? <TenantRentals rentals={payingRentals} pinned={pinsRent} /> : null}
          {extras.length > 0 ? <TenantExtras extras={extras} /> : null}
          {me && me.sentInvitesPending > 0 ? <SentInviteRows /> : null}

          {landlord ? (
            <>
              {showTenant ? <SectionTitle>Cobros</SectionTitle> : null}
              {!page || !leases ? (
                pageError || leasesError ? <LoadError error={pageError ?? leasesError} /> : <Loading />
              ) : settingUp ? (
                accounts ? <CollectionSetup accounts={accounts} /> : accountsError ? <LoadError error={accountsError} /> : <Loading />
              ) : nothingToCollect ? (
                <>
                  <LeadingHeader title="No tienes rentas activas" message="Cuando agregues una renta, aquí verás lo que cobras cada mes." />
                  <BottomBar>
                    <Primary onClick={() => push({ kind: "newLease" })}>Nueva renta</Primary>
                  </BottomBar>
                </>
              ) : (
                <>
                  <MonthLedger rows={page.rows} overdue={page.overdue} label={formatLongPeriod(page.period)} />
                  {upcoming.length > 0 ? (
                    <>
                      <SectionTitle>Próximas</SectionTitle>
                      <Rows>
                        {upcoming.map((l) => (
                          <LedgerRow key={l._id} name={l.tenantName} detail={leaseLine(l, page.today)} amount={formatMoney(l.rentCentavos)} onClick={() => push({ kind: "rental", leaseId: l._id, paying: false })} />
                        ))}
                      </Rows>
                    </>
                  ) : null}
                </>
              )}
            </>
          ) : null}

          {nothing && invites.length === 0 && me && me.sentInvitesPending === 0 ? (
            <>
              <LeadingHeader title="¿Cobras o pagas una renta?" message="Con la misma cuenta puedes hacer las dos cosas." />
              <Rows>
                <ChoiceRow icon="banknote" title="Cobro una renta" detail="Tu inquilino te paga con CoDi®, directo a tu cuenta." onClick={() => push({ kind: "newLease" })} />
                <ChoiceRow icon="house" title="Pago una renta" detail="Paga con CoDi® y arma tu historial de buen inquilino." onClick={() => push({ kind: "inviteLandlord" })} />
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
  const { data, error } = useQuery<SentInvite[]>("invites:listMine");
  if (!data) return error ? <LoadError error={error} /> : <Loading />;
  const pending = data.filter((i) => i.status === "pending");
  if (pending.length === 0) return null;
  return (
    <Rows>
      {pending.map((i) => (
        <LedgerRow key={i._id} avatar={false} name={`Invitación enviada a ${i.landlordName || "tu arrendador"}`} detail={`${i.unitLabel} · Pendiente`} amount={formatMoney(i.rentCentavos)} onClick={() => push({ kind: "sentInvites" })} />
      ))}
    </Rows>
  );
}

function CollectionSetup({ accounts }: { accounts: BankAccount[] }) {
  const { push } = useApp();
  const hasClabe = accounts.some(usableAccount);
  const active = accounts.some((a) => a.status === "ACTIVE");
  return (
    <>
      <LeadingHeader title="Empieza a cobrar" message="Dos pasos y tus inquilinos te pagan con CoDi®, directo a tu cuenta." />
      <Rows>
        <StatusRow title="Tu CLABE" status={active ? "Activa" : hasClabe ? "En validación" : accounts.length ? "No válida" : "Por agregar"} tone={active ? "paid" : accounts.length && !hasClabe ? "late" : "neutral"} detail={hasClabe && !active ? "Puedes crear tu renta mientras CoDi® valida tu cuenta." : undefined} />
        <StatusRow title="Tu primera renta" status="Por crear" tone="neutral" />
      </Rows>
      <BottomBar>
        {hasClabe ? <Primary onClick={() => push({ kind: "newLease" })}>Nueva renta</Primary> : <Primary onClick={() => push({ kind: "newBank" })}>Agregar CLABE</Primary>}
      </BottomBar>
    </>
  );
}

function TenantExtras({ extras }: { extras: { rental: TenantRental; charge: LeaseCharge }[] }) {
  const { push, today } = useApp();
  return (
    <section>
      <SectionTitle>Otros cobros</SectionTitle>
      <Rows>
        {extras.map(({ rental, charge }) => {
          const { text, late } = ledgerLine({ ...charge, kind: "rent" }, today, rental.unitLabel, false);
          return <LedgerRow key={charge._id} avatar={false} name={charge.label ?? "Otro cobro"} detail={text} late={late} amount={formatMoney(charge.amountCentavos)} onClick={() => push(paymentRoute(charge, rental.unitLabel, rental.landlordName, "tenant"))} />;
        })}
      </Rows>
      <Help>Elige un cobro para pagarlo con CoDi®.</Help>
    </section>
  );
}

/** The pinned payment action belongs to the one rent whose monthly charge is payable. */
function TenantRentals({ rentals, pinned }: { rentals: TenantRental[]; pinned: boolean }) {
  const { push, today } = useApp();
  return (
    <>
      {rentals.map((rental) => {
        const rent = dueRent(rental);
        const summary = rentStatus(rental, today);
        const pay = rent ? () => push(paymentRoute(rent, rental.unitLabel, rental.landlordName, "tenant")) : null;
        return (
          <section key={rental.leaseId} className="due-block">
            <RentDueSummary
              title={rentals.length > 1 ? rental.unitLabel : "Tu renta"}
              amount={formatMoney(summary.amountCentavos)}
              status={summary.text}
              detail={rentals.length === 1 ? `${rental.unitLabel} · ${rental.landlordName}` : rental.landlordName}
              late={summary.late}
              paid={summary.paid}
              onClick={() => push({ kind: "rental", leaseId: rental.leaseId, paying: true })}
            />
            {pay ? (
              pinned ? (
                <BottomBar>
                  <Primary onClick={pay}>{rentals.length === 1 ? "Pagar" : `Pagar renta de ${rental.unitLabel}`}</Primary>
                </BottomBar>
              ) : (
                <Secondary onClick={pay}>Pagar renta de {rental.unitLabel}</Secondary>
              )
            ) : null}
          </section>
        );
      })}
    </>
  );
}
