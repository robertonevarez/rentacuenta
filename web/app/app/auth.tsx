"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { PITCH, SITE_NAME } from "@/lib/site";
import { type Mode, baseFor } from "@/lib/app-session";
import type { AuthSuccess, CodeRequest, DemoAccount, VerifyOutcome } from "@/lib/app-types";
import { displayPhone, isValidPhone, normalizePhone } from "@/lib/app-validation";
import { appErrorMessage } from "@/lib/messages";
import { call } from "@/lib/rpc";
import { Avatar, ErrorLine, Help, Input, QuestionStep, Rows, Sheet } from "./ui";

type Props = { mode: Mode; onSignedIn: (mode: Mode, token: string) => void; onMode: (mode: Mode) => void };
type Step = "welcome" | "phone" | "code" | "name" | "demo";

/** Welcome, phone, SMS code and (for a new phone) a name; or, in the demo, one tap on a seeded account. */
export function Auth({ mode, onSignedIn, onMode }: Props) {
  const [step, setStep] = useState<Step>(mode === "demo" ? "demo" : "welcome");
  const [phone, setPhone] = useState("");
  const [code, setCode] = useState("");
  const [name, setName] = useState("");
  const [signupToken, setSignupToken] = useState("");
  const [isNew, setIsNew] = useState(false);
  const [entry, setEntry] = useState<"start" | "signIn">("start");
  const [newPhone, setNewPhone] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [working, setWorking] = useState(false);
  const [inviteOnly, setInviteOnly] = useState(false);
  const base = baseFor(mode);

  async function run<T>(work: () => Promise<T>): Promise<T | undefined> {
    setWorking(true);
    setError(null);
    try {
      return await work();
    } catch (e) {
      setError(appErrorMessage(e));
      return undefined;
    } finally {
      setWorking(false);
    }
  }

  async function requestCode() {
    if (!isValidPhone(phone)) return setError("El celular lleva 10 dígitos.");
    const result = await run(() => call<CodeRequest>("auth:requestCode", { phone: normalizePhone(phone) }, { base }));
    if (!result) setInviteOnly(true);
    if (result) {
      if (entry === "signIn" && result.isNewUser) {
        setNewPhone(normalizePhone(phone));
        return;
      }
      setIsNew(result.isNewUser);
      setCode("");
      setStep("code");
    }
  }

  async function verify() {
    const result = await run(() =>
      call<VerifyOutcome>("auth:verifyCode", { phone: normalizePhone(phone), code: code.trim(), deviceLabel: "Web" }, { base }),
    );
    if (!result) return;
    if (result.ok && result.status === "signedIn") onSignedIn(mode, result.sessionToken);
    else if (result.ok && result.status === "needsName") {
      setSignupToken(result.signupToken);
      setStep("name");
    } else if (!result.ok) {
      if (result.reason === "CODIGO_INCORRECTO") {
        setError(
          result.attemptsLeft
            ? `Código incorrecto. Te quedan ${result.attemptsLeft} intentos.`
            : "Escribiste mal el código 5 veces. Pide uno nuevo.",
        );
      } else {
        setError(result.reason === "CODIGO_VENCIDO" ? "El código venció. Pide uno nuevo." : "No pudimos verificar el código. Pide uno nuevo.");
      }
    }
  }

  async function finish() {
    if (name.trim().length < 2) return setError("Escribe tu nombre y apellidos.");
    const result = await run(() => call<AuthSuccess>("auth:completeSignUp", { signupToken, name: name.trim(), deviceLabel: "Web" }, { base }));
    if (result) onSignedIn(mode, result.sessionToken);
  }

  function openPhone(next: "start" | "signIn") {
    setEntry(next);
    setNewPhone(null);
    setInviteOnly(false);
    setError(null);
    setStep("phone");
  }

  const needsAccount = entry === "signIn" && newPhone === normalizePhone(phone);

  if (step === "welcome") {
    return (
      <main className="welcome">
        <div className="welcome-heading">
          <h1 className="welcome-brand">{SITE_NAME}</h1>
          <p>{PITCH}.</p>
        </div>
        <div className="welcome-actions">
          <button type="button" className="button primary" onClick={() => openPhone("start")}>
            Empezar
          </button>
          <button type="button" className="button secondary" onClick={() => openPhone("signIn")}>
            Iniciar sesión
          </button>
          <button type="button" className="button ink" onClick={() => { onMode("demo"); setStep("demo"); }}>
            Explorar como demo
          </button>
        </div>
        <Link className="welcome-home" href="/#top">Volver al sitio</Link>
      </main>
    );
  }

  const back = (to: Step) => () => {
    setError(null);
    setStep(to);
  };

  return (
    <main className="ios-page">
      {step === "phone" ? (
        <Sheet onBack={back("welcome")}>
          <QuestionStep
            question={{
              id: "phone",
              title: "¿Cuál es tu celular?",
              message: "Solo con invitación. Usa el celular que registramos.",
              valid: isValidPhone(phone),
              field: <Input label="Celular" value={phone} onChange={(value) => { setPhone(value); setNewPhone(null); }} inputMode="tel" autoComplete="tel" placeholder="55 1234 5678" autoFocus />,
              footer: needsAccount ? <Help>Este celular todavía no tiene cuenta.</Help> : inviteOnly ? <Help>Por ahora rentacuenta es solo con invitación. Explora la demo para conocerla.</Help> : null,
            }}
            action={needsAccount ? "Crear cuenta" : "Continuar"}
            working={working}
            error={error}
            onSubmit={() => {
              if (!needsAccount) return void requestCode();
              setEntry("start");
              setIsNew(true);
              setCode("");
              setStep("code");
            }}
          />
        </Sheet>
      ) : null}

      {step === "code" ? (
        <Sheet onBack={back("phone")}>
          <QuestionStep
            question={{
              id: "code",
              title: "¿Cuál es el código?",
              message: `${isNew ? "Vamos a crear tu cuenta. " : ""}Te lo mandamos al ${displayPhone(phone)}.`,
              valid: code.length === 6,
              field: <Input label="Código" value={code} onChange={(v) => setCode(v.replace(/\D/g, "").slice(0, 6))} inputMode="numeric" autoComplete="one-time-code" placeholder="Código de 6 dígitos" autoFocus />,
            }}
            action="Entrar"
            working={working}
            error={error}
            onSubmit={() => verify()}
          />
        </Sheet>
      ) : null}

      {step === "name" ? (
        <Sheet onBack={back("code")}>
          <QuestionStep
            question={{
              id: "name",
              title: "¿Cómo te llamas?",
              message: "Así aparecerá en tus recibos.",
              valid: name.trim().length >= 2,
              field: <Input label="Nombre y apellidos" value={name} onChange={setName} autoComplete="name" placeholder="Nombre y apellidos" autoFocus />,
            }}
            action="Crear cuenta"
            working={working}
            error={error}
            onSubmit={() => finish()}
          />
        </Sheet>
      ) : null}

      {step === "demo" ? (
        <DemoAccounts
          base={base}
          onSignedIn={(token) => onSignedIn("demo", token)}
          onBack={() => { onMode("prod"); setStep("welcome"); }}
        />
      ) : null}
    </main>
  );
}

/** "¿Con qué cuenta entras?": one tap signs a seeded account in by the same code flow, with the demo code the backend returns. */
function DemoAccounts({ base, onSignedIn, onBack }: { base: string; onSignedIn: (token: string) => void; onBack: () => void }) {
  const [accounts, setAccounts] = useState<DemoAccount[] | null>(null);
  const [working, setWorking] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let live = true;
    call<DemoAccount[]>("auth:demoAccounts", {}, { base }).then(
      (list) => live && setAccounts(list),
      (e) => {
        if (!live) return;
        setAccounts([]);
        setError(appErrorMessage(e));
      },
    );
    return () => {
      live = false;
    };
  }, [base]);

  async function signIn(account: DemoAccount) {
    setWorking(account.phone);
    setError(null);
    try {
      const request = await call<CodeRequest>("auth:requestCode", { phone: account.phone }, { base });
      if (!request.demoCode) throw new Error("no demo code");
      const result = await call<VerifyOutcome>("auth:verifyCode", { phone: account.phone, code: request.demoCode, deviceLabel: "Web" }, { base });
      if (result.ok && result.status === "signedIn") return onSignedIn(result.sessionToken);
      setError("No pudimos entrar con esa cuenta. Intenta con otra.");
    } catch (e) {
      setError(appErrorMessage(e));
    }
    setWorking(null);
  }

  return (
    <Sheet onBack={onBack}>
      <div className="question-head">
        <h1>¿Con qué cuenta entras?</h1>
        <p>Elige una cuenta para explorar.</p>
      </div>
      {accounts === null ? <p className="help" aria-busy="true">Cargando…</p> : null}
      {accounts && accounts.length === 0 && !error ? <Help>La demo no está disponible por ahora.</Help> : null}
      <Rows>
        {accounts?.map((account) => (
          <li key={account.phone}>
            <button type="button" className="row" disabled={working !== null} onClick={() => signIn(account)}>
              <Avatar name={account.name} />
              <span className="row-text">
                <span className="row-title">{account.name}</span>
                <span className="row-detail">{account.detail}</span>
              </span>
              <span className="row-detail">{working === account.phone ? "Entrando…" : displayPhone(account.phone)}</span>
            </button>
          </li>
        ))}
      </Rows>
      <ErrorLine message={error} />
    </Sheet>
  );
}
