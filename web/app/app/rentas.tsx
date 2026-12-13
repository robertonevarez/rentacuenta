"use client";

import { useId, useRef, useState, type ReactNode } from "react";
import type { BankAccount, LeaseCharge, LeaseItem, ReceivedInvite, TenantItem, TenantLink, TenantRental, UnitItem } from "@/lib/app-types";
import { leaseLine, ledgerLine } from "@/lib/app-ledger";
import { isDate, isValidPhone, maskClabe, normalizePhone, pesosToCentavos, displayPhone, usableAccount } from "@/lib/app-validation";
import { formatLongPeriod, formatMoney, formatShortDate, monthName } from "@/lib/format";
import { paymentRoute, useApp, useQuery } from "./app-context";
import { monthTitle } from "./screens-charges";
import { SketchIcon, type IconName } from "../_components/sketch-icon";
import { ActionRow, BottomBar, ChoiceRow, CopyRow, ErrorLine, Help, IconButton, Input, LeadingHeader, LedgerRow, LoadError, Loading, MonthStrip, Options, Primary, QuestionFlow, RentDueSummary, Rows, Screen, Secondary, SectionTitle, Sheet, TextTabs, ValueRow, Wheel, useAction, type Question } from "./ui";

/** The "+" of Rentas. */
function AddMenu() {
  const { push } = useApp();
  const [open, setOpen] = useState(false);
  const menuId = useId();
  const menu = useRef<HTMLDivElement>(null);
  const items: [IconName, string, () => void][] = [
    ["file-text", "Nueva renta", () => push({ kind: "newLease" })],
    ["house", "Agregar propiedad", () => push({ kind: "newUnit" })],
    ["user-plus", "Agregar inquilino", () => push({ kind: "newTenant" })],
    ["smartphone", "Pago una renta", () => push({ kind: "inviteLandlord" })],
  ];
  return (
    <div
      ref={menu}
      className="nav-menu"
      onBlur={(event) => {
        if (!event.currentTarget.contains(event.relatedTarget)) setOpen(false);
      }}
      onKeyDown={(event) => {
        if (event.key !== "Escape" || !open) return;
        setOpen(false);
        menu.current?.querySelector("button")?.focus();
      }}
    >
      <IconButton icon="plus" label="Agregar" expanded={open} controls={menuId} onClick={() => setOpen(!open)} />
      <ul id={menuId} className="menu" hidden={!open}>
        {items.map(([icon, label, go]) => (
          <li key={label}>
            <button type="button" onClick={go}>
              <SketchIcon name={icon} />
              {label}
            </button>
          </li>
        ))}
      </ul>
    </div>
  );
}

/** Rentas: the rentals you collect and the ones you pay as ledger rows, then free properties and the ways to add. */
export function Rentas() {
  const { me, push, today } = useApp();
  const tenant = !!me?.isTenant;
  const { data: leases, error: leasesError } = useQuery<LeaseItem[]>("leases:list");
  const { data: units, error: unitsError } = useQuery<UnitItem[]>("units:list");
  const { data: rentals, error: rentalsError } = useQuery<TenantRental[]>("charges:listForTenant", tenant ? {} : "skip");
  const error = leasesError ?? unitsError ?? rentalsError;
  const loading = !leases || !units || (tenant && !rentals);
  const active = (leases ?? []).filter((l) => l.status === "active");
  const ended = (leases ?? []).filter((l) => l.status !== "active");
  const free = (units ?? []).filter((u) => !u.archivedAt && !u.activeLeaseId);
  const paying = (rentals ?? []).filter((r) => r.status === "active");
  const endedPaying = (rentals ?? []).filter((r) => r.status !== "active");
  const both = active.length > 0 && paying.length > 0;

  if (!loading && active.length === 0 && paying.length === 0 && ended.length === 0 && endedPaying.length === 0 && free.length === 0) {
    return (
      <Screen title="Rentas" trailing={<AddMenu />}>
        <LeadingHeader title="Todavía no tienes rentas" message="Aquí verás las rentas que cobras y las que pagas." />
        <Rows>
          <ChoiceRow icon="banknote" title="Cobro una renta" detail="Tu inquilino te paga con CoDi®, directo a tu cuenta." onClick={() => push({ kind: "newLease" })} />
          <ChoiceRow icon="house" title="Pago una renta" detail="Paga con CoDi® y arma tu historial de buen inquilino." onClick={() => push({ kind: "inviteLandlord" })} />
        </Rows>
      </Screen>
    );
  }

  return (
    <Screen title="Rentas" trailing={<AddMenu />}>
      {error ? <LoadError error={error} /> : loading ? <Loading /> : null}
      {active.length > 0 ? (
        <>
          {both ? <SectionTitle>Cobras</SectionTitle> : null}
          <Rows>
            {active.map((l) => (
              <LedgerRow key={l._id} name={l.tenantName} detail={leaseLine(l, today)} amount={formatMoney(l.rentCentavos)} onClick={() => push({ kind: "rental", leaseId: l._id, paying: false })} />
            ))}
          </Rows>
        </>
      ) : null}
      {paying.length > 0 ? (
        <>
          {both ? <SectionTitle>Pagas</SectionTitle> : null}
          <Rows>
            {paying.map((r) => (
              <LedgerRow key={r.leaseId} name={r.landlordName} detail={leaseLine(r, today)} amount={formatMoney(r.rentCentavos)} onClick={() => push({ kind: "rental", leaseId: r.leaseId, paying: true })} />
            ))}
          </Rows>
        </>
      ) : null}
      {free.length > 0 ? (
        <>
          <SectionTitle>Propiedades libres</SectionTitle>
          <Rows>
            {free.map((u) => (
              <LedgerRow key={u._id} name={u.label} detail="Sin inquilino" onClick={() => push({ kind: "newLease", unitId: u._id })} />
            ))}
          </Rows>
        </>
      ) : null}
      {ended.length + endedPaying.length > 0 ? (
        <>
          <SectionTitle>Rentas que terminaron</SectionTitle>
          <Rows>
            {ended.map((l) => (
              <LedgerRow key={l._id} name={l.tenantName} detail={`${l.unitLabel} · ${l.endDate ? `terminó el ${formatShortDate(l.endDate)}` : "terminó"}`} onClick={() => push({ kind: "rental", leaseId: l._id, paying: false })} />
            ))}
            {endedPaying.map((r) => (
              <LedgerRow key={r.leaseId} name={r.landlordName} detail={`${r.unitLabel} · ${r.endDate ? `terminó el ${formatShortDate(r.endDate)}` : "terminó"}`} onClick={() => push({ kind: "rental", leaseId: r.leaseId, paying: true })} />
            ))}
          </Rows>
        </>
      ) : null}
    </Screen>
  );
}

function stripStates(charges: LeaseCharge[]) {
  const rent = charges.filter((c) => c.kind === "rent").slice(0, 12).reverse();
  const months = rent.map((c) => ({
    state: (c.status === "paid" ? "paid" : c.status === "late" ? "late" : c.status === "scheduled" ? "none" : "due") as "paid" | "late" | "due" | "none",
    initial: monthName(c.period).charAt(0).toUpperCase(),
  }));
  return [...Array.from({ length: Math.max(0, 12 - months.length) }, () => ({ state: "none" as const, initial: "" })), ...months];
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
  const nextLine = next ? ledgerLine(next, today, undefined, false) : null;
  const unitLabel = paying ? rental!.unitLabel : lease!.unitLabel;
  const personName = paying ? rental!.landlordName : lease!.tenantName;
  const sheet = (c: LeaseCharge) => paymentRoute(c, unitLabel, personName, paying ? "tenant" : "landlord");
  const open = (c: LeaseCharge) => (paying ? (c.status === "paid" ? () => push({ kind: "receipt", chargeId: c._id }) : c.payable ? () => push(sheet(c)) : undefined) : () => push({ kind: "charge", chargeId: c._id }));
  const rows = (list: LeaseCharge[], withMonth: boolean, extra?: ReactNode) => (
    <Rows>
      {list.map((c) => {
        const line = ledgerLine({ ...c, kind: "rent" }, today, undefined, false);
        const name = c.kind === "extra" ? (c.label ?? "Otro cobro") : formatLongPeriod(c.period);
        // As iOS: "Pagado el 2 nov" (· sin CoDi®), else the due line.
        const detail = c.status === "paid" && c.paidDate ? `Pagado el ${formatShortDate(c.paidDate)}${c.paidVia === "declared" ? " · sin CoDi®" : ""}` : line.text.charAt(0).toUpperCase() + line.text.slice(1);
        return <LedgerRow key={c._id} avatar={false} name={withMonth ? name.charAt(0).toUpperCase() + name.slice(1) : name} detail={detail} late={line.late} paid={c.status === "paid"} amount={formatMoney(c.amountCentavos)} onClick={open(c)} />;
      })}
      {extra}
    </Rows>
  );

  return (
    <Screen title={title} lead={subtitle} back>
      {!isActive ? <Help>Esta renta ya no está activa.</Help> : null}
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
            <>
              <RentDueSummary
                title={paying ? "Por pagar" : "Por cobrar"}
                amount={formatMoney(next.amountCentavos)}
                status={nextLine ? nextLine.text.charAt(0).toUpperCase() + nextLine.text.slice(1) : ""}
                detail={monthTitle(next.period)}
                late={nextLine?.late}
              />
              <BottomBar>
                <Primary onClick={() => push(sheet(next))}>{paying ? "Pagar" : "Cobrar ahora"}</Primary>
              </BottomBar>
            </>
          ) : null}
          {recent.length > 0 ? (
            <>
              <SectionTitle>Últimos 12 meses</SectionTitle>
              <MonthStrip months={stripStates(charges)} />
              <Help>{paidCount} de {recent.length} meses pagados</Help>
            </>
          ) : null}
          {extras.length > 0 || (isActive && !paying) ? (
            <>
              <SectionTitle>Otros cobros</SectionTitle>
              {rows(extras, false, isActive && !paying ? <ActionRow label="Nuevo cobro" onClick={() => push({ kind: "extra", leaseId })} /> : null)}
              {paying ? (
                extras.some((c) => c.status !== "paid" && c.payable) ? <Help>Toca un cobro para pagarlo con CoDi®.</Help> : null
              ) : (
                <Help>Depósito, agua, luz u otro pago aparte de la renta. No cuenta para el puntaje de tu inquilino.</Help>
              )}
            </>
          ) : null}
          <SectionTitle>Por mes</SectionTitle>
          {rentCharges.length === 0 ? <Help>Todavía no hay cobros.</Help> : rows(rentCharges, true)}
          {paying && rentCharges.some((c) => c.status === "paid" && c.paidVia !== "declared") ? <Help>Toca un mes pagado con CoDi® para ver su recibo.</Help> : null}
        </>
      ) : paying ? (
        <Rows>
          <ValueRow label="Arrendador" value={rental!.landlordName} />
          <ValueRow label="Renta" value={formatMoney(rental!.rentCentavos)} />
          <ValueRow label="Día de pago" value={`Día ${rental!.dueDay}`} />
          <ValueRow label="Desde" value={formatShortDate(rental!.startDate)} />
          {rental!.endDate ? <ValueRow label="Termina" value={formatShortDate(rental!.endDate)} /> : null}
        </Rows>
      ) : (
        <>
          <Rows>
            <ValueRow label="Renta" value={formatMoney(lease!.rentCentavos)} />
            <ValueRow label="Día de pago" value={`Día ${lease!.dueDay}`} />
            <ValueRow label="Celular" value={displayPhone(lease!.tenantPhone)} />
            <ValueRow label="Llega a" value={lease!.bankAccountAlias} />
            <ValueRow label="Desde" value={formatShortDate(lease!.startDate)} />
            {lease!.endDate ? <ValueRow label={isActive ? "Termina" : "Terminó"} value={formatShortDate(lease!.endDate)} /> : null}
            {isActive ? <ActionRow label="Editar renta" onClick={() => push({ kind: "editLease", leaseId })} /> : null}
            <ActionRow label="Editar inquilino" onClick={() => push({ kind: "editTenant", tenantId: lease!.tenantId })} />
          </Rows>
          {isActive ? (
            <>
              <TenantLinkSection leaseId={leaseId} />
              <div className="section-break">
                <Rows>
                  <ActionRow destructive label="Terminar renta" onClick={() => push({ kind: "endLease", leaseId })} />
                </Rows>
              </div>
            </>
          ) : null}
        </>
      )}
    </Screen>
  );
}

/** The tenant's page link: with it the tenant sees the rent and pays with CoDi®, without an account. */
function TenantLinkSection({ leaseId }: { leaseId: string }) {
  const { api } = useApp();
  const { data: link } = useQuery<TenantLink | null>("tenantLinks:getForLease", { leaseId });
  const regenerate = useAction();
  const [fresh, setFresh] = useState<TenantLink | null>(null);
  const shown = fresh ?? link;
  return (
    <>
      <SectionTitle>Enlace para tu inquilino</SectionTitle>
      {shown ? <p className="app-link">{shown.url}</p> : null}
      <Rows>
        {shown ? <CopyRow text={shown.url} /> : null}
        <ActionRow label={shown ? "Generar nuevo enlace" : "Generar enlace"} disabled={regenerate.working} onClick={() => regenerate.run(async () => setFresh(await api<TenantLink>("tenantLinks:regenerate", { leaseId })))} />
      </Rows>
      <Help>Con este enlace tu inquilino ve su renta y paga con CoDi®, sin descargar la app.{shown ? " Si generas uno nuevo, el anterior deja de funcionar." : ""}</Help>
      <ErrorLine message={regenerate.error} />
    </>
  );
}

export function NewUnitScreen() {
  const { api, pop } = useApp();
  const [label, setLabel] = useState("");
  const [address, setAddress] = useState("");
  const { working, error, code, run } = useAction();
  return (
    <QuestionFlow
      action="Guardar"
      working={working}
      error={error}
      errorCode={code}
      onFinish={async () => {
        if (await run(() => api("units:create", { label: label.trim(), ...(address.trim() ? { address: address.trim() } : {}) }))) pop();
      }}
      questions={[
        { id: "label", title: "¿Cómo se llama la propiedad?", message: "Por ejemplo, Depto 3 o Casa Coyoacán.", valid: label.trim().length > 0, field: <Input label="Nombre" value={label} onChange={setLabel} maxLength={60} placeholder="Nombre de la propiedad" autoFocus /> },
        { id: "address", title: "¿Cuál es la dirección?", message: "Opcional. Solo tú la ves.", valid: true, field: <Input label="Dirección" value={address} onChange={setAddress} maxLength={120} placeholder="Calle, número y colonia" autoFocus /> },
      ]}
    />
  );
}

export function NewTenantScreen() {
  const { api, pop } = useApp();
  const [name, setName] = useState("");
  const [phone, setPhone] = useState("");
  const { working, error, code, run } = useAction();
  return (
    <QuestionFlow
      action="Guardar"
      working={working}
      error={error}
      errorCode={code}
      onFinish={async () => {
        if (await run(() => api("tenants:create", { name: name.trim(), phone: normalizePhone(phone) }))) pop();
      }}
      questions={[
        { id: "name", title: "¿Cómo se llama tu inquilino?", message: "Nombre y apellidos.", valid: name.trim().length >= 2, field: <Input label="Nombre y apellidos" value={name} onChange={setName} maxLength={80} placeholder="Nombre y apellidos" autoFocus /> },
        { id: "phone", title: "¿Cuál es su celular?", message: "Ahí le llegan los cobros de CoDi®.", errors: ["TELEFONO_INVALIDO", "INQUILINO_EXISTE", "TELEFONO_PROPIO", "TELEFONO_REGISTRADO"], valid: isValidPhone(phone), field: <Input label="Celular" value={phone} onChange={setPhone} inputMode="tel" placeholder="55 1234 5678" autoFocus /> },
      ]}
    />
  );
}

const DAYS = Array.from({ length: 31 }, (_, i) => ({ value: String(i + 1), label: `Día ${i + 1}` }));

function DaySelect({ value, onChange }: { value: string; onChange: (v: string) => void }) {
  return <Wheel label="Día de pago" value={value} onChange={onChange} options={DAYS} />;
}

/** The rental starts today, unless this month's pay day has passed: then on the 1st of next month. */
function startFor(today: string, dueDay: number): string {
  const [year, month, day] = today.split("-").map(Number);
  const last = new Date(Date.UTC(year, month, 0)).getUTCDate();
  if (day <= Math.min(dueDay, last)) return today;
  return new Date(Date.UTC(year, month, 1)).toISOString().slice(0, 10);
}

const accountLabel = (a: BankAccount) => `${a.alias} ${maskClabe(a.clabe)}`;

/** "Nueva renta": unit, tenant, rent and pay day, one question per screen. Existing units and tenants are offered first. */
export function NewLeaseScreen({ unitId: initialUnit }: { unitId?: string }) {
  const { api, pop, push, today } = useApp();
  const { data: units, error: unitsError } = useQuery<UnitItem[]>("units:list");
  const { data: tenants, error: tenantsError } = useQuery<TenantItem[]>("tenants:list");
  const { data: accounts, error: accountsError } = useQuery<BankAccount[]>("bankAccounts:listMine");
  const [unitId, setUnitId] = useState(initialUnit ?? "");
  const [unitLabel, setUnitLabel] = useState("");
  const [tenantId, setTenantId] = useState("");
  const [tenantName, setTenantName] = useState("");
  const [tenantPhone, setTenantPhone] = useState("");
  const [bankAccountId, setBankAccountId] = useState("");
  const [rent, setRent] = useState("");
  const [dueDay, setDueDay] = useState("1");
  // What a failed save already created, so a retry reuses it.
  const [made, setMade] = useState<{ unit?: { label: string; id: string }; tenant?: { key: string; id: string } }>({});
  // Fixed once loaded, so the questions don't change while saving.
  const [first, setFirst] = useState<{ units: UnitItem[]; tenants: TenantItem[] } | null>(null);
  const { working, error, code, run } = useAction();
  if (!first && units && tenants) setFirst({ units: units.filter((u) => !u.archivedAt && !u.activeLeaseId), tenants });
  if (!first || !accounts) {
    const loadError = unitsError ?? tenantsError ?? accountsError;
    return (
      <Sheet onClose={pop}>
        {loadError ? <LoadError error={loadError} /> : <Loading />}
      </Sheet>
    );
  }

  const good = accounts.filter(usableAccount);
  if (good.length === 0) {
    return (
      <Sheet onClose={pop}>
        <LeadingHeader title="Primero, tu CLABE" message="La renta llega directo a tu cuenta. Agrégala para crear la renta." />
        <Rows>
          <ChoiceRow icon="landmark" title="Agregar CLABE" detail="CoDi® valida tu cuenta en hasta 5 días hábiles." onClick={() => push({ kind: "newBank" })} />
        </Rows>
      </Sheet>
    );
  }

  const newUnit = first.units.length === 0 || unitId === "new";
  const newTenant = first.tenants.length === 0 || tenantId === "new";
  const account = good.length === 1 ? good[0] : good.find((a) => a._id === bankAccountId);
  const centavos = pesosToCentavos(rent);
  const day = Number(dueDay);
  const phone = normalizePhone(tenantPhone);
  const startDate = startFor(today, day);

  const questions: Question[] = [];
  if (first.units.length > 0) {
    questions.push({ id: "unit", title: "¿Qué propiedad?", errors: ["UNIDAD_OCUPADA"], valid: !!unitId, field: <Options value={unitId} onChange={setUnitId} options={[...first.units.map((u) => ({ value: u._id, label: u.label })), { value: "new", label: "Otra propiedad" }]} /> });
  }
  if (newUnit) {
    questions.push({ id: "unitLabel", title: "¿Cómo se llama la propiedad?", message: "Por ejemplo, Depto 3 o Casa Coyoacán.", valid: unitLabel.trim().length > 0, field: <Input label="Propiedad" value={unitLabel} onChange={setUnitLabel} maxLength={60} placeholder="Nombre de la propiedad" autoFocus /> });
  }
  if (first.tenants.length > 0) {
    questions.push({ id: "tenant", title: "¿Quién la renta?", valid: !!tenantId, field: <Options value={tenantId} onChange={setTenantId} options={[...first.tenants.map((t) => ({ value: t._id, label: t.name })), { value: "new", label: "Otro inquilino" }]} /> });
  }
  if (newTenant) {
    questions.push({ id: "tenantName", title: "¿Cómo se llama tu inquilino?", message: "Nombre y apellidos.", valid: tenantName.trim().length >= 2, field: <Input label="Nombre y apellidos" value={tenantName} onChange={setTenantName} maxLength={80} placeholder="Nombre y apellidos" autoFocus /> });
    questions.push({ id: "tenantPhone", title: "¿Cuál es su celular?", message: "Ahí le llegan los cobros de CoDi®.", errors: ["TELEFONO_INVALIDO", "INQUILINO_EXISTE", "TELEFONO_PROPIO", "TELEFONO_REGISTRADO"], valid: isValidPhone(tenantPhone), field: <Input label="Celular" value={tenantPhone} onChange={setTenantPhone} inputMode="tel" placeholder="55 1234 5678" autoFocus /> });
  }
  questions.push({ id: "rent", title: "¿Cuánto paga al mes?", message: "En pesos.", errors: ["MONTO_NO_PERMITIDO", "CLABE_DE_PRUEBA"], valid: centavos !== null, field: <Input label="Renta mensual" value={rent} onChange={setRent} inputMode="decimal" placeholder="12500" autoFocus />, footer: centavos !== null ? <Help>Cobrarás {formatMoney(centavos)} cada mes.</Help> : null });
  questions.push({
    id: "dueDay",
    title: "¿Qué día paga?",
    message: "Tiene 3 días de tolerancia. Si el mes es más corto, vence el último día.",
    valid: true,
    field: <DaySelect value={dueDay} onChange={setDueDay} />,
    footer: (
      <Help>
        La renta empieza el {formatShortDate(startDate)}.{good.length === 1 ? ` Llega a ${accountLabel(good[0])}.` : ""}
      </Help>
    ),
  });
  if (good.length > 1) {
    questions.push({ id: "account", title: "¿A qué cuenta llega la renta?", errors: ["CUENTA_NO_VALIDA"], valid: !!account, field: <Options value={bankAccountId} onChange={setBankAccountId} options={good.map((a) => ({ value: a._id, label: accountLabel(a) }))} /> });
  }

  async function save() {
    if (centavos === null || !account) return;
    const ok = await run(async () => {
      let unit = unitId;
      if (newUnit) {
        const label = unitLabel.trim();
        if (made.unit?.label === label) unit = made.unit.id;
        else {
          unit = await api<string>("units:create", { label });
          setMade((m) => ({ ...m, unit: { label, id: unit } }));
        }
      }
      let tenant = tenantId;
      if (newTenant) {
        const key = `${tenantName.trim()}|${phone}`;
        if (made.tenant?.key === key) tenant = made.tenant.id;
        else {
          tenant = await api<string>("tenants:create", { name: tenantName.trim(), phone });
          setMade((m) => ({ ...m, tenant: { key, id: tenant } }));
        }
      }
      await api("leases:create", { unitId: unit, tenantId: tenant, bankAccountId: account._id, rentCentavos: centavos, dueDay: day, startDate });
    });
    if (ok) pop();
  }

  return <QuestionFlow questions={questions} action="Crear renta" working={working} error={error}
      errorCode={code} onFinish={save} />;
}

export function EditLeaseScreen({ leaseId }: { leaseId: string }) {
  const { api, pop } = useApp();
  const { data: leases } = useQuery<LeaseItem[]>("leases:list");
  const { data: accounts } = useQuery<BankAccount[]>("bankAccounts:listMine");
  const lease = leases?.find((l) => l._id === leaseId);
  if (!lease || !accounts) {
    return (
      <Sheet onClose={pop}>
        <Loading />
      </Sheet>
    );
  }
  return <EditLeaseForm lease={lease} accounts={accounts.filter((a) => usableAccount(a) || a._id === lease.bankAccountId)} onDone={pop} api={api} />;
}

function EditLeaseForm({ lease, accounts, onDone, api }: { lease: LeaseItem; accounts: BankAccount[]; onDone: () => void; api: <T>(p: string, a?: Record<string, unknown>) => Promise<T> }) {
  const [rent, setRent] = useState(String(lease.rentCentavos / 100));
  const [dueDay, setDueDay] = useState(String(lease.dueDay));
  const [bankAccountId, setBankAccountId] = useState(lease.bankAccountId);
  const { working, error, code, run } = useAction();
  const centavos = pesosToCentavos(rent);
  const day = Number(dueDay);
  const questions: Question[] = [
    { id: "rent", title: "¿Cuánto paga al mes?", message: "En pesos.", errors: ["MONTO_NO_PERMITIDO", "CLABE_DE_PRUEBA"], valid: centavos !== null, field: <Input label="Renta mensual" value={rent} onChange={setRent} inputMode="decimal" autoFocus />, footer: centavos !== null ? <Help>Cobrarás {formatMoney(centavos)} cada mes.</Help> : null },
    { id: "dueDay", title: "¿Qué día paga?", message: "Tiene 3 días de tolerancia. Si el mes es más corto, vence el último día.", valid: true, field: <DaySelect value={dueDay} onChange={setDueDay} />, footer: <Help>El cobro de este mes se ajusta mientras siga sin pagar.</Help> },
  ];
  if (accounts.length > 1) {
    questions.push({ id: "account", title: "¿A qué cuenta llega la renta?", errors: ["CUENTA_NO_VALIDA"], valid: true, field: <Options value={bankAccountId} onChange={setBankAccountId} options={accounts.map((a) => ({ value: a._id, label: accountLabel(a) }))} /> });
  }
  return (
    <QuestionFlow
      questions={questions}
      action="Guardar"
      working={working}
      error={error}
      errorCode={code}
      onFinish={async () => {
        if (centavos === null) return;
        const changes: Record<string, unknown> = {};
        if (centavos !== lease.rentCentavos) changes.rentCentavos = centavos;
        if (day !== lease.dueDay) changes.dueDay = day;
        if (bankAccountId !== lease.bankAccountId) changes.bankAccountId = bankAccountId;
        if (Object.keys(changes).length === 0 || (await run(() => api("leases:update", { leaseId: lease._id, ...changes })))) onDone();
      }}
    />
  );
}

export function EditTenantScreen({ tenantId }: { tenantId: string }) {
  const { api, pop } = useApp();
  const { data: tenants } = useQuery<TenantItem[]>("tenants:list");
  const tenant = tenants?.find((t) => t._id === tenantId);
  const [name, setName] = useState<string | null>(null);
  const [phone, setPhone] = useState<string | null>(null);
  const { working, error, code, run } = useAction();
  if (!tenant) {
    return (
      <Sheet onClose={pop}>
        <Loading />
      </Sheet>
    );
  }
  const nameValue = name ?? tenant.name;
  const phoneValue = phone ?? displayPhone(tenant.phone);
  return (
    <QuestionFlow
      action="Guardar"
      working={working}
      error={error}
      errorCode={code}
      onFinish={async () => {
        const changes: Record<string, unknown> = {};
        if (nameValue.trim() !== tenant.name) changes.name = nameValue.trim();
        if (normalizePhone(phoneValue) !== tenant.phone) changes.phone = normalizePhone(phoneValue);
        if (Object.keys(changes).length === 0 || (await run(() => api("tenants:update", { tenantId, ...changes })))) pop();
      }}
      questions={[
        { id: "name", title: "¿Cómo se llama tu inquilino?", message: "Nombre y apellidos.", valid: nameValue.trim().length >= 2, field: <Input label="Nombre y apellidos" value={nameValue} onChange={setName} maxLength={80} autoFocus /> },
        { id: "phone", title: "¿Cuál es su celular?", message: "Ahí le llegan los cobros de CoDi®.", errors: ["TELEFONO_INVALIDO", "INQUILINO_EXISTE", "TELEFONO_PROPIO", "TELEFONO_REGISTRADO"], valid: isValidPhone(phoneValue), field: <Input label="Celular" value={phoneValue} onChange={setPhone} inputMode="tel" autoFocus />, footer: tenant.hasAccount ? <Help>Ya tiene cuenta: cambiar el celular no cambia su cuenta.</Help> : null },
      ]}
    />
  );
}

/** "Terminar renta": a date today or earlier ends it now; a later one keeps it running until then. */
export function EndLeaseScreen({ leaseId }: { leaseId: string }) {
  const { api, home, today } = useApp();
  const [endDate, setEndDate] = useState(today);
  const { working, error, code, run } = useAction();
  return (
    <QuestionFlow
      action="Terminar renta"
      working={working}
      error={error}
      errorCode={code}
      onFinish={async () => {
        if (await run(() => api("leases:end", { leaseId, endDate }))) home();
      }}
      questions={[
        {
          id: "end",
          title: "¿Qué día termina la renta?",
          message: "Se cobran los meses que vencen hasta ese día.",
          valid: isDate(endDate),
          field: <Input label="Último día" type="date" value={endDate} onChange={setEndDate} />,
          footer: <Help>Tu inquilino ya no verá cobros después de esa fecha. Lo ya cobrado se queda en tu historial.</Help>,
        },
      ]}
    />
  );
}

/** A tenant invites their landlord to collect the rent, one question per screen; the last screen hands over the link. */
export function InviteLandlordScreen() {
  const { api, pop, today } = useApp();
  const [phone, setPhone] = useState("");
  const [name, setName] = useState("");
  const [unitLabel, setUnitLabel] = useState("");
  const [rent, setRent] = useState("");
  const [dueDay, setDueDay] = useState("1");
  const [startDate, setStartDate] = useState(today);
  const [created, setCreated] = useState<{ url: string } | null>(null);
  const { working, error, code, run } = useAction();
  const centavos = pesosToCentavos(rent);
  const day = Number(dueDay);
  if (created) {
    return (
      <Sheet onClose={pop}>
        <div className="question-head">
          <h1>Invitación lista</h1>
          <p>Mándale este enlace a tu arrendador. Cuando la acepte, tu renta aparece en Inicio.</p>
        </div>
        <p className="app-link">{created.url}</p>
        <Rows>
          <CopyRow text={created.url} />
        </Rows>
        <BottomBar>
          <Primary onClick={pop}>Listo</Primary>
        </BottomBar>
      </Sheet>
    );
  }
  return (
    <QuestionFlow
      action="Crear invitación"
      working={working}
      error={error}
      errorCode={code}
      onFinish={() => {
        if (centavos === null) return;
        void run(async () => {
          setCreated(
            await api<{ url: string }>("invites:create", {
              landlordPhone: normalizePhone(phone),
              unitLabel: unitLabel.trim(),
              rentCentavos: centavos,
              dueDay: day,
              startDate,
              ...(name.trim() ? { landlordName: name.trim() } : {}),
            }),
          );
        });
      }}
      questions={[
        { id: "phone", title: "¿Cuál es el celular de tu arrendador?", message: "Con este celular tu arrendador entra y acepta tu invitación.", errors: ["TELEFONO_INVALIDO", "INQUILINO_EXISTE", "TELEFONO_PROPIO", "TELEFONO_REGISTRADO"], valid: isValidPhone(phone), field: <Input label="Celular" value={phone} onChange={setPhone} inputMode="tel" placeholder="55 1234 5678" autoFocus /> },
        { id: "name", title: "¿Cómo se llama tu arrendador?", message: "Opcional.", valid: true, field: <Input label="Nombre" value={name} onChange={setName} maxLength={80} placeholder="Nombre y apellidos" autoFocus /> },
        { id: "unit", title: "¿Cómo se llama la propiedad?", message: "Por ejemplo, Depto 3 o Casa Coyoacán.", valid: unitLabel.trim().length > 0, field: <Input label="Propiedad" value={unitLabel} onChange={setUnitLabel} maxLength={60} placeholder="Nombre de la propiedad" autoFocus /> },
        { id: "rent", title: "¿Cuánto pagas al mes?", message: "En pesos.", errors: ["MONTO_NO_PERMITIDO", "CLABE_DE_PRUEBA"], valid: centavos !== null, field: <Input label="Renta mensual" value={rent} onChange={setRent} inputMode="decimal" placeholder="12500" autoFocus />, footer: centavos !== null ? <Help>Pagarás {formatMoney(centavos)} cada mes.</Help> : null },
        { id: "dueDay", title: "¿Qué día pagas?", message: "Tienes 3 días de tolerancia.", valid: true, field: <DaySelect value={dueDay} onChange={setDueDay} /> },
        { id: "startDate", title: "¿Desde cuándo corre tu renta?", valid: isDate(startDate), field: <Input label="Fecha de inicio" type="date" value={startDate} onChange={setStartDate} /> },
      ]}
    />
  );
}

/** An invitation to collect a tenant's rent: choose the account it arrives in and accept, or decline. */
export function ReceivedInviteScreen({ inviteId }: { inviteId: string }) {
  const { api, pop, push, home } = useApp();
  const { data: invites, error } = useQuery<ReceivedInvite[]>("invites:listForMe");
  const { data: accounts, error: accountsError } = useQuery<BankAccount[]>("bankAccounts:listMine");
  const [chosen, setChosen] = useState("");
  const accept = useAction();
  const decline = useAction();
  const invite = invites?.find((i) => i._id === inviteId);
  if (!invites || !accounts) {
    return (
      <Sheet title="Invitación" onClose={pop}>
        {error || accountsError ? <LoadError error={error ?? accountsError} /> : <Loading />}
      </Sheet>
    );
  }
  if (!invite) {
    return (
      <Sheet title="Invitación" onClose={pop}>
        <LeadingHeader title="Invitación no disponible" message="Esta invitación ya no está disponible." />
      </Sheet>
    );
  }
  const good = accounts.filter(usableAccount);
  const bankAccountId = good.length === 1 ? good[0]._id : good.find((a) => a._id === chosen)?._id ?? "";
  return (
    <Sheet title="Invitación" onClose={pop}>
      <div className="question-head">
        <h1>{invite.fromName}</h1>
        <p>Quiere pagarte la renta con CoDi®.</p>
      </div>
      <Rows>
        <ValueRow label="Propiedad" value={invite.unitLabel} />
        <ValueRow label="Renta" value={formatMoney(invite.rentCentavos)} />
        <ValueRow label="Día de pago" value={`Día ${invite.dueDay}`} />
        <ValueRow label="Desde" value={formatShortDate(invite.startDate)} />
      </Rows>
      {good.length === 0 ? (
        <Help>Primero agrega la CLABE donde quieres recibir la renta.</Help>
      ) : (
        <>
          <SectionTitle>Llega a</SectionTitle>
          <Options value={bankAccountId} onChange={setChosen} options={good.map((a) => ({ value: a._id, label: accountLabel(a) }))} />
        </>
      )}
      <ErrorLine message={accept.error ?? decline.error} />
      <BottomBar>
        {good.length === 0 ? (
          <Primary onClick={() => push({ kind: "newBank" })}>Agregar CLABE</Primary>
        ) : (
          <Primary
            disabled={!bankAccountId || accept.working || decline.working}
            onClick={async () => {
              let leaseId = "";
              const ok = await accept.run(async () => {
                leaseId = (await api<{ leaseId: string }>("invites:accept", { inviteId, bankAccountId })).leaseId;
              });
              if (ok) {
                home();
                push({ kind: "rental", leaseId, paying: false });
              }
            }}
          >
            Aceptar y cobrar
          </Primary>
        )}
        <Secondary disabled={accept.working || decline.working} onClick={async () => { if (await decline.run(() => api("invites:decline", { inviteId }))) pop(); }}>
          Rechazar
        </Secondary>
      </BottomBar>
    </Sheet>
  );
}
