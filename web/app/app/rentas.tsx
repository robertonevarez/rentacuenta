"use client";

import { useState } from "react";
import type { BankAccount, LeaseCharge, LeaseItem, ReceivedInvite, TenantItem, TenantLink, TenantRental, UnitItem } from "@/lib/app-types";
import { isDate, isValidPhone, maskClabe, normalizePhone, pesosToCentavos, displayPhone } from "@/lib/app-validation";
import { formatLongPeriod, formatMoney, formatShortDate } from "@/lib/format";
import { useApp, useQuery } from "./app-context";
import { Badge, CopyButton, Empty, Field, LoadError, Loading, Row, Screen, SectionTitle, Select, SubmitBar, useAction } from "./ui";

const usable = (a: BankAccount) => a.status !== "REGISTER_FAILED" && a.status !== "ERROR";

/** Rentas: the rentals you collect and the ones you pay. */
export function Rentas() {
  const { me, push } = useApp();
  const landlord = !!me?.isLandlord;
  const tenant = !!me?.isTenant;
  const { data: leases, error: leasesError } = useQuery<LeaseItem[]>("leases:list");
  const { data: units } = useQuery<UnitItem[]>("units:list");
  const { data: rentals } = useQuery<TenantRental[]>("charges:listForTenant", tenant ? {} : "skip");
  if (!leases) return <Screen title="Rentas">{leasesError ? <LoadError error={leasesError} /> : <Loading />}</Screen>;

  const active = leases.filter((l) => l.status === "active");
  const ended = leases.filter((l) => l.status !== "active");
  const free = (units ?? []).filter((u) => !u.archivedAt && !u.activeLeaseId);
  const paying = (rentals ?? []).filter((r) => r.status === "active");

  if (!landlord && !tenant && leases.length === 0 && (units ?? []).length === 0) {
    return (
      <Screen title="Rentas">
        <Empty title="Todavía no tienes rentas" message="Aquí verás las rentas que cobras y las que pagas.">
          <div className="actions app-actions-start">
            <button type="button" className="button primary" onClick={() => push({ kind: "newUnit" })}>Cobro una renta</button>
            <button type="button" className="button secondary" onClick={() => push({ kind: "inviteLandlord" })}>Pago una renta</button>
          </div>
        </Empty>
      </Screen>
    );
  }

  return (
    <Screen title="Rentas">
      {active.length > 0 ? (
        <>
          <SectionTitle>Cobras</SectionTitle>
          <ul className="ledger-rows">
            {active.map((l) => (
              <Row
                key={l._id}
                title={`${l.unitLabel} · ${l.tenantName}`}
                trailing={formatMoney(l.rentCentavos)}
                detail={`Día ${l.dueDay} · llega a ${l.bankAccountAlias}`}
                onClick={() => push({ kind: "rental", leaseId: l._id, paying: false })}
              />
            ))}
          </ul>
        </>
      ) : null}
      {paying.length > 0 ? (
        <>
          <SectionTitle>Pagas</SectionTitle>
          <ul className="ledger-rows">
            {paying.map((r) => (
              <Row
                key={r.leaseId}
                title={`${r.unitLabel} · ${r.landlordName}`}
                trailing={formatMoney(r.rentCentavos)}
                detail={`Día ${r.dueDay}`}
                onClick={() => push({ kind: "rental", leaseId: r.leaseId, paying: true })}
              />
            ))}
          </ul>
        </>
      ) : null}
      {free.length > 0 ? (
        <>
          <SectionTitle>Propiedades libres</SectionTitle>
          <ul className="ledger-rows">
            {free.map((u) => (
              <Row key={u._id} title={u.label} detail={u.address ?? "Agrega una renta en esta propiedad"} onClick={() => push({ kind: "newLease", unitId: u._id })} />
            ))}
          </ul>
        </>
      ) : null}
      {ended.length > 0 ? (
        <>
          <SectionTitle>Rentas que terminaron</SectionTitle>
          <ul className="ledger-rows">
            {ended.map((l) => (
              <Row key={l._id} title={`${l.unitLabel} · ${l.tenantName}`} detail={l.endDate ? `Terminó el ${formatShortDate(l.endDate)}` : "Terminó"} onClick={() => push({ kind: "rental", leaseId: l._id, paying: false })} />
            ))}
          </ul>
        </>
      ) : null}
      {active.length === 0 && paying.length === 0 ? <p className="note">Tu inquilino te paga con CoDi, directo a tu cuenta.</p> : null}
      <div className="actions app-actions-start">
        <button type="button" className="button primary" onClick={() => push({ kind: "newLease" })}>Nueva renta</button>
        <button type="button" className="button secondary" onClick={() => push({ kind: "newUnit" })}>Agregar propiedad</button>
        <button type="button" className="button secondary" onClick={() => push({ kind: "newTenant" })}>Agregar inquilino</button>
        <button type="button" className="button secondary" onClick={() => push({ kind: "inviteLandlord" })}>Invitar a mi arrendador</button>
      </div>
    </Screen>
  );
}

/** A rental's detail: its charges, and as the landlord the link for the tenant and the actions on the lease. */
export function RentalScreen({ leaseId, paying }: { leaseId: string; paying: boolean }) {
  const { push, today } = useApp();
  const { data: leases } = useQuery<LeaseItem[]>("leases:list", paying ? "skip" : {});
  const { data: rentals } = useQuery<TenantRental[]>("charges:listForTenant", paying ? {} : "skip");
  const { data: leaseCharges, error } = useQuery<LeaseCharge[]>("charges:listForLease", paying ? "skip" : { leaseId });
  const lease = leases?.find((l) => l._id === leaseId);
  const rental = rentals?.find((r) => r.leaseId === leaseId);

  if (paying) {
    if (!rental) return <Screen title="Renta" back><Loading /></Screen>;
    return (
      <Screen title={rental.unitLabel} lead={`${rental.landlordName} · ${formatMoney(rental.rentCentavos)} al mes, día ${rental.dueDay}`} back>
        <SectionTitle>Cobros</SectionTitle>
        <LeaseChargeList charges={rental.charges} today={today} title={`${rental.unitLabel} · ${rental.landlordName}`} by="tenant" />
      </Screen>
    );
  }
  if (!lease) return <Screen title="Renta" back>{error ? <LoadError error={error} /> : <Loading />}</Screen>;
  const isActive = lease.status === "active";
  return (
    <Screen title={lease.unitLabel} lead={`${lease.tenantName} · ${formatMoney(lease.rentCentavos)} al mes, día ${lease.dueDay}`} back>
      {!isActive ? <p className="note">Esta renta ya no está activa.</p> : null}
      <ul className="ledger-rows">
        <Row title="Inquilino" trailing={lease.tenantName} detail={displayPhone(lease.tenantPhone)} />
        <Row title="Llega a" trailing={lease.bankAccountAlias} />
        <Row title="Desde" trailing={formatShortDate(lease.startDate)} detail={lease.endDate ? `Termina el ${formatShortDate(lease.endDate)}` : undefined} />
      </ul>
      {isActive ? <TenantLinkSection leaseId={leaseId} /> : null}
      <SectionTitle>Cobros</SectionTitle>
      {leaseCharges ? <LeaseChargeList charges={leaseCharges} today={today} title={lease.unitLabel} by="landlord" /> : <Loading />}
      {isActive ? (
        <div className="actions app-actions-start">
          <button type="button" className="button primary" onClick={() => push({ kind: "extra", leaseId })}>Nuevo cobro</button>
          <button type="button" className="button secondary" onClick={() => push({ kind: "editLease", leaseId })}>Editar renta</button>
          <button type="button" className="button secondary" onClick={() => push({ kind: "editTenant", tenantId: lease.tenantId })}>Editar inquilino</button>
          <button type="button" className="button secondary" onClick={() => push({ kind: "endLease", leaseId })}>Terminar renta</button>
        </div>
      ) : null}
    </Screen>
  );
}

function LeaseChargeList({ charges, today, title, by }: { charges: LeaseCharge[]; today: string; title: string; by: "landlord" | "tenant" }) {
  const { push } = useApp();
  if (charges.length === 0) return <p className="note">Todavía no hay cobros.</p>;
  return (
    <ul className="ledger-rows">
      {charges.map((c) => {
        const badge = c.status === "paid" ? (c.paidVia === "declared" ? "Pagado · sin CoDi" : "Pagado") : c.status === "late" ? "Atrasado" : "Pendiente";
        const name = c.kind === "extra" ? (c.label ?? "Otro cobro") : formatLongPeriod(c.period);
        const detail = c.status === "paid" ? (c.paidDate ? `Pagado el ${formatShortDate(c.paidDate)}` : "") : c.dueDate < today ? `Venció el ${formatShortDate(c.dueDate)}` : `Vence el ${formatShortDate(c.dueDate)}`;
        const onClick =
          by === "landlord"
            ? () => push({ kind: "charge", chargeId: c._id })
            : c.status === "paid"
              ? () => push({ kind: "receipt", chargeId: c._id })
              : c.payable
                ? () => push({ kind: "pay", by: "tenant", chargeId: c._id, payKind: "push", title })
                : undefined;
        return <Row key={c._id} title={name} trailing={formatMoney(c.amountCentavos)} status={<Badge badge={badge} />} detail={detail} onClick={onClick} />;
      })}
    </ul>
  );
}

/** The tenant's page link: with it the tenant sees the rent and pays with CoDi, without an account. */
function TenantLinkSection({ leaseId }: { leaseId: string }) {
  const { api } = useApp();
  const { data: link } = useQuery<TenantLink | null>("tenantLinks:getForLease", { leaseId });
  const regenerate = useAction();
  const [fresh, setFresh] = useState<TenantLink | null>(null);
  const shown = fresh ?? link;
  return (
    <>
      <SectionTitle>Enlace para tu inquilino</SectionTitle>
      <p className="note">Con este enlace tu inquilino ve su renta y paga con CoDi, sin descargar la app.</p>
      {shown ? <p className="app-link">{shown.url}</p> : null}
      <div className="actions app-actions-start">
        {shown ? <CopyButton text={shown.url} /> : null}
        <button type="button" className="button secondary" disabled={regenerate.working} onClick={() => regenerate.run(async () => setFresh(await api<TenantLink>("tenantLinks:regenerate", { leaseId })))}>
          {shown ? "Generar nuevo enlace" : "Generar enlace"}
        </button>
      </div>
      {shown ? <p className="note">Si generas uno nuevo, el enlace anterior deja de funcionar.</p> : null}
      {regenerate.error ? <p className="error-text" role="alert">{regenerate.error}</p> : null}
    </>
  );
}

export function NewUnitScreen() {
  const { api, pop } = useApp();
  const [label, setLabel] = useState("");
  const [address, setAddress] = useState("");
  const { working, error, run } = useAction();
  return (
    <Screen title="Agregar propiedad" lead="El nombre con el que la reconoces: Depto 3, Casa Colima." back>
      <form
        onSubmit={async (e) => {
          e.preventDefault();
          if (await run(() => api("units:create", { label: label.trim(), ...(address.trim() ? { address: address.trim() } : {}) }))) pop();
        }}
      >
        <Field label="Nombre" value={label} onChange={setLabel} maxLength={60} autoFocus />
        <Field label="Dirección (opcional)" value={address} onChange={setAddress} maxLength={120} />
        <SubmitBar label="Agregar" working={working} disabled={label.trim().length === 0} error={error} onCancel={pop} />
      </form>
    </Screen>
  );
}

export function NewTenantScreen() {
  const { api, pop } = useApp();
  const [name, setName] = useState("");
  const [phone, setPhone] = useState("");
  const { working, error, run } = useAction();
  return (
    <Screen title="Agregar inquilino" back>
      <form
        onSubmit={async (e) => {
          e.preventDefault();
          if (await run(() => api("tenants:create", { name: name.trim(), phone: normalizePhone(phone) }))) pop();
        }}
      >
        <Field label="Nombre y apellidos" value={name} onChange={setName} maxLength={80} autoFocus />
        <Field label="Celular" value={phone} onChange={setPhone} inputMode="tel" placeholder="55 1234 5678" />
        <SubmitBar label="Agregar" working={working} disabled={name.trim().length < 2 || !isValidPhone(phone)} error={error} onCancel={pop} />
      </form>
    </Screen>
  );
}

/** "Nueva renta": a property, a tenant, the account the rent arrives in, the amount, the pay day and the start. */
export function NewLeaseScreen({ unitId: initialUnit }: { unitId?: string }) {
  const { api, pop, push, today } = useApp();
  const { data: units } = useQuery<UnitItem[]>("units:list");
  const { data: tenants } = useQuery<TenantItem[]>("tenants:list");
  const { data: accounts } = useQuery<BankAccount[]>("bankAccounts:listMine");
  const [unitId, setUnitId] = useState(initialUnit ?? "");
  const [tenantId, setTenantId] = useState("");
  const [bankAccountId, setBankAccountId] = useState("");
  const [rent, setRent] = useState("");
  const [dueDay, setDueDay] = useState("1");
  const [startDate, setStartDate] = useState(today);
  const { working, error, run } = useAction();
  if (!units || !tenants || !accounts) return <Screen title="Nueva renta" back><Loading /></Screen>;

  const freeUnits = units.filter((u) => !u.archivedAt && !u.activeLeaseId);
  const goodAccounts = accounts.filter(usable);
  const centavos = pesosToCentavos(rent);
  const day = Number(dueDay);
  const valid = unitId && tenantId && bankAccountId && centavos !== null && Number.isInteger(day) && day >= 1 && day <= 31 && isDate(startDate);

  const missing = freeUnits.length === 0 ? "unit" : tenants.length === 0 ? "tenant" : goodAccounts.length === 0 ? "bank" : null;
  if (missing) {
    const copy = {
      unit: ["Primero agrega una propiedad", "Una renta va sobre una propiedad: Depto 3, Casa Colima.", "Agregar propiedad", () => push({ kind: "newUnit" })],
      tenant: ["Ahora agrega a tu inquilino", "Su celular es con el que le llegan los cobros de CoDi.", "Agregar inquilino", () => push({ kind: "newTenant" })],
      bank: ["Agrega la cuenta donde cobras", "La CLABE donde quieres recibir la renta, directo de tu inquilino.", "Agregar CLABE", () => push({ kind: "newBank" })],
    } as const;
    const [title, lead, action, go] = copy[missing];
    return (
      <Screen title={title} lead={lead} back>
        <div className="actions app-actions-start">
          <button type="button" className="button primary" onClick={go}>{action}</button>
        </div>
      </Screen>
    );
  }

  return (
    <Screen title="Nueva renta" lead="Dos pasos y tu inquilino te paga con CoDi, directo a tu cuenta." back>
      <form
        onSubmit={async (e) => {
          e.preventDefault();
          if (centavos === null) return;
          if (await run(() => api("leases:create", { unitId, tenantId, bankAccountId, rentCentavos: centavos, dueDay: day, startDate }))) pop();
        }}
      >
        <Select label="Propiedad" value={unitId} onChange={setUnitId} placeholder="Elige una propiedad" options={freeUnits.map((u) => ({ value: u._id, label: u.label }))} />
        <Select label="Inquilino" value={tenantId} onChange={setTenantId} placeholder="Elige un inquilino" options={tenants.map((t) => ({ value: t._id, label: `${t.name} · ${displayPhone(t.phone)}` }))} />
        <Select label="Llega a" value={bankAccountId} onChange={setBankAccountId} placeholder="Elige una cuenta" options={goodAccounts.map((a) => ({ value: a._id, label: `${a.alias} ${maskClabe(a.clabe)}` }))} />
        <Field label="Renta por mes (pesos)" value={rent} onChange={setRent} inputMode="decimal" placeholder="8500" />
        <Field label="Día de pago" type="number" min={1} max={31} value={dueDay} onChange={setDueDay} inputMode="numeric" />
        <Field label="Empieza el" type="date" value={startDate} onChange={setStartDate} />
        <SubmitBar label="Crear renta" working={working} disabled={!valid} error={error} onCancel={pop} />
      </form>
    </Screen>
  );
}

export function EditLeaseScreen({ leaseId }: { leaseId: string }) {
  const { api, pop } = useApp();
  const { data: leases } = useQuery<LeaseItem[]>("leases:list");
  const { data: accounts } = useQuery<BankAccount[]>("bankAccounts:listMine");
  const lease = leases?.find((l) => l._id === leaseId);
  if (!lease || !accounts) return <Screen title="Editar renta" back><Loading /></Screen>;
  return <EditLeaseForm lease={lease} accounts={accounts.filter(usable)} onDone={pop} api={api} />;
}

function EditLeaseForm({ lease, accounts, onDone, api }: { lease: LeaseItem; accounts: BankAccount[]; onDone: () => void; api: <T>(p: string, a?: Record<string, unknown>) => Promise<T> }) {
  const [rent, setRent] = useState(String(lease.rentCentavos / 100));
  const [dueDay, setDueDay] = useState(String(lease.dueDay));
  const [bankAccountId, setBankAccountId] = useState(lease.bankAccountId);
  const { working, error, run } = useAction();
  const centavos = pesosToCentavos(rent);
  const day = Number(dueDay);
  const valid = centavos !== null && Number.isInteger(day) && day >= 1 && day <= 31;
  return (
    <Screen title="Editar renta" lead="El cobro de este mes se ajusta mientras siga sin pagar." back>
      <form
        onSubmit={async (e) => {
          e.preventDefault();
          if (centavos === null) return;
          const changes: Record<string, unknown> = {};
          if (centavos !== lease.rentCentavos) changes.rentCentavos = centavos;
          if (day !== lease.dueDay) changes.dueDay = day;
          if (bankAccountId !== lease.bankAccountId) changes.bankAccountId = bankAccountId;
          if (Object.keys(changes).length === 0 || (await run(() => api("leases:update", { leaseId: lease._id, ...changes })))) onDone();
        }}
      >
        <Field label="Renta por mes (pesos)" value={rent} onChange={setRent} inputMode="decimal" />
        <Field label="Día de pago" type="number" min={1} max={31} value={dueDay} onChange={setDueDay} inputMode="numeric" />
        <Select label="Llega a" value={bankAccountId} onChange={setBankAccountId} options={accounts.map((a) => ({ value: a._id, label: `${a.alias} ${maskClabe(a.clabe)}` }))} />
        <SubmitBar label="Guardar" working={working} disabled={!valid} error={error} onCancel={onDone} />
      </form>
    </Screen>
  );
}

export function EditTenantScreen({ tenantId }: { tenantId: string }) {
  const { api, pop } = useApp();
  const { data: tenants } = useQuery<TenantItem[]>("tenants:list");
  const tenant = tenants?.find((t) => t._id === tenantId);
  const [name, setName] = useState<string | null>(null);
  const [phone, setPhone] = useState<string | null>(null);
  const { working, error, run } = useAction();
  if (!tenant) return <Screen title="Editar inquilino" back><Loading /></Screen>;
  const nameValue = name ?? tenant.name;
  const phoneValue = phone ?? displayPhone(tenant.phone);
  return (
    <Screen title="Editar inquilino" back>
      <form
        onSubmit={async (e) => {
          e.preventDefault();
          const changes: Record<string, unknown> = {};
          if (nameValue.trim() !== tenant.name) changes.name = nameValue.trim();
          if (normalizePhone(phoneValue) !== tenant.phone) changes.phone = normalizePhone(phoneValue);
          if (Object.keys(changes).length === 0 || (await run(() => api("tenants:update", { tenantId, ...changes })))) pop();
        }}
      >
        <Field label="Nombre y apellidos" value={nameValue} onChange={setName} maxLength={80} />
        <Field label="Celular" value={phoneValue} onChange={setPhone} inputMode="tel" hint={tenant.hasAccount ? "Ya tiene cuenta: cambiar el celular no cambia su cuenta." : undefined} />
        <SubmitBar label="Guardar" working={working} disabled={nameValue.trim().length < 2 || !isValidPhone(phoneValue)} error={error} onCancel={pop} />
      </form>
    </Screen>
  );
}

/** "Terminar renta": a date today or earlier ends it now; a later one keeps it running until then. */
export function EndLeaseScreen({ leaseId }: { leaseId: string }) {
  const { api, pop, home, today } = useApp();
  const [endDate, setEndDate] = useState(today);
  const { working, error, run } = useAction();
  return (
    <Screen title="Terminar renta" lead="Tu inquilino ya no verá cobros después de esa fecha. Lo ya cobrado se queda en tu historial." back>
      <form
        onSubmit={async (e) => {
          e.preventDefault();
          if (await run(() => api("leases:end", { leaseId, endDate }))) home();
        }}
      >
        <Field label="Termina el" type="date" value={endDate} onChange={setEndDate} />
        <SubmitBar label="Terminar renta" working={working} disabled={!isDate(endDate)} error={error} onCancel={pop} />
      </form>
    </Screen>
  );
}

/** A tenant invites their landlord to collect the rent in the app; the landlord gets a link and, if they have an account, an invitation. */
export function InviteLandlordScreen() {
  const { api, pop, today } = useApp();
  const [phone, setPhone] = useState("");
  const [name, setName] = useState("");
  const [unitLabel, setUnitLabel] = useState("");
  const [rent, setRent] = useState("");
  const [dueDay, setDueDay] = useState("1");
  const [startDate, setStartDate] = useState(today);
  const [created, setCreated] = useState<{ url: string } | null>(null);
  const { working, error, run } = useAction();
  const centavos = pesosToCentavos(rent);
  const day = Number(dueDay);
  const valid = isValidPhone(phone) && unitLabel.trim().length > 0 && centavos !== null && Number.isInteger(day) && day >= 1 && day <= 31 && isDate(startDate);
  if (created) {
    return (
      <Screen title="Invitación enviada" lead="Mándale este enlace a tu arrendador para que vea tu renta y empiece a cobrarla con CoDi." back>
        <p className="app-link">{created.url}</p>
        <div className="actions app-actions-start">
          <CopyButton text={created.url} />
          <button type="button" className="button secondary" onClick={pop}>Listo</button>
        </div>
      </Screen>
    );
  }
  return (
    <Screen title="Invitar a mi arrendador" lead="Paga con CoDi y arma tu historial de buen inquilino. Tu arrendador cobra directo a su cuenta." back>
      <form
        onSubmit={async (e) => {
          e.preventDefault();
          if (centavos === null) return;
          await run(async () => {
            const r = await api<{ url: string }>("invites:create", {
              landlordPhone: normalizePhone(phone),
              unitLabel: unitLabel.trim(),
              rentCentavos: centavos,
              dueDay: day,
              startDate,
              ...(name.trim() ? { landlordName: name.trim() } : {}),
            });
            setCreated(r);
          });
        }}
      >
        <Field label="Celular de tu arrendador" value={phone} onChange={setPhone} inputMode="tel" placeholder="55 1234 5678" />
        <Field label="Su nombre (opcional)" value={name} onChange={setName} maxLength={80} />
        <Field label="Propiedad" value={unitLabel} onChange={setUnitLabel} hint="Cómo la llamas: Depto 3." maxLength={60} />
        <Field label="Renta por mes (pesos)" value={rent} onChange={setRent} inputMode="decimal" />
        <Field label="Día de pago" type="number" min={1} max={31} value={dueDay} onChange={setDueDay} inputMode="numeric" />
        <Field label="Pagas desde" type="date" value={startDate} onChange={setStartDate} />
        <SubmitBar label="Enviar invitación" working={working} disabled={!valid} error={error} onCancel={pop} />
      </form>
    </Screen>
  );
}

/** An invitation to collect a tenant's rent: choose the account it arrives in and accept, or decline. */
export function ReceivedInviteScreen({ inviteId }: { inviteId: string }) {
  const { api, pop, push, home } = useApp();
  const { data: invites, error } = useQuery<ReceivedInvite[]>("invites:listForMe");
  const { data: accounts } = useQuery<BankAccount[]>("bankAccounts:listMine");
  const [bankAccountId, setBankAccountId] = useState("");
  const accept = useAction();
  const decline = useAction();
  const invite = invites?.find((i) => i._id === inviteId);
  if (!invites || !accounts) return <Screen title="Invitación" back>{error ? <LoadError error={error} /> : <Loading />}</Screen>;
  if (!invite) return <Screen title="Invitación" lead="Esta invitación ya no está disponible." back>{null}</Screen>;
  const good = accounts.filter(usable);
  return (
    <Screen title={`${invite.fromName} quiere pagarte con CoDi`} lead={`${invite.unitLabel} · ${formatMoney(invite.rentCentavos)} al mes, día ${invite.dueDay}, desde el ${formatShortDate(invite.startDate)}.`} back>
      {good.length === 0 ? (
        <>
          <p className="note">Primero agrega la CLABE donde quieres recibir la renta.</p>
          <div className="actions app-actions-start">
            <button type="button" className="button primary" onClick={() => push({ kind: "newBank" })}>Agregar CLABE</button>
          </div>
        </>
      ) : (
        <form
          onSubmit={async (e) => {
            e.preventDefault();
            let leaseId = "";
            const ok = await accept.run(async () => {
              const r = await api<{ leaseId: string }>("invites:accept", { inviteId, bankAccountId });
              leaseId = r.leaseId;
            });
            if (ok) {
              home();
              push({ kind: "rental", leaseId, paying: false });
            }
          }}
        >
          <Select label="Llega a" value={bankAccountId} onChange={setBankAccountId} placeholder="Elige una cuenta" options={good.map((a) => ({ value: a._id, label: `${a.alias} ${maskClabe(a.clabe)}` }))} />
          <SubmitBar label="Aceptar y cobrar" working={accept.working} disabled={!bankAccountId} error={accept.error} />
          <div className="actions app-actions-start">
            <button type="button" className="button secondary" disabled={decline.working} onClick={async () => { if (await decline.run(() => api("invites:decline", { inviteId }))) pop(); }}>
              Rechazar
            </button>
          </div>
          {decline.error ? <p className="error-text" role="alert">{decline.error}</p> : null}
        </form>
      )}
    </Screen>
  );
}
