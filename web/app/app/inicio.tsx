"use client";

import type { ChargesPage, TenantRental } from "@/lib/app-types";
import { formatLongPeriod, formatMoney, formatShortDate } from "@/lib/format";
import { useApp, useQuery } from "./app-context";
import { ChargeList } from "./screens-charges";
import { Badge, Empty, LoadError, Loading, Row, Screen, SectionTitle } from "./ui";

/** Inicio: what you collect this month, what you owe, and the invitations waiting for an answer. */
export function Inicio() {
  const { me, push, setTab } = useApp();
  const landlord = !!me?.isLandlord;
  const tenant = !!me?.isTenant;
  const { data: page, error: pageError } = useQuery<ChargesPage>("charges:listForLandlord", landlord ? {} : "skip");
  const { data: rentals, error: rentalsError } = useQuery<TenantRental[]>("charges:listForTenant", tenant ? {} : "skip");
  const invites = me?.pendingInvites ?? [];
  const firstName = me?.user.name.split(" ")[0] ?? "";

  const collected = page ? page.rows.filter((r) => r.status === "paid").reduce((sum, r) => sum + r.amountCentavos, 0) : 0;
  const due = page ? page.rows.reduce((sum, r) => sum + r.amountCentavos, 0) : 0;
  const nothing = !landlord && !tenant;

  return (
    <Screen title={firstName ? `Hola, ${firstName}` : "Inicio"}>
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

      {landlord ? (
        <>
          <SectionTitle>Cobros</SectionTitle>
          {!page ? (
            pageError ? <LoadError error={pageError} /> : <Loading />
          ) : (
            <>
              <p className="ledger-total-value app-total" aria-label={`${formatMoney(collected)} cobrado de ${formatMoney(due)}`}>
                {formatMoney(collected)} <span className="note">cobrado de {formatMoney(due)} · {formatLongPeriod(page.period)}</span>
              </p>
              {page.overdue.length > 0 ? (
                <>
                  <SectionTitle>Atrasados</SectionTitle>
                  <ChargeList rows={page.overdue} />
                </>
              ) : null}
              {page.rows.length > 0 ? (
                <>
                  <SectionTitle>Este mes</SectionTitle>
                  <ChargeList rows={page.rows} />
                </>
              ) : (
                <p className="note">Cuando agregues una renta, aquí verás lo que cobras cada mes.</p>
              )}
              {page.hasHistory ? (
                <div className="actions app-actions-start">
                  <button type="button" className="button secondary" onClick={() => push({ kind: "history" })}>Historial</button>
                </div>
              ) : null}
            </>
          )}
        </>
      ) : null}

      {tenant ? (
        <>
          <SectionTitle>Tu renta</SectionTitle>
          {!rentals ? rentalsError ? <LoadError error={rentalsError} /> : <Loading /> : <TenantRentals rentals={rentals} />}
        </>
      ) : null}

      {nothing && invites.length === 0 ? (
        <Empty title="¿Cobras o pagas una renta?" message="Con la misma cuenta puedes hacer las dos cosas.">
          <div className="actions app-actions-start">
            <button type="button" className="button primary" onClick={() => setTab("rentas")}>
              Cobro una renta
            </button>
            <button type="button" className="button secondary" onClick={() => push({ kind: "inviteLandlord" })}>
              Pago una renta
            </button>
          </div>
          <p className="note">Tu inquilino te paga con CoDi, directo a tu cuenta. Si pagas renta, invita a tu arrendador y arma tu historial de buen inquilino.</p>
        </Empty>
      ) : null}
    </Screen>
  );
}

function TenantRentals({ rentals }: { rentals: TenantRental[] }) {
  const { push, today } = useApp();
  const active = rentals.filter((r) => r.status === "active");
  if (active.length === 0) return <p className="note">No tienes rentas activas.</p>;
  return (
    <>
      {active.map((rental) => {
        const unpaid = rental.charges.filter((c) => c.status !== "paid" && c.payable);
        return (
          <div key={rental.leaseId}>
            <h3>{rental.unitLabel} · {rental.landlordName}</h3>
            {unpaid.length === 0 ? <p className="note">Estás al corriente. Paga con CoDi y arma tu historial de buen inquilino.</p> : <p className="note">Toca un cobro para pagarlo con CoDi.</p>}
            <ul className="ledger-rows">
              {unpaid.map((c) => (
                <Row
                  key={c._id}
                  title={c.kind === "extra" ? (c.label ?? "Otro cobro") : `Renta de ${formatLongPeriod(c.period)}`}
                  trailing={formatMoney(c.amountCentavos)}
                  status={<Badge badge={c.status === "late" ? "Atrasado" : "Pendiente"} />}
                  detail={c.dueDate === today ? "Vence hoy" : c.dueDate < today ? `Venció el ${formatShortDate(c.dueDate)}` : `Vence el ${formatShortDate(c.dueDate)}`}
                  onClick={() => push({ kind: "pay", by: "tenant", chargeId: c._id, payKind: "push", title: `${rental.unitLabel} · ${rental.landlordName}` })}
                />
              ))}
            </ul>
            <div className="actions app-actions-start">
              <button type="button" className="button secondary" onClick={() => push({ kind: "rental", leaseId: rental.leaseId, paying: true })}>
                Ver renta
              </button>
            </div>
          </div>
        );
      })}
    </>
  );
}
