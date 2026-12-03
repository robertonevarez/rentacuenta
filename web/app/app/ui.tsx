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
export function Screen({ title, lead, back = false, question = false, children }: { title: string; lead?: string; back?: boolean; question?: boolean; children: ReactNode }) {
  const { pop } = useApp();
  return (
    <section className={question ? "app-screen app-question" : "app-screen"}>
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

/** The ledger row: name and amount, then one quiet detail line. Late is the only color (a dot and the line); paid dims the amount and adds a check. */
export function LedgerRow({
  name,
  detail,
  amount,
  late = false,
  paid = false,
  onClick,
}: {
  name: ReactNode;
  detail?: ReactNode;
  amount?: ReactNode;
  late?: boolean;
  paid?: boolean;
  onClick?: () => void;
}) {
  const body = (
    <>
      <span className="ledger-head">
        <strong className="app-row-title">{name}</strong>
        {amount !== undefined ? (
          <span className={paid ? "ledger-amount paid" : "ledger-amount"}>
            {paid ? (
              <span className="ledger-check" aria-hidden="true">
                ✓
              </span>
            ) : null}
            <span className="amount">{amount}</span>
          </span>
        ) : null}
      </span>
      {detail ? (
        <span className={late ? "ledger-detail app-late" : "ledger-detail"}>
          {late ? <span className="app-dot" aria-hidden="true" /> : null}
          {detail}
        </span>
      ) : null}
    </>
  );
  return <li>{onClick ? <button type="button" className="row-link" onClick={onClick}>{body}</button> : <div className="row-static">{body}</div>}</li>;
}

/** CollectedSummary: the month, what has come in, "cobrado de", and one capsule per rent, paid first. */
export function CollectedSummary({
  label,
  paid,
  total,
  segments,
  prefix = "cobrado de",
}: {
  label?: string;
  paid: string;
  total: string;
  segments?: boolean[];
  prefix?: string;
}) {
  return (
    <div className="app-summary">
      {label ? <p className="ledger-month">{label}</p> : null}
      <p className="ledger-total">{paid}</p>
      <p className="ledger-sub">
        {prefix} {total}
      </p>
      {segments ? (
        <div className="ledger-bar" aria-hidden="true">
          {segments.map((isPaid, i) => (
            <span key={i} className={isPaid ? "ledger-segment paid" : "ledger-segment"} />
          ))}
        </div>
      ) : null}
    </div>
  );
}

/** Text tabs ("Este mes" | "Historial", "Pagos" | "Renta"): words, the chosen one in ink with an underline. */
export function TextTabs<T extends string>({ tabs, value, onChange }: { tabs: { id: T; label: string }[]; value: T; onChange: (id: T) => void }) {
  return (
    <div className="app-texttabs" role="tablist">
      {tabs.map((t) => (
        <button key={t.id} type="button" role="tab" aria-selected={value === t.id} className="app-texttab" onClick={() => onChange(t.id)}>
          {t.label}
        </button>
      ))}
    </div>
  );
}

/** MonthStrip: the last twelve months as dots. Ink paid, late color unpaid past grace, ink ring due, quiet fill no charge. */
export function MonthStrip({ states }: { states: ("paid" | "late" | "due" | "none")[] }) {
  return (
    <div className="month-strip" aria-hidden="true">
      {states.map((s, i) => (
        <span key={i} className={`month-dot ${s}`} />
      ))}
    </div>
  );
}
