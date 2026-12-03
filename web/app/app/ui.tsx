"use client";

import { createContext, useContext, useEffect, useId, useRef, useState, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { SketchIcon, type IconName } from "../_components/sketch-icon";
import { StatusText, type StatusTone } from "../_components/status-text";
import { RpcError } from "@/lib/rpc";
import { appErrorMessage } from "@/lib/messages";
import { useApp } from "./app-context";

/* The web versions of ios/Rentacuenta/DesignSystem. */

export function IconButton({ icon, label, onClick, className = "", expanded, controls }: { icon: IconName | "close"; label: string; onClick: () => void; className?: string; expanded?: boolean; controls?: string }) {
  return (
    <button type="button" className={`glass-button ${className}`} aria-label={label} aria-expanded={expanded} aria-controls={controls} onClick={onClick}>
      {icon === "close" ? <span aria-hidden="true">✕</span> : <SketchIcon name={icon} />}
    </button>
  );
}

/** A screen: the navigation bar (back button, trailing item), then the large title and its subtitle. */
export function Screen({ title, lead, back = false, trailing, children }: { title: string; lead?: string; back?: boolean; trailing?: ReactNode; children: ReactNode }) {
  const { pop } = useApp();
  return (
    <section>
      <div className="nav-bar">
        {back ? <IconButton icon="chevron-right" className="back" label="Atrás" onClick={pop} /> : <span />}
        {trailing ?? <span />}
      </div>
      <header className="nav-head">
        <h1 className="nav-title">{title}</h1>
        {lead ? <p className="nav-subtitle">{lead}</p> : null}
      </header>
      {children}
    </section>
  );
}

/** A full sheet: the close button at the top trailing edge, an optional inline title, no tab bar. */
export function Sheet({ title, onBack, onClose, children }: { title?: string; onBack?: () => void; onClose?: () => void; children: ReactNode }) {
  return (
    <section className="sheet">
      <div className="nav-bar">
        {onBack ? <IconButton icon="chevron-right" className="back" label="Atrás" onClick={onBack} /> : <span className="nav-spacer" />}
        <p className="nav-inline">{title}</p>
        {onClose ? <IconButton icon="close" label="Cerrar" onClick={onClose} /> : <span className="nav-spacer" />}
      </div>
      {children}
    </section>
  );
}

/** Where pinned actions render: outside the scrolling page, so the page's fade never dims them. */
export const BarHostContext = createContext<HTMLElement | null>(null);

/** The pinned action of a screen. */
export function BottomBar({ children }: { children: ReactNode }) {
  const host = useContext(BarHostContext);
  const bar = <div className="bottom-bar">{children}</div>;
  return host ? createPortal(bar, host) : bar;
}

export function Primary({ children, onClick, disabled, type = "button", form }: { children: ReactNode; onClick?: () => void; disabled?: boolean; type?: "button" | "submit"; form?: string }) {
  return (
    <button type={type} form={form} className="button primary" onClick={onClick} disabled={disabled}>
      {children}
    </button>
  );
}

export function Secondary({ children, onClick, disabled }: { children: ReactNode; onClick?: () => void; disabled?: boolean }) {
  return (
    <button type="button" className="button secondary" onClick={onClick} disabled={disabled}>
      {children}
    </button>
  );
}

export function Loading() {
  return (
    <p className="help" aria-busy="true">
      Cargando…
    </p>
  );
}

export function ErrorLine({ message }: { message: string | null }) {
  if (!message) return null;
  return (
    <p className="error-text" role="alert">
      {message}
    </p>
  );
}

export function LoadError({ error }: { error: RpcError | null }) {
  return <ErrorLine message={error ? appErrorMessage(error) : null} />;
}

export function SectionTitle({ children }: { children: ReactNode }) {
  return <h2 className="section-label">{children}</h2>;
}

export function Rows({ children }: { children: ReactNode }) {
  return <ul className="rows">{children}</ul>;
}

export function Help({ children }: { children: ReactNode }) {
  return <p className="help">{children}</p>;
}

export function LeadingHeader({ title, message }: { title: string; message: string }) {
  return (
    <div className="leading">
      <h2>{title}</h2>
      <p>{message}</p>
    </div>
  );
}

export function initials(name: string): string {
  return name.split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0].toLocaleUpperCase("es-MX")).join("");
}

export function Avatar({ name, icon, filled = false }: { name?: string; icon?: IconName; filled?: boolean }) {
  return (
    <span className={filled ? "avatar filled" : "avatar"} aria-hidden="true">
      {icon ? <SketchIcon name={icon} /> : initials(name ?? "")}
    </span>
  );
}

function RowShell({ onClick, disabled, className = "row", children }: { onClick?: () => void; disabled?: boolean; className?: string; children: ReactNode }) {
  return (
    <li>
      {onClick ? (
        <button type="button" className={className} onClick={onClick} disabled={disabled}>
          {children}
        </button>
      ) : (
        <div className={className}>{children}</div>
      )}
    </li>
  );
}

const Chevron = () => (
  <span className="chevron" aria-hidden="true">
    <SketchIcon name="chevron-right" />
  </span>
);

/** LedgerRow: initials, name, one quiet detail line, the amount. Late is the only color; paid dims the amount and adds a check. */
export function LedgerRow({
  name,
  detail,
  amount,
  late = false,
  paid = false,
  avatar = true,
  disabled,
  onClick,
}: {
  name: string;
  detail?: ReactNode;
  amount?: ReactNode;
  late?: boolean;
  paid?: boolean;
  avatar?: boolean;
  disabled?: boolean;
  onClick?: () => void;
}) {
  return (
    <RowShell onClick={onClick} disabled={disabled}>
      {avatar ? <Avatar name={name} /> : null}
      <span className="row-text">
        <span className="row-title">{name}</span>
        {detail ? (
          <span className={late ? "row-detail late" : "row-detail"}>
            {late ? <span className="app-dot" aria-hidden="true" /> : null}
            {detail}
          </span>
        ) : null}
      </span>
      {amount !== undefined ? (
        <span className={paid ? "row-amount paid" : "row-amount"}>
          {paid ? <SketchIcon name="check" /> : null}
          {amount}
        </span>
      ) : null}
    </RowShell>
  );
}

/** ChoiceRow: an icon on a quiet circle, the choice, one line and a chevron. */
export function ChoiceRow({ icon, title, detail, onClick }: { icon: IconName; title: string; detail: string; onClick: () => void }) {
  return (
    <RowShell onClick={onClick}>
      <Avatar icon={icon} />
      <span className="row-text">
        <span className="row-title">{title}</span>
        <span className="row-detail">{detail}</span>
      </span>
      <Chevron />
    </RowShell>
  );
}

/** SetupStepRow: the number (a check once done), the step and an optional line. */
export function SetupStepRow({ number, title, detail, done, onClick }: { number: number; title: string; detail?: string; done: boolean; onClick: () => void }) {
  return (
    <RowShell onClick={onClick}>
      {done ? <Avatar icon="check" filled /> : <span className="avatar" aria-hidden="true">{number}</span>}
      <span className="row-text">
        <span className="row-title">{title}</span>
        {detail ? <span className="row-detail">{detail}</span> : null}
      </span>
    </RowShell>
  );
}

/** A row that pushes a screen: its name, an optional value and a chevron. */
export function NavRow({ label, value, onClick }: { label: string; value?: string; onClick: () => void }) {
  return (
    <RowShell onClick={onClick}>
      <span className="row-label">{label}</span>
      {value ? <span className="row-value">{value}</span> : null}
      <Chevron />
    </RowShell>
  );
}

/** LabeledContent: label and value. */
export function ValueRow({ label, value }: { label: string; value: ReactNode }) {
  return (
    <RowShell>
      <span className="row-label">{label}</span>
      <span className="row-value">{value}</span>
    </RowShell>
  );
}

/** A text button in a list, in the action blue (or the danger red). */
export function ActionRow({ label, onClick, destructive = false, disabled }: { label: string; onClick: () => void; destructive?: boolean; disabled?: boolean }) {
  return (
    <RowShell onClick={onClick} disabled={disabled}>
      <span className={destructive ? "row-action destructive" : "row-action"}>{label}</span>
    </RowShell>
  );
}

/** StatusRow: title, then the status word in its color and the detail. No pills. */
export function StatusRow({ title, status, tone, detail }: { title: string; status: string; tone: StatusTone; detail?: string }) {
  return (
    <RowShell>
      <span className="row-text">
        <span className="row-title">{title}</span>
        <span className="row-detail">
          <StatusText tone={tone}>{status}</StatusText>
          {detail ? ` · ${detail}` : ""}
        </span>
      </span>
    </RowShell>
  );
}

/** Runs a mutation with a working flag and the message of its error. Resolves true when it succeeded. */
export function useAction() {
  const [working, setWorking] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [code, setCode] = useState<string | null>(null);
  async function run(work: () => Promise<unknown>): Promise<boolean> {
    setWorking(true);
    setError(null);
    setCode(null);
    try {
      await work();
      return true;
    } catch (e) {
      setError(appErrorMessage(e));
      setCode(e instanceof RpcError ? e.code : null);
      return false;
    } finally {
      setWorking(false);
    }
  }
  return { working, error, code, setError, run };
}

/** Copies a link to the clipboard and says so, as a text button in a list. */
export function CopyRow({ text, label = "Copiar enlace" }: { text: string; label?: string }) {
  const [state, setState] = useState<"idle" | "copied" | "failed">("idle");
  return (
    <ActionRow
      label={state === "copied" ? "Enlace copiado" : state === "failed" ? "No se pudo copiar" : label}
      onClick={async () => {
        try {
          await navigator.clipboard.writeText(text);
          setState("copied");
        } catch {
          setState("failed");
        }
      }}
    />
  );
}

/** CollectedSummary: the month, what has come in, "cobrado de", and one capsule per rent, paid first. */
export function CollectedSummary({ label, paid, total, segments, prefix = "cobrado de" }: { label?: string; paid: string; total: string; segments?: boolean[]; prefix?: string }) {
  return (
    <div className="summary">
      {label ? <p className="ledger-month">{label.charAt(0).toUpperCase() + label.slice(1)}</p> : null}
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

/** RentDueSummary: a quiet title, the amount large, one status line and one detail line. */
export function RentDueSummary({ title, amount, status, detail, late = false, paid = false, onClick }: { title: string; amount: string; status: string; detail?: string; late?: boolean; paid?: boolean; onClick?: () => void }) {
  const body = (
    <>
      <span className="ledger-month">{title}</span>
      <span className="ledger-total">{amount}</span>
      <span className={late ? "due-status late" : "due-status"}>
        {late ? <span className="app-dot" aria-hidden="true" /> : null}
        {paid ? <span aria-hidden="true">✓</span> : null}
        {status}
      </span>
      {detail ? <span className="row-detail">{detail}</span> : null}
    </>
  );
  return onClick ? (
    <button type="button" className="summary" onClick={onClick}>
      {body}
    </button>
  ) : (
    <div className="summary">{body}</div>
  );
}

/** TextTabs: words, the chosen one in ink with a short blue underline. */
export function TextTabs<T extends string>({ tabs, value, onChange }: { tabs: { id: T; label: string }[]; value: T; onChange: (id: T) => void }) {
  return (
    <div className="text-tabs" role="tablist">
      {tabs.map((t) => (
        <button key={t.id} type="button" role="tab" aria-selected={value === t.id} className="text-tab" onClick={() => onChange(t.id)}>
          {t.label}
        </button>
      ))}
    </div>
  );
}

/** MonthStrip: the last twelve months as dots with their initials. */
export function MonthStrip({ months }: { months: { state: "paid" | "late" | "due" | "none"; initial: string }[] }) {
  return (
    <div className="month-strip" aria-hidden="true">
      {months.map((m, i) => (
        <span key={i}>
          <span className={`month-dot ${m.state}`} />
          {m.initial}
        </span>
      ))}
    </div>
  );
}

/** The one field of a question step, on the quiet fill. */
export function Input({ label, value, onChange, ...rest }: { label: string; value: string; onChange: (value: string) => void } & Omit<React.InputHTMLAttributes<HTMLInputElement>, "value" | "onChange">) {
  return <input className="field-input" aria-label={label} value={value} onChange={(e) => onChange(e.target.value)} {...rest} />;
}

/** The one picker of a question step: rows on the fill, the chosen one checked. */
export function Options({ value, onChange, options }: { value: string; onChange: (value: string) => void; options: { value: string; label: string }[] }) {
  return (
    <ul className="options">
      {options.map((o) => (
        <li key={o.value}>
          <button type="button" className="row" aria-pressed={value === o.value} onClick={() => onChange(o.value)}>
            <span className="row-label">{o.label}</span>
            <SketchIcon name="check" />
          </button>
        </li>
      ))}
    </ul>
  );
}

/**
 * A wheel of numbers, like the iOS picker: the rows scroll and snap, the one in the middle band is the
 * value. Arrow keys, Home/End and a tap on a row also choose. Reads as a listbox.
 */
export function Wheel({ label, value, onChange, options }: { label: string; value: string; onChange: (value: string) => void; options: { value: string; label: string }[] }) {
  const ref = useRef<HTMLDivElement>(null);
  const uid = useId();
  const settle = useRef<ReturnType<typeof setTimeout> | null>(null);
  const index = Math.max(0, options.findIndex((o) => o.value === value));
  const rowHeight = () => (ref.current?.querySelector<HTMLElement>(".wheel-row")?.offsetHeight ?? 0) || 1;

  // Start on the value; later changes from keys or taps scroll there smoothly.
  useEffect(() => {
    const el = ref.current;
    if (el) el.scrollTop = index * rowHeight();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  useEffect(() => () => {
    if (settle.current) clearTimeout(settle.current);
  }, []);

  function go(next: number) {
    const i = Math.min(options.length - 1, Math.max(0, next));
    onChange(options[i].value);
    ref.current?.scrollTo({ top: i * rowHeight(), behavior: "smooth" });
  }

  return (
    <div className="wheel">
      <div
        ref={ref}
        className="wheel-scroll"
        role="listbox"
        tabIndex={0}
        aria-label={label}
        aria-activedescendant={`${uid}-${index}`}
        onScroll={() => {
          if (settle.current) clearTimeout(settle.current);
          settle.current = setTimeout(() => {
            const el = ref.current;
            if (!el) return;
            const i = Math.min(options.length - 1, Math.max(0, Math.round(el.scrollTop / rowHeight())));
            if (options[i].value !== value) onChange(options[i].value);
          }, 80);
        }}
        onKeyDown={(e) => {
          const moves: Record<string, number> = { ArrowDown: index + 1, ArrowUp: index - 1, Home: 0, End: options.length - 1, PageDown: index + 5, PageUp: index - 5 };
          if (e.key in moves) {
            e.preventDefault();
            go(moves[e.key]);
          }
        }}
      >
        {options.map((o, i) => (
          <div key={o.value} id={`${uid}-${i}`} role="option" aria-selected={i === index} className="wheel-row" onClick={() => go(i)}>
            {o.label}
          </div>
        ))}
      </div>
    </div>
  );
}

export type Question = {
  id: string;
  title: string;
  message?: string;
  field: ReactNode;
  footer?: ReactNode;
  valid: boolean;
  /** Server error codes about this step's answer: such an error shows here, and the flow returns to it. */
  errors?: string[];
};

/** QuestionStep: a centered question, its one input, help or errors under it, and the one action pinned at the bottom. */
export function QuestionStep({ question, action, working, error, onSubmit, children }: { question: Question; action: string; working?: boolean; error?: string | null; onSubmit: () => void; children?: ReactNode }) {
  // The button is pinned outside the page, so it names its form.
  const id = useId();
  return (
    <form
      id={id}
      onSubmit={(e) => {
        e.preventDefault();
        if (question.valid && !working) onSubmit();
      }}
    >
      <div className="question-head">
        <h1>{question.title}</h1>
        {question.message ? <p>{question.message}</p> : null}
      </div>
      {question.field}
      <div className="field-footer">
        {question.footer}
        <ErrorLine message={error ?? null} />
      </div>
      <BottomBar>
        <Primary type="submit" form={id} disabled={!question.valid || working}>
          {working ? "Guardando…" : action}
        </Primary>
        {children}
      </BottomBar>
    </form>
  );
}

/** One screen per question, in a sheet. Back returns to the previous question with its answer kept. A server error shows on the step whose answer caused it (the flow goes back there), otherwise on the last. */
export function QuestionFlow({ questions, action, working, error, errorCode, onFinish, onClose }: { questions: Question[]; action: string; working?: boolean; error?: string | null; errorCode?: string | null; onFinish: () => void; onClose?: () => void }) {
  const { pop } = useApp();
  const [index, setIndex] = useState(0);
  const at = Math.min(index, questions.length - 1);
  const question = questions[at];
  const last = at === questions.length - 1;
  const owner = errorCode ? questions.findIndex((q) => q.errors?.includes(errorCode)) : -1;
  const shown = useRef<string | null>(null);
  useEffect(() => {
    // Go back to the step that owns a new error, once per error.
    const key = error && owner >= 0 ? `${errorCode}:${error}` : null;
    if (key && shown.current !== key) setIndex(owner);
    shown.current = key;
  }, [error, errorCode, owner]);
  const stepError = owner >= 0 ? (at === owner ? error : null) : last ? error : null;
  return (
    <Sheet onBack={at > 0 ? () => setIndex(at - 1) : undefined} onClose={onClose ?? pop}>
      <QuestionStep key={question.id} question={question} action={last ? action : "Continuar"} working={working} error={stepError ?? null} onSubmit={last ? onFinish : () => setIndex(at + 1)} />
    </Sheet>
  );
}
