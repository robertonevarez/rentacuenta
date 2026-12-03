"use client";

import { useState } from "react";
import type { BankAccount, LeaseCharge, LeaseItem, ReceivedInvite, TenantItem, TenantLink, TenantRental, UnitItem } from "@/lib/app-types";
import { ledgerLine } from "@/lib/app-ledger";
import { isDate, isValidPhone, maskClabe, normalizePhone, pesosToCentavos, displayPhone } from "@/lib/app-validation";
import { formatLongPeriod, formatMoney, formatShortDate } from "@/lib/format";
import { useApp, useQuery } from "./app-context";
import { CopyButton, Empty, Field, LedgerRow, LoadError, Loading, MonthStrip, Row, Screen, SectionTitle, Select, SubmitBar, TextTabs, useAction } from "./ui";

const usable = (a: BankAccount) => a.status !== "REGISTER_FAILED" && a.status !== "ERROR";

/** Rentas: the rentals you collect and the ones you pay as ledger rows, then free properties and the ways to add. */
export function Rentas() {
  const { me, push } = useApp();
  const tenant = !!me?.isTenant;
  const { data: leases, error: leasesError } = useQuery<LeaseItem[]>("leases:list");
  const { data: units } = useQuery<UnitItem[]>("units:list");
  const { data: rentals } = useQuery<TenantRental[]>("charges:listForTenant", tenant ? {} : "skip");
  if (!leases) return <Screen title="Rentas">{leasesError ? <LoadError error={leasesError} /> : <Loading />}</Screen>;

  const active = leases.filter((l) => l.status === "active");
  const ended = leases.filter((l) => l.status !== "active");
  const free = (units ?? []).filter((u) => !u.archivedAt && !u.activeLeaseId);
  const paying = (rentals ?? []).filter((r) => r.status === "active");
  const endedPaying = (rentals ?? []).filter((r) => r.status !== "active");
  const both = active.length > 0 && paying.length > 0;

  if (active.length === 0 && paying.length === 0 && ended.length === 0 && endedPaying.length === 0 && free.length === 0) {
    return (
      <Screen title="Rentas">
        <Empty title="Todavía no tienes rentas" message="Aquí verás las rentas que cobras y las que pagas.">
          <ul className="ledger-rows">
            <Row title="Cobro una renta" detail="Tu inquilino te paga con CoDi, directo a tu cuenta." onClick={() => push({ kind: "newLease" })} />
            <Row title="Pago una renta" detail="Paga con CoDi y arma tu historial de buen inquilino." onClick={() => push({ kind: "inviteLandlord" })} />
          </ul>
        </Empty>
      </Screen>
    );
  }

  return (
    <Screen title="Rentas">
      {active.length > 0 ? (
        <>
          {both ? <SectionTitle>Cobras</SectionTitle> : null}
          <ul className="ledger-rows">
            {active.map((l) => (
              <LedgerRow key={l._id} name={l.tenantName} detail={`${l.unitLabel} · día ${l.dueDay}`} amount={formatMoney(l.rentCentavos)} onClick={() => push({ kind: "rental", leaseId: l._id, paying: false })} />
            ))}
          </ul>
        </>
      ) : null}
      {paying.length > 0 ? (
        <>
          {both ? <SectionTitle>Pagas</SectionTitle> : null}
          <ul className="ledger-rows">
            {paying.map((r) => (
              <LedgerRow key={r.leaseId} name={r.landlordName} detail={`${r.unitLabel} · día ${r.dueDay}`} amount={formatMoney(r.rentCentavos)} onClick={() => push({ kind: "rental", leaseId: r.leaseId, paying: true })} />
            ))}
          </ul>
        </>
      ) : null}
      {free.length > 0 ? (
        <>
          <SectionTitle>Propiedades libres</SectionTitle>
          <ul className="ledger-rows">
            {free.map((u) => (
              <LedgerRow key={u._id} name={u.label} detail={u.address ?? "Agrega una renta en esta propiedad"} onClick={() => push({ kind: "newLease", unitId: u._id })} />
            ))}
          </ul>
        </>
      ) : null}
      {ended.length + endedPaying.length > 0 ? (
        <>
          <SectionTitle>Rentas que terminaron</SectionTitle>
          <ul className="ledger-rows">
            {ended.map((l) => (
              <LedgerRow key={l._id} name={l.tenantName} detail={`${l.unitLabel} · ${l.endDate ? `terminó el ${formatShortDate(l.endDate)}` : "terminó"}`} onClick={() => push({ kind: "rental", leaseId: l._id, paying: false })} />
            ))}
            {endedPaying.map((r) => (
              <LedgerRow key={r.leaseId} name={r.landlordName} detail={`${r.unitLabel} · ${r.endDate ? `terminó el ${formatShortDate(r.endDate)}` : "terminó"}`} onClick={() => push({ kind: "rental", leaseId: r.leaseId, paying: true })} />
            ))}
          </ul>
        </>
      ) : null}
      <SectionTitle>Agregar</SectionTitle>
      <ul className="ledger-rows">
        <Row title="Cobro una renta" onClick={() => push({ kind: "newLease" })} />
        <Row title="Pago una renta" onClick={() => push({ kind: "inviteLandlord" })} />
        <Row title="Propiedad" onClick={() => push({ kind: "newUnit" })} />
        <Row title="Inquilino" onClick={() => push({ kind: "newTenant" })} />
      </ul>
    </Screen>
  );
}

function stripStates(charges: LeaseCharge[]): ("paid" | "late" | "due" | "none")[] {
  const rent = charges.filter((c) => c.kind === "rent").slice(0, 12).reverse();
  const states = rent.map((c) => (c.status === "paid" ? "paid" : c.status === "late" ? "late" : c.status === "scheduled" ? "none" : "due") as "paid" | "late" | "due" | "none");
  return [...Array<"none">(Math.max(0, 12 - states.length)).fill("none"), ...states];
}

/** A rental's detail: tabs "Pagos" | "Renta"; Pagos holds what is due, the last twelve months, other charges and the months. */
export function RentalScreen({ leaseId, paying }: { leaseId: string; paying: boolean }) {
  const { push, today } = useApp();
  const [tab, setTab] = useState<"pagos" | "renta">("pagos");
  const { data: leases } = useQuery<LeaseItem[]>("leases:list", paying ? "skip" : {});
  const { data: rentals } = useQuery<TenantRental[]>("charges:listForTenant", paying ? {} : "skip");
  const { data: leaseCharges, error } = useQuery<LeaseCharge[]>("charges:listForLease", paying ? "skip" : { leaseId });
  const lease = leases?.find((l) => l._id === leaseId);
  const rental = rentals?.find((r) => r.leaseId === leaseId);
  const charges = paying ? rental?.charges : leaseCharges;
  const isActive = paying ? rental?.status === "active" : lease?.status === "active";
  const title = paying ? rental?.unitLabel : lease?.tenantName;
  const subtitle = paying ? rental?.landlordName : lease?.unitLabel;
  if ((paying ? !rental : !lease) || !charges || !title) return <Screen title="Renta" back>{error ? <LoadError error={error} /> : <Loading />}</Screen>;

  const rentCharges = charges.filter((c) => c.kind === "rent");
  const extras = charges.filter((c) => c.kind === "extra");
  const unpaid = rentCharges.filter((c) => c.status !== "paid" && c.payable).sort((a, b) => a.dueDate.localeCompare(b.dueDate));
  const next = unpaid[0];
  const recent = rentCharges.slice(0, 12);
  const paidCount = recent.filter((c) => c.status === "paid").length;
  const nextLine = next ? ledgerLine(next, today) : null;
  const unitLabel = paying ? rental!.unitLabel : lease!.unitLabel;
  const personName = paying ? rental!.landlordName : lease!.tenantName;
  const sheet = (c: LeaseCharge) =>
    ({ kind: "pay", by: paying ? "tenant" : "landlord", chargeId: c._id, title: `${c.kind === "extra" ? (c.label ?? "Otro cobro") : `Renta de ${formatLongPeriod(c.period)}`} · ${unitLabel}`, amountCentavos: c.amountCentavos, who: paying ? `Para ${personName}` : `De ${personName}` }) as const;
  const open = (c: LeaseCharge) => (paying ? (c.status === "paid" ? () => push({ kind: "receipt", chargeId: c._id }) : c.payable ? () => push(sheet(c)) : undefined) : () => push({ kind: "charge", chargeId: c._id }));
  const rows = (list: LeaseCharge[], withMonth: boolean) => (
    <ul className="ledger-rows">
      {list.map((c) => {
        const line = ledgerLine({ ...c, kind: "rent" }, today, undefined, false);
        const name = c.kind === "extra" ? (c.label ?? "Otro cobro") : formatLongPeriod(c.period);
        return <LedgerRow key={c._id} name={withMonth ? name.charAt(0).toUpperCase() + name.slice(1) : name} detail={line.text} late={line.late} paid={c.status === "paid"} amount={formatMoney(c.amountCentavos)} onClick={open(c)} />;
      })}
    </ul>
  );

  return (
    <Screen title={title} lead={subtitle} back>
      {!isActive ? <p className="note">Esta renta ya no está activa.</p> : null}
      <TextTabs
        tabs={[
          { id: "pagos", label: "Pagos" },
          { id: "renta", label: "Renta" },
        ]}
        value={tab}
        onChange={setTab}
      />
      {tab === "pagos" ? (
        <>
          {isActive && next ? (
            <div className="app-due">
              <p className="ledger-month">{paying ? "Por pagar" : "Por cobrar"}</p>
              <p className="ledger-total">{formatMoney(next.amountCentavos)}</p>
              <p className={nextLine?.late ? "ledger-detail app-late" : "ledger-detail"}>
                {nextLine?.late ? <span className="app-dot" aria-hidden="true" /> : null}
                {nextLine?.text}
              </p>
              <div className="actions app-actions-start">
                <button type="button" className="button primary" onClick={() => push(sheet(next))}>{paying ? "Pagar" : "Cobrar ahora"}</button>
              </div>
            </div>
          ) : null}
          {recent.length > 0 ? (
            <>
              <SectionTitle>Últimos 12 meses</SectionTitle>
              <MonthStrip states={stripStates(charges)} />
              <p className="ledger-sub">{paidCount} de {recent.length} meses pagados</p>
            </>
          ) : null}
          {extras.length > 0 ? (
            <>
              <SectionTitle>Otros cobros</SectionTitle>
              {rows(extras, false)}
            </>
          ) : null}
          <SectionTitle>Pagos</SectionTitle>
          {rentCharges.length === 0 ? <p className="note">Todavía no hay cobros.</p> : rows(rentCharges, true)}
          <p className="note">{paying ? "Toca un mes pagado con CoDi para ver su recibo." : "Toca un mes para ver su cobro."}</p>
        </>
      ) : paying ? (
        <ul className="ledger-rows">
          <Row title="Arrendador" trailing={rental!.landlordName} />
          <Row title="Renta" trailing={formatMoney(rental!.rentCentavos)} />
          <Row title="Día de pago" trailing={String(rental!.dueDay)} />
          <Row title="Desde" trailing={formatShortDate(rental!.startDate)} />
          {rental!.endDate ? <Row title="Termina" trailing={formatShortDate(rental!.endDate)} /> : null}
        </ul>
      ) : (
        <>
          <ul className="ledger-rows">
            <Row title="Renta" trailing={formatMoney(lease!.rentCentavos)} />
            <Row title="Día de pago" trailing={String(lease!.dueDay)} />
            <Row title="Celular" trailing={displayPhone(lease!.tenantPhone)} />
            <Row title="Llega a" trailing={lease!.bankAccountAlias} />
            <Row title="Desde" trailing={formatShortDate(lease!.startDate)} />
            {lease!.endDate ? <Row title={isActive ? "Termina" : "Terminó"} trailing={formatShortDate(lease!.endDate)} /> : null}
          </ul>
          {isActive ? (
            <>
              <ul className="ledger-rows">
                <Row title="Nuevo cobro" onClick={() => push({ kind: "extra", leaseId })} />
                <Row title="Editar renta" onClick={() => push({ kind: "editLease", leaseId })} />
                <Row title="Editar inquilino" onClick={() => push({ kind: "editTenant", tenantId: lease!.tenantId })} />
              </ul>
              <TenantLinkSection leaseId={leaseId} />
              <ul className="ledger-rows">
                <Row title="Terminar renta" onClick={() => push({ kind: "endLease", leaseId })} />
              </ul>
            </>
          ) : null}
        </>
      )}
    </Screen>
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
    <Screen question title="Agregar propiedad" lead="El nombre con el que la reconoces: Depto 3, Casa Colima." back>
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
    <Screen question title="Agregar inquilino" back>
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
    <Screen question title="Nueva renta" lead="Dos pasos y tu inquilino te paga con CoDi, directo a tu cuenta." back>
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
  if (!lease || !accounts) return <Screen question title="Editar renta" back><Loading /></Screen>;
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
    <Screen question title="Editar renta" lead="El cobro de este mes se ajusta mientras siga sin pagar." back>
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
  if (!tenant) return <Screen question title="Editar inquilino" back><Loading /></Screen>;
  const nameValue = name ?? tenant.name;
  const phoneValue = phone ?? displayPhone(tenant.phone);
  return (
    <Screen question title="Editar inquilino" back>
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
    <Screen question title="Terminar renta" lead="Tu inquilino ya no verá cobros después de esa fecha. Lo ya cobrado se queda en tu historial." back>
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
    <Screen question title="Invitar a mi arrendador" lead="Paga con CoDi y arma tu historial de buen inquilino. Tu arrendador cobra directo a su cuenta." back>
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
