"use client";

import type { ReactNode } from "react";
import { StatusText, type StatusTone } from "../_components/status-text";
import { RpcError } from "@/lib/rpc";
import { appErrorMessage } from "@/lib/messages";
import { useApp } from "./app-context";

export function Field({
  label,
  value,
  onChange,
  hint,
  type = "text",
  ...rest
}: {
  label: string;
  value: string;
  onChange: (value: string) => void;
  hint?: string;
  type?: string;
} & Omit<React.InputHTMLAttributes<HTMLInputElement>, "value" | "onChange" | "type">) {
  return (
    <label className="field">
      <span className="field-label">{label}</span>
      <input className="field-input" type={type} value={value} onChange={(e) => onChange(e.target.value)} {...rest} />
      {hint ? <span className="note">{hint}</span> : null}
    </label>
  );
}

export function Select({
  label,
  value,
  onChange,
  options,
  placeholder,
}: {
  label: string;
  value: string;
  onChange: (value: string) => void;
  options: { value: string; label: string }[];
  placeholder?: string;
}) {
  return (
    <label className="field">
      <span className="field-label">{label}</span>
      <select className="field-input" value={value} onChange={(e) => onChange(e.target.value)}>
        {placeholder ? <option value="">{placeholder}</option> : null}
        {options.map((o) => (
          <option key={o.value} value={o.value}>
            {o.label}
          </option>
        ))}
      </select>
    </label>
  );
}

/** A screen of the signed-in app: an optional back button, a title and a lead. */
export function Screen({ title, lead, back = false, children }: { title: string; lead?: string; back?: boolean; children: ReactNode }) {
  const { pop } = useApp();
  return (
    <section className="app-screen">
      {back ? (
        <button type="button" className="app-back" onClick={pop}>
          ← Atrás
        </button>
      ) : null}
      <h1>{title}</h1>
      {lead ? <p className="lead">{lead}</p> : null}
      {children}
    </section>
  );
}

export function Loading() {
  return (
    <p className="note" aria-busy="true">
      Cargando…
    </p>
  );
}

export function LoadError({ error }: { error: RpcError | null }) {
  if (!error) return null;
  return (
    <p className="error-text" role="alert">
      {appErrorMessage(error)}
    </p>
  );
}

export function SectionTitle({ children }: { children: ReactNode }) {
  return <h2 className="app-section-title">{children}</h2>;
}

export function Empty({ title, message, children }: { title: string; message: string; children?: ReactNode }) {
  return (
    <div className="app-empty">
      <h2>{title}</h2>
      <p className="lead">{message}</p>
      {children}
    </div>
  );
}

const BADGE_TONE: Record<string, StatusTone> = {
  Pagado: "paid",
  "Pagado · sin CoDi": "neutral",
  Pendiente: "pending",
  Atrasado: "late",
};
export function Badge({ badge }: { badge: string }) {
  return <StatusText tone={BADGE_TONE[badge] ?? "neutral"}>{badge}</StatusText>;
}

/** A button-shaped row of a list: a title and amount, then detail. */
export function Row({
  title,
  trailing,
  detail,
  onClick,
  status,
}: {
  title: ReactNode;
  trailing?: ReactNode;
  detail?: ReactNode;
  onClick?: () => void;
  status?: ReactNode;
}) {
  const body = (
    <>
      <span className="ledger-head">
        <span className="amount app-row-title">{title}</span>
        {trailing ? <span className="amount">{trailing}</span> : null}
      </span>
      {status || detail ? (
        <span className="ledger-detail">
          {status} {detail}
        </span>
      ) : null}
    </>
  );
  return <li>{onClick ? <button type="button" className="row-link" onClick={onClick}>{body}</button> : <div className="row-static">{body}</div>}</li>;
}

export function SubmitBar({
  label,
  working,
  disabled,
  error,
  onCancel,
}: {
  label: string;
  working: boolean;
  disabled?: boolean;
  error: string | null;
  onCancel?: () => void;
}) {
  return (
    <>
      {error ? (
        <p className="error-text" role="alert">
          {error}
        </p>
      ) : null}
      <div className="actions app-actions-start">
        <button type="submit" className="button primary" disabled={working || disabled}>
          {working ? "Guardando…" : label}
        </button>
        {onCancel ? (
          <button type="button" className="button secondary" onClick={onCancel}>
            Cancelar
          </button>
        ) : null}
      </div>
    </>
  );
}

import { useState } from "react";

/** Runs a mutation with a working flag and the message of its error. Resolves true when it succeeded. */
export function useAction() {
  const [working, setWorking] = useState(false);
  const [error, setError] = useState<string | null>(null);
  async function run(work: () => Promise<unknown>): Promise<boolean> {
    setWorking(true);
    setError(null);
    try {
      await work();
      return true;
    } catch (e) {
      setError(appErrorMessage(e));
      return false;
    } finally {
      setWorking(false);
    }
  }
  return { working, error, setError, run };
}

/** Copies a link to the clipboard and says so; falls back to a prompt-free message when the browser refuses. */
export function CopyButton({ text, label = "Copiar enlace" }: { text: string; label?: string }) {
  const [state, setState] = useState<"idle" | "copied" | "failed">("idle");
  return (
    <button
      type="button"
      className="button secondary"
      onClick={async () => {
        try {
          await navigator.clipboard.writeText(text);
          setState("copied");
        } catch {
          setState("failed");
        }
      }}
    >
      {state === "copied" ? "Enlace copiado" : state === "failed" ? "No se pudo copiar" : label}
    </button>
  );
}
