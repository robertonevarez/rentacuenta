"use client";

import { useState } from "react";
import { StatusText } from "../_components/status-text";
import type { BankAccount, SentInvite } from "@/lib/app-types";
import { clabeProblem, displayPhone, maskClabe } from "@/lib/app-validation";
import { formatMoney, formatShortDate } from "@/lib/format";
import { useApp, useQuery } from "./app-context";
import { Field, LoadError, Loading, Row, Screen, SectionTitle, Select, SubmitBar, useAction } from "./ui";

const BANK_LABEL: Record<string, { text: string; tone: "paid" | "pending" | "late" }> = {
  ACTIVE: { text: "Activa", tone: "paid" },
  REGISTERING: { text: "Registrando", tone: "pending" },
  PENDING: { text: "En validación", tone: "pending" },
  PROCESSING: { text: "En validación", tone: "pending" },
  REGISTER_FAILED: { text: "No válida", tone: "late" },
  ERROR: { text: "No válida", tone: "late" },
};
const BANK_EXPLANATION: Record<string, string> = {
  ACTIVE: "Lista para recibir pagos con CoDi.",
  REGISTERING: "Estamos registrando tu CLABE con CoDi.",
  PENDING: "CoDi está validando la CLABE. Puede tardar hasta 5 días hábiles.",
  PROCESSING: "CoDi está validando la CLABE. Puede tardar hasta 5 días hábiles.",
  REGISTER_FAILED: "CoDi no aceptó la CLABE. Agrégala de nuevo.",
  ERROR: "CoDi no aceptó la CLABE. Agrégala de nuevo.",
};

/** Cuenta: who you are, the accounts rent arrives in, invitations you sent, and signing out. */
export function Cuenta() {
  const { me, push, signOut } = useApp();
  const { data: accounts, error } = useQuery<BankAccount[]>("bankAccounts:listMine");
  const [confirm, setConfirm] = useState(false);
  if (!me) return null;
  return (
    <Screen title="Cuenta" lead={`${me.user.name} · ${displayPhone(me.user.phone)}`}>
      {me.isLandlord || (accounts?.length ?? 0) > 0 ? <SectionTitle>Cuenta para cobrar</SectionTitle> : null}
      {!accounts ? error ? <LoadError error={error} /> : <Loading /> : accounts.length === 0 ? (
        me.isLandlord ? <p className="note">Agrega la CLABE donde quieres recibir la renta, directo de tu inquilino.</p> : null
      ) : (
        <ul className="ledger-rows">
          {accounts.map((a) => (
            <Row
              key={a._id}
              title={`${a.alias} ${maskClabe(a.clabe)}`}
              trailing={<StatusText tone={BANK_LABEL[a.status]?.tone ?? "neutral"}>{BANK_LABEL[a.status]?.text ?? a.status}</StatusText>}
              detail={`${a.holderName} · ${BANK_EXPLANATION[a.status] ?? ""}`}
            />
          ))}
        </ul>
      )}
      {accounts && (me.isLandlord || accounts.length > 0) ? (
        <ul className="ledger-rows">
          <Row title={accounts.length > 0 ? "Agregar otra CLABE" : "Agregar CLABE"} onClick={() => push({ kind: "newBank" })} />
        </ul>
      ) : null}
      <SectionTitle>Invitaciones</SectionTitle>
      <ul className="ledger-rows">
        <Row title="Invitar a mi arrendador" onClick={() => push({ kind: "inviteLandlord" })} />
        {me.sentInvitesTotal > 0 ? <Row title="Invitaciones enviadas" onClick={() => push({ kind: "sentInvites" })} /> : null}
      </ul>
      <SectionTitle>Sesión</SectionTitle>
      {confirm ? (
        <div className="actions app-actions-start">
          <button type="button" className="button primary" onClick={signOut}>Sí, cerrar sesión</button>
          <button type="button" className="button secondary" onClick={() => setConfirm(false)}>Cancelar</button>
        </div>
      ) : (
        <ul className="ledger-rows">
          <Row title="Cerrar sesión" onClick={() => setConfirm(true)} />
        </ul>
      )}
    </Screen>
  );
}

/** Registers a CLABE with CoDi; the money of each rent goes straight to it, we never hold it. */
export function NewBankScreen() {
  const { api, pop } = useApp();
  const [alias, setAlias] = useState("");
  const [holderName, setHolderName] = useState("");
  const [clabe, setClabe] = useState("");
  const [entity, setEntity] = useState("PERSON");
  const { working, error, run } = useAction();
  const problem = clabe ? clabeProblem(clabe) : "x";
  return (
    <Screen question title="Agregar CLABE" lead="La cuenta donde quieres recibir la renta. Debe ser tuya y tener CoDi activo en tu banco." back>
      <form
        onSubmit={async (e) => {
          e.preventDefault();
          if (await run(() => api("bankAccounts:register", { alias: alias.trim(), holderName: holderName.trim(), clabe: clabe.replace(/\s/g, ""), entity }))) pop();
        }}
      >
        <Field label="Nombre de la cuenta" value={alias} onChange={setAlias} placeholder="Cuenta de rentas" maxLength={40} autoFocus />
        <Field label="Titular" value={holderName} onChange={setHolderName} hint="Como aparece en tu banco." maxLength={80} />
        <Field label="CLABE" value={clabe} onChange={(v) => setClabe(v.replace(/[^\d\s]/g, "").slice(0, 22))} inputMode="numeric" placeholder="18 dígitos" hint={clabe && problem && problem !== "x" ? problem : undefined} />
        <Select label="Tipo de titular" value={entity} onChange={setEntity} options={[{ value: "PERSON", label: "Persona física" }, { value: "BUSINESS", label: "Persona moral" }]} />
        <SubmitBar label="Agregar" working={working} disabled={!alias.trim() || holderName.trim().length < 2 || problem !== null} error={error} onCancel={pop} />
      </form>
    </Screen>
  );
}

export function SentInvitesScreen() {
  const { api } = useApp();
  const { data, error } = useQuery<SentInvite[]>("invites:listMine");
  const revoke = useAction();
  return (
    <Screen title="Invitaciones enviadas" lead="Las invitaciones que mandaste a tu arrendador." back>
      {!data ? error ? <LoadError error={error} /> : <Loading /> : data.length === 0 ? (
        <p className="note">No has enviado invitaciones.</p>
      ) : (
        <ul className="ledger-rows">
          {data.map((i) => (
            <li key={i._id}>
              <div className="ledger-head">
                <span className="amount">{i.landlordName || displayPhone(i.landlordPhone)} · {i.unitLabel}</span>
                <span className="amount">{formatMoney(i.rentCentavos)}</span>
              </div>
              <p className="ledger-detail">{i.status === "pending" ? `Esperando respuesta · vence el ${formatShortDate(new Date(i.expiresAt).toISOString().slice(0, 10))}` : i.status}</p>
              {i.status === "pending" ? (
                <div className="actions app-actions-start">
                  <button type="button" className="button secondary" disabled={revoke.working} onClick={() => revoke.run(() => api("invites:revoke", { inviteId: i._id }))}>Cancelar invitación</button>
                </div>
              ) : null}
            </li>
          ))}
        </ul>
      )}
      {revoke.error ? <p className="error-text" role="alert">{revoke.error}</p> : null}
    </Screen>
  );
}
