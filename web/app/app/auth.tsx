"use client";

import { useEffect, useState } from "react";
import { HeroBackdrop } from "../_components/hero-backdrop";
import { SiteFooter, SiteHeader } from "../site-chrome";
import { PITCH } from "@/lib/site";
import { type Mode, baseFor } from "@/lib/app-session";
import type { AuthSuccess, CodeRequest, DemoAccount, VerifyOutcome } from "@/lib/app-types";
import { displayPhone, isValidPhone, normalizePhone } from "@/lib/app-validation";
import { appErrorMessage } from "@/lib/messages";
import { call } from "@/lib/rpc";
import { Field } from "./ui";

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

  async function requestCode(e?: React.FormEvent) {
    e?.preventDefault();
    if (!isValidPhone(phone)) return setError("El celular lleva 10 dígitos.");
    const result = await run(() => call<CodeRequest>("auth:requestCode", { phone: normalizePhone(phone) }, { base }));
    if (!result) setInviteOnly(true);
    if (result) {
      setIsNew(result.isNewUser);
      setCode("");
      setStep("code");
    }
  }

  async function verify(e: React.FormEvent) {
    e.preventDefault();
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

  async function finish(e: React.FormEvent) {
    e.preventDefault();
    if (name.trim().length < 2) return setError("Escribe tu nombre y apellidos.");
    const result = await run(() => call<AuthSuccess>("auth:completeSignUp", { signupToken, name: name.trim(), deviceLabel: "Web" }, { base }));
    if (result) onSignedIn(mode, result.sessionToken);
  }

  if (step === "welcome") {
    return (
      <>
        <SiteHeader />
        <main className="landing">
          <section className="hero app-welcome">
            <HeroBackdrop />
            <div className="wrap">
              <div className="column centered">
                <h1>{PITCH}.</h1>
                <p className="lead">Cobra o paga la renta con CoDi, directo a la cuenta. El banco confirma cada pago.</p>
                <div className="actions">
                  <button type="button" className="button primary" onClick={() => setStep("phone")}>
                    Empezar
                  </button>
                  <button type="button" className="button secondary" onClick={() => setStep("phone")}>
                    Iniciar sesión
                  </button>
                </div>
                <p className="note app-welcome-note">Por ahora, solo con invitación.</p>
                <div className="actions app-demo">
                  <button type="button" className="button ink" onClick={() => { onMode("demo"); setStep("demo"); }}>
                    Explorar como demo
                  </button>
                </div>
              </div>
            </div>
          </section>
        </main>
        <SiteFooter />
      </>
    );
  }

  return (
    <>
      <SiteHeader />
      <main className="wrap app-auth">
        <div className="column centered">
          {step === "phone" ? (
            <form onSubmit={requestCode}>
              <h1>¿Cuál es tu celular?</h1>
              <p className="lead">Solo con invitación. Usa el celular que registramos.</p>
              <Field label="Celular" value={phone} onChange={setPhone} inputMode="tel" autoComplete="tel" placeholder="55 1234 5678" autoFocus />
              {error ? <p className="error-text" role="alert">{error}</p> : null}
              {inviteOnly ? <p className="note">Por ahora rentacuenta es solo con invitación. Explora la demo para conocerla.</p> : null}
              <div className="actions">
                <button type="submit" className="button primary" disabled={working || !isValidPhone(phone)}>
                  {working ? "Enviando…" : "Continuar"}
                </button>
                <button type="button" className="button secondary" onClick={() => { setError(null); setStep("welcome"); }}>
                  Atrás
                </button>
              </div>
            </form>
          ) : null}

          {step === "code" ? (
            <form onSubmit={verify}>
              <h1>Escribe tu código</h1>
              <p className="lead">
                {isNew ? "Vamos a crear tu cuenta con " : "Entra con "}
                {displayPhone(phone)}. Escribe el código de 6 dígitos.
              </p>
              <Field label="Código" value={code} onChange={(v) => setCode(v.replace(/\D/g, "").slice(0, 6))} inputMode="numeric" autoComplete="one-time-code" placeholder="123456" autoFocus />
              {error ? <p className="error-text" role="alert">{error}</p> : null}
              <div className="actions">
                <button type="submit" className="button primary" disabled={working || code.length !== 6}>
                  {working ? "Verificando…" : "Entrar"}
                </button>
                <button type="button" className="button secondary" onClick={() => { setError(null); setStep("phone"); }}>
                  Cambiar celular
                </button>
              </div>
            </form>
          ) : null}

          {step === "name" ? (
            <form onSubmit={finish}>
              <h1>¿Cómo te llamas?</h1>
              <p className="lead">Tu nombre y apellidos, como aparecerán en tus recibos.</p>
              <Field label="Nombre y apellidos" value={name} onChange={setName} autoComplete="name" autoFocus />
              {error ? <p className="error-text" role="alert">{error}</p> : null}
              <div className="actions">
                <button type="submit" className="button primary" disabled={working || name.trim().length < 2}>
                  {working ? "Creando…" : "Crear cuenta"}
                </button>
              </div>
            </form>
          ) : null}

          {step === "demo" ? (
            <DemoAccounts
              base={base}
              onSignedIn={(token) => onSignedIn("demo", token)}
              onBack={() => { onMode("prod"); setStep("welcome"); }}
            />
          ) : null}
        </div>
      </main>
      <SiteFooter />
    </>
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
    <div>
      <h1>¿Con qué cuenta entras?</h1>
      <p className="lead">Elige una cuenta para explorar.</p>
      {accounts === null ? <p className="note" aria-busy="true">Cargando…</p> : null}
      {accounts && accounts.length === 0 && !error ? <p className="note">La demo no está disponible por ahora.</p> : null}
      <ul className="ledger-rows">
        {accounts?.map((account) => (
          <li key={account.phone}>
            <button type="button" className="row-link" disabled={working !== null} onClick={() => signIn(account)}>
              <span className="ledger-head">
                <span className="amount">{account.name}</span>
                <span className="note">{working === account.phone ? "Entrando…" : displayPhone(account.phone)}</span>
              </span>
              <span className="ledger-detail">{account.detail}</span>
            </button>
          </li>
        ))}
      </ul>
      {error ? <p className="error-text" role="alert">{error}</p> : null}
      <div className="actions">
        <button type="button" className="button secondary" onClick={onBack}>
          Volver
        </button>
      </div>
    </div>
  );
}
