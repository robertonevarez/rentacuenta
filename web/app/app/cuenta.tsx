"use client";

import { useState } from "react";
import type { BankAccount, SentInvite } from "@/lib/app-types";
import { clabeProblem, displayPhone, maskClabe } from "@/lib/app-validation";
import { formatMoney, formatShortDate } from "@/lib/format";
import { useApp, useQuery } from "./app-context";
import { ActionRow, ErrorLine, Help, Input, LedgerRow, LoadError, Loading, Options, QuestionFlow, Rows, Screen, SectionTitle, StatusRow, useAction } from "./ui";

const BANK_LABEL: Record<string, { text: string; tone: "paid" | "pending" | "late" }> = {
  ACTIVE: { text: "Activa", tone: "paid" },
  REGISTERING: { text: "Registrando", tone: "pending" },
  PENDING: { text: "En validación", tone: "pending" },
  PROCESSING: { text: "En validación", tone: "pending" },
  REGISTER_FAILED: { text: "No válida", tone: "late" },
  ERROR: { text: "No válida", tone: "late" },
};
const BANK_EXPLANATION: Record<string, string> = {
  ACTIVE: "Lista para recibir pagos con CoDi®.",
  REGISTERING: "Estamos registrando tu CLABE con CoDi®.",
  PENDING: "CoDi® está validando la CLABE. Puede tardar hasta 5 días hábiles.",
  PROCESSING: "CoDi® está validando la CLABE. Puede tardar hasta 5 días hábiles.",
  REGISTER_FAILED: "CoDi® no aceptó la CLABE. Agrégala de nuevo.",
  ERROR: "CoDi® no aceptó la CLABE. Agrégala de nuevo.",
};

/** Cuenta: who you are, the accounts rent arrives in, invitations you sent, and signing out. */
export function Cuenta() {
  const { me, push, signOut } = useApp();
  const { data: accounts, error } = useQuery<BankAccount[]>("bankAccounts:listMine");
  const [confirm, setConfirm] = useState(false);
  if (!me) return null;
  return (
    <Screen title="Cuenta">
      <Rows>
        <LedgerRow name={me.user.name} detail={displayPhone(me.user.phone)} />
      </Rows>
      <Rows>
        {me.sentInvitesTotal > 0 ? <LedgerRow avatar={false} name="Invitaciones enviadas" detail="Las invitaciones que mandaste a tu arrendador" onClick={() => push({ kind: "sentInvites" })} /> : null}
        <ActionRow label="Invitar a mi arrendador" onClick={() => push({ kind: "inviteLandlord" })} />
      </Rows>
      {me.isLandlord || (accounts?.length ?? 0) > 0 ? (
        <>
          <SectionTitle>Cuenta para cobrar</SectionTitle>
          {!accounts ? error ? <LoadError error={error} /> : <Loading /> : (
            <Rows>
              {accounts.map((a) => (
                <StatusRow
                  key={a._id}
                  title={`${a.alias} ${maskClabe(a.clabe)}`}
                  status={BANK_LABEL[a.status]?.text ?? a.status}
                  tone={BANK_LABEL[a.status]?.tone ?? "neutral"}
                  detail={BANK_EXPLANATION[a.status]}
                />
              ))}
              <ActionRow label={accounts.length > 0 ? "Agregar otra CLABE" : "Agregar CLABE"} onClick={() => push({ kind: "newBank" })} />
            </Rows>
          )}
        </>
      ) : null}
      <Rows>
        {confirm ? (
          <>
            <ActionRow destructive label="Sí, cerrar sesión" onClick={signOut} />
            <ActionRow label="Cancelar" onClick={() => setConfirm(false)} />
          </>
        ) : (
          <ActionRow destructive label="Cerrar sesión" onClick={() => setConfirm(true)} />
        )}
      </Rows>
    </Screen>
  );
}

/** Registers a CLABE with CoDi®, one question per screen; the rent goes straight to it, we never hold it. */
export function NewBankScreen() {
  const { api, pop, me } = useApp();
  const [clabe, setClabe] = useState("");
  const [holderName, setHolderName] = useState(me?.user.name ?? "");
  const [entity, setEntity] = useState("PERSON");
  const [alias, setAlias] = useState("Cuenta de rentas");
  const { working, error, code, run } = useAction();
  const problem = clabeProblem(clabe);
  return (
    <QuestionFlow
      action="Guardar"
      working={working}
      error={error}
      errorCode={code}
      onFinish={async () => {
        if (await run(() => api("bankAccounts:register", { alias: alias.trim(), holderName: holderName.trim(), clabe: clabe.replace(/\s/g, ""), entity }))) pop();
      }}
      questions={[
        {
          id: "clabe",
          title: "¿Cuál es tu CLABE?",
          errors: ["CLABE_INVALIDA", "CLABE_REPETIDA", "CUENTA_NO_VALIDA", "CLABE_DE_PRUEBA"],
          message: "La renta llega directo a esta cuenta. Nunca tocamos tu dinero.",
          valid: problem === null,
          field: <Input label="CLABE" value={clabe} onChange={(v) => setClabe(v.replace(/[^\d\s]/g, "").slice(0, 22))} inputMode="numeric" placeholder="CLABE de 18 dígitos" autoFocus />,
          footer: clabe && problem ? <Help>{problem}</Help> : null,
        },
        {
          id: "holder",
          title: "¿A nombre de quién está la cuenta?",
          message: "Como aparece en tu estado de cuenta.",
          valid: holderName.trim().length >= 2,
          field: <Input label="Titular" value={holderName} onChange={setHolderName} maxLength={80} autoFocus />,
        },
        {
          id: "entity",
          title: "¿La cuenta es de una persona o de una empresa?",
          valid: true,
          field: <Options value={entity} onChange={setEntity} options={[{ value: "PERSON", label: "Persona física" }, { value: "BUSINESS", label: "Persona moral" }]} />,
        },
        {
          id: "alias",
          title: "¿Cómo quieres llamarla?",
          message: "Para reconocer la cuenta.",
          valid: alias.trim().length > 0,
          field: <Input label="Alias" value={alias} onChange={setAlias} maxLength={40} autoFocus />,
          footer: <Help>CoDi® valida tu cuenta en hasta 5 días hábiles.</Help>,
        },
      ]}
    />
  );
}

export function SentInvitesScreen() {
  const { api } = useApp();
  const { data, error } = useQuery<SentInvite[]>("invites:listMine");
  const revoke = useAction();
  return (
    <Screen title="Invitaciones" back>
      {!data ? error ? <LoadError error={error} /> : <Loading /> : data.length === 0 ? (
        <Help>No has enviado invitaciones.</Help>
      ) : (
        data.map((i) => (
          <Rows key={i._id}>
            <StatusRow
              title={`${i.landlordName || displayPhone(i.landlordPhone)} · ${i.unitLabel}`}
              status={i.status === "pending" ? "Pendiente" : i.status}
              tone={i.status === "pending" ? "pending" : "neutral"}
              detail={`${formatMoney(i.rentCentavos)}${i.status === "pending" ? ` · vence el ${formatShortDate(new Date(i.expiresAt).toISOString().slice(0, 10))}` : ""}`}
            />
            {i.status === "pending" ? <ActionRow destructive label="Cancelar invitación" disabled={revoke.working} onClick={() => revoke.run(() => api("invites:revoke", { inviteId: i._id }))} /> : null}
          </Rows>
        ))
      )}
      <ErrorLine message={revoke.error} />
    </Screen>
  );
}
