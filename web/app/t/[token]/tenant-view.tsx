"use client";

import { type RefObject, useEffect, useRef } from "react";
import { QrCode } from "../../_components/qr-code";
import { StatusText, type StatusTone } from "../../_components/status-text";
import { UnavailableState } from "../../_components/unavailable";
import { dueDateFor, formatCountdown, formatDateTime, formatMoney, formatShortDate, nextPeriod } from "@/lib/format";
import { attemptFailureMessage } from "@/lib/messages";
import type { Badge, TenantAttempt, TenantCharge, TenantExtra, TenantHistoryItem, TenantPage } from "@/lib/types";

export type PayKind = "push" | "qr";

export type PaymentPhase =
  | { name: "idle" }
  | { name: "preparing"; kind: PayKind }
  | { name: "waiting"; kind: PayKind; qrString?: string; expiresAt?: number }
  | { name: "paid"; paidAt?: number }
  | { name: "expired"; kind: PayKind }
  | { name: "failed"; kind: PayKind; message: string };

/** `tenantPage.get` returns at most this many months of rent history. */
const HISTORY_LIMIT = 12;

/** What the charge card and the "Otros cobros" rows need, for a month of rent or an extra. */
export type CardCharge = {
  _id: TenantCharge["_id"];
  kind: "rent" | "extra";
  title: string;
  period: string;
  amountCentavos: number;
  dueDate: string;
  status: TenantCharge["status"];
  paidVia?: TenantCharge["paidVia"];
  paidDate?: string;
  badge: Badge;
  payable: boolean;
};

export function rentCard(charge: TenantCharge): CardCharge {
  return { ...charge, kind: "rent", title: `Renta de ${charge.periodLabel}` };
}

export function extraCard(extra: TenantExtra): CardCharge {
  return { ...extra, kind: "extra", title: extra.label, payable: true };
}

/** "Renta de noviembre 2026" for a month, the extra's own name ("Agua", "Depósito") otherwise. */
export function historyTitle(item: TenantHistoryItem): string {
  return item.kind === "extra" ? (item.label ?? "Otro cobro") : item.periodLabel;
}

function historyCard(item: TenantHistoryItem): CardCharge {
  return {
    ...item,
    kind: item.kind,
    title: item.kind === "extra" ? historyTitle(item) : `Renta de ${item.periodLabel}`,
    payable: false,
  };
}

/**
 * Where the payment stands. `now` is null until the page has mounted, so the server render and
 * the first client render agree; after that an open request also expires locally at 0:00.
 */
export function paymentPhase(
  attempt: TenantAttempt | null | undefined,
  sending: PayKind | null,
  now: number | null,
): PaymentPhase {
  if (attempt) {
    if (attempt.status === "paid" || attempt.chargeStatus === "paid") return { name: "paid", paidAt: attempt.paidAt };
    if (attempt.status === "failed") {
      return { name: "failed", kind: attempt.kind, message: attemptFailureMessage(attempt.failureCode) };
    }
    const timedOut = attempt.expiresAt !== undefined && now !== null && now >= attempt.expiresAt;
    if (attempt.status === "expired" || timedOut) return { name: "expired", kind: attempt.kind };
    if (attempt.status === "created") return { name: "preparing", kind: attempt.kind };
    return { name: "waiting", kind: attempt.kind, qrString: attempt.qrString, expiresAt: attempt.expiresAt };
  }
  if (sending) return { name: "preparing", kind: sending };
  return { name: "idle" };
}

const BADGE_TONE: Record<Badge, StatusTone> = {
  Pagado: "paid",
  "Pagado · sin CoDi": "neutral",
  Pendiente: "pending",
  Atrasado: "late",
};

function ChargeStatus({ badge }: { badge: Badge }) {
  return <StatusText tone={BADGE_TONE[badge]}>{badge}</StatusText>;
}

/** "Vence hoy" on the due date, "Venció el 20 nov" after it, "Vence el 20 nov" before. */
export function dueLine(dueDate: string, today: string): string {
  if (dueDate === today) return "Vence hoy";
  return dueDate < today ? `Venció el ${formatShortDate(dueDate)}` : `Vence el ${formatShortDate(dueDate)}`;
}

/** One line about a charge's state: "Vence el 5 dic", "Vence hoy", "Venció el 5 dic", "Pagada el 3 nov", "Pagada sin CoDi". */
export function chargeLine(
  charge: Pick<TenantHistoryItem, "status" | "dueDate"> & Partial<Pick<TenantHistoryItem, "paidVia" | "paidDate">>,
  today: string,
): string {
  if (charge.status === "paid") {
    if (charge.paidVia === "declared") return "Pagada sin CoDi";
    return charge.paidDate ? `Pagada el ${formatShortDate(charge.paidDate)}` : "Pagada";
  }
  return dueLine(charge.dueDate, today);
}

/**
 * When the next rent is due after `paid`: another unpaid charge the tenant can pay when there is
 * one still ahead, otherwise the following month's pay day (clamped like the backend, so day 31
 * falls on the 30th or the 28th). Null once the lease has ended.
 */
export function nextDueDate(page: TenantPage, paid: { _id: string; period: string }, today: string): string | null {
  if (page.leaseStatus !== "active") return null;
  const current = page.currentCharge;
  if (current?.payable && current._id !== paid._id) return current.dueDate >= today ? current.dueDate : null;
  return dueDateFor(nextPeriod(paid.period), page.dueDay);
}

function nextDueLine(dueDate: string, today: string): string {
  return dueDate === today ? "La próxima vence hoy" : `La próxima vence el ${formatShortDate(dueDate)}`;
}

const COUNTDOWN_LABEL: Record<PayKind, string> = { push: "La solicitud vence en", qr: "El código vence en" };

function Countdown({ kind, expiresAt, now }: { kind: PayKind; expiresAt?: number; now: number | null }) {
  if (expiresAt === undefined || now === null) return null;
  return (
    <p className="countdown">
      {COUNTDOWN_LABEL[kind]} {formatCountdown(expiresAt - now)}
    </p>
  );
}

type Actions = {
  onPay: (kind: PayKind) => void;
  onDismiss: () => void;
};

const OTHER: Record<PayKind, PayKind> = { push: "qr", qr: "push" };
const START_LABEL: Record<PayKind, string> = { push: "Pagar con CoDi en mi celular", qr: "Mostrar código QR" };
const AGAIN_LABEL: Record<PayKind, string> = { push: "Enviar de nuevo", qr: "Mostrar otro código" };
// The backend refuses only a second open request of the same kind, so either way can be switched to.
const SWITCH_LABEL: Record<PayKind, string> = { push: "Mejor muestra el código QR", qr: "Mejor envíalo a mi celular" };

type PanelProps = {
  phase: PaymentPhase;
  error: string | null;
  now: number | null;
  canPay: boolean;
  nextDue: string | null;
  today: string;
  messageRef: RefObject<HTMLParagraphElement | null>;
} & Actions;

function PaymentPanel({ phase, error, now, canPay, nextDue, today, messageRef, onPay, onDismiss }: PanelProps) {
  const errorLine = error ? (
    <p className="error-text" role="alert">
      {error}
    </p>
  ) : null;

  switch (phase.name) {
    case "idle":
      if (!canPay) return errorLine;
      // A CoDi QR is scanned with the bank app on the phone: on a phone the push is the way to pay,
      // on a computer the QR is.
      return (
        <div className="pay-panel">
          <div className="actions pay-narrow">
            <button type="button" className="button primary" onClick={() => onPay("push")}>
              {START_LABEL.push}
            </button>
            <button type="button" className="button secondary" onClick={() => onPay("qr")}>
              {START_LABEL.qr}
            </button>
          </div>
          <div className="actions pay-wide">
            <button type="button" className="button primary" onClick={() => onPay("qr")}>
              {START_LABEL.qr}
            </button>
            <button type="button" className="button secondary" onClick={() => onPay("push")}>
              Enviar a mi celular
            </button>
          </div>
          {errorLine}
          <p className="pay-help pay-narrow">
            La apruebas en la app de tu banco. ¿Estás en una computadora? Muestra el código QR y escanéalo con tu celular.
          </p>
          <p className="pay-help pay-wide">Escanea el código con la app de tu banco.</p>
        </div>
      );
    case "preparing":
      return (
        <div className="pay-panel">
          <p className="pay-message" ref={messageRef} tabIndex={-1}>
            {phase.kind === "push" ? "Enviando la solicitud…" : "Preparando el código…"}
          </p>
        </div>
      );
    case "waiting":
      return (
        <div className="pay-panel">
          {phase.kind === "qr" && phase.qrString ? <QrCode value={phase.qrString} /> : null}
          <p className="pay-message" ref={messageRef} tabIndex={-1}>
            {phase.kind === "qr" ? "Escanea este código con la app de tu banco." : "Esperando el pago…"}
          </p>
          {phase.kind === "push" ? (
            <p className="pay-help">Abre la app de tu banco para aprobar el pago.</p>
          ) : null}
          <Countdown kind={phase.kind} expiresAt={phase.expiresAt} now={now} />
          <p className="pay-help">Puedes cerrar esta página. Se marca pagada sola.</p>
          {canPay ? (
            <button type="button" className="button secondary" onClick={() => onPay(OTHER[phase.kind])}>
              {SWITCH_LABEL[phase.kind]}
            </button>
          ) : null}
          {errorLine}
        </div>
      );
    case "paid":
      return (
        <div className="pay-panel">
          <p className="pay-done" aria-hidden="true">
            ✓
          </p>
          <p className="pay-message" ref={messageRef} tabIndex={-1}>
            Pagado
          </p>
          <p className="pay-help">{phase.paidAt ? `Pagaste · ${formatDateTime(phase.paidAt)}` : "Pagaste"}</p>
          {nextDue ? <p className="pay-help">{nextDueLine(nextDue, today)}</p> : null}
          <div className="actions">
            <button type="button" className="button primary" onClick={onDismiss}>
              Listo
            </button>
          </div>
        </div>
      );
    case "expired":
    case "failed":
      return (
        <div className="pay-panel">
          {phase.name === "expired" ? (
            <>
              <p className="pay-message" ref={messageRef} tabIndex={-1}>
                La solicitud venció.
              </p>
              {phase.kind === "push" ? <p className="pay-help">No se aprobó a tiempo.</p> : null}
            </>
          ) : (
            <p className="error-text" role="alert" ref={messageRef} tabIndex={-1}>
              {phase.message}
            </p>
          )}
          {canPay ? (
            <div className="actions">
              <button type="button" className="button primary" onClick={() => onPay(phase.kind)}>
                {phase.name === "expired" ? AGAIN_LABEL[phase.kind] : "Intentar de nuevo"}
              </button>
              <button type="button" className="button secondary" onClick={() => onPay(OTHER[phase.kind])}>
                {START_LABEL[OTHER[phase.kind]]}
              </button>
            </div>
          ) : null}
          {errorLine}
        </div>
      );
  }
}

function phaseKey(phase: PaymentPhase): string {
  return "kind" in phase ? `${phase.name}:${phase.kind}` : phase.name;
}

function ChargeCard({
  charge,
  phase,
  error,
  now,
  today,
  nextDue,
  onPay,
  onDismiss,
}: {
  charge: CardCharge;
  phase: PaymentPhase;
  error: string | null;
  now: number | null;
  today: string;
  nextDue: string | null;
} & Actions) {
  const canPay = charge.payable;
  const messageRef = useRef<HTMLParagraphElement | null>(null);
  const key = phaseKey(phase);
  const lastKey = useRef(key);
  const acted = useRef(false);
  // Each phase replaces the panel's content, so focus follows to its status message (or, back at
  // idle, to the charge's status line) instead of falling back to the top of the page. Resuming an
  // open request when the page loads is not the tenant's doing, so it leaves focus alone.
  useEffect(() => {
    if (lastKey.current === key) return;
    const resumed = lastKey.current === "idle" && !acted.current;
    lastKey.current = key;
    if (!resumed) messageRef.current?.focus();
  }, [key]);
  const act = {
    onPay: (kind: PayKind) => {
      acted.current = true;
      onPay(kind);
    },
    onDismiss: () => {
      acted.current = true;
      onDismiss();
    },
  };

  const paidNow = phase.name === "paid";
  return (
    <section className="pay-charge centered" aria-label={charge.kind === "rent" ? "Renta por pagar" : "Cobro por pagar"}>
      <p className="pay-period">{charge.title}</p>
      <p className="pay-amount">{formatMoney(charge.amountCentavos)}</p>
      {paidNow ? null : (
        <p className="pay-status" ref={phase.name === "idle" ? messageRef : undefined} tabIndex={-1}>
          <ChargeStatus badge={charge.badge} /> · <span>{chargeLine(charge, today)}</span>
        </p>
      )}
      {phase.name === "idle" && charge.status === "paid" && nextDue ? (
        <p className="pay-help pay-next">{nextDueLine(nextDue, today)}</p>
      ) : null}
      <div aria-live="polite">
        <PaymentPanel
          phase={phase}
          error={error}
          now={now}
          canPay={canPay}
          nextDue={nextDue}
          today={today}
          messageRef={messageRef}
          onPay={act.onPay}
          onDismiss={act.onDismiss}
        />
      </div>
    </section>
  );
}

/**
 * What else can be paid now, under the card: the unpaid "Otros cobros" (and the month of rent when
 * an extra is on the card), each with its own "Pagar".
 */
function OtherCharges({
  items,
  title,
  today,
  onSelect,
}: {
  items: CardCharge[];
  title: string;
  today: string;
  onSelect: (id: CardCharge["_id"]) => void;
}) {
  if (items.length === 0) return null;
  return (
    <section className="tenant-section" aria-labelledby="otros-cobros">
      <h2 id="otros-cobros">{title}</h2>
      <ul className="ledger-rows history">
        {items.map((item) => (
          <li key={item._id}>
            <div className="ledger-head">
              <strong>{item.title}</strong>
              <span className="amount">{formatMoney(item.amountCentavos)}</span>
            </div>
            <p className="ledger-detail">
              <ChargeStatus badge={item.badge} /> · <span>{chargeLine(item, today)}</span>
            </p>
            <button type="button" className="button secondary row-action" onClick={() => onSelect(item._id)}>
              Pagar
            </button>
          </li>
        ))}
      </ul>
    </section>
  );
}

function HistoryRows({ items, today }: { items: TenantHistoryItem[]; today: string }) {
  return (
    <ul className="ledger-rows history">
      {items.map((item) => (
        <li key={item._id}>
          <div className="ledger-head">
            <strong>{historyTitle(item)}</strong>
            <span className="amount">{formatMoney(item.amountCentavos)}</span>
          </div>
          <p className="ledger-detail">
            <ChargeStatus badge={item.badge} /> · <span>{chargeLine(item, today)}</span>
          </p>
        </li>
      ))}
    </ul>
  );
}

/**
 * The months of rent, then the paid extras in their own list: mixed in, an extra paid long ago sat
 * under the oldest month and above "Mostrando los últimos 12 meses", which counts months only.
 */
function History({ items, truncated, today }: { items: TenantHistoryItem[]; truncated: boolean; today: string }) {
  const months = items.filter((item) => item.kind === "rent");
  const extras = items.filter((item) => item.kind === "extra");
  return (
    <>
      {months.length > 0 ? (
        <section className="tenant-section" aria-labelledby="historial">
          <h2 id="historial">Tus pagos</h2>
          <HistoryRows items={months} today={today} />
          {truncated ? <p className="pay-help history-note">Mostrando los últimos 12 meses</p> : null}
        </section>
      ) : null}
      {extras.length > 0 ? (
        <section className="tenant-section" aria-labelledby="otros-pagos">
          <h2 id="otros-pagos">Otros pagos</h2>
          <HistoryRows items={extras} today={today} />
        </section>
      ) : null}
    </>
  );
}

export function TenantUnavailable() {
  return (
    <UnavailableState
      title="Este enlace ya no está disponible"
      body="Puede que tu arrendador haya generado un enlace nuevo. Pídele el más reciente."
    />
  );
}

/**
 * The charge on the card: one that just got paid (it has moved to the history), else the extra the
 * tenant chose to pay, else the month of rent to pay now.
 */
export function shownCharge(
  page: TenantPage,
  attempt: TenantAttempt | null | undefined,
  selectedId: string | null,
): CardCharge | null {
  const current = page.currentCharge;
  const justPaid = attempt && page.history.find((h) => h._id === attempt.chargeId && h._id !== current?._id);
  if (justPaid) return historyCard(justPaid);
  const selected = selectedId ? page.extras.find((e) => e._id === selectedId) : undefined;
  if (selected) return extraCard(selected);
  return current ? rentCard(current) : null;
}

/**
 * The tenant page ("tú"). The landlord holds this link too, so it shows only what
 * `tenantPage.get` returns: never the score, phones or the CLABE. `today` is Mexico City's date
 * from the server render. `selectedId` is the extra the tenant chose to pay; null is the rent.
 */
export function TenantView({
  page,
  attempt,
  sending,
  error,
  now,
  today,
  selectedId = null,
  onSelect = () => {},
  onPay,
  onDismiss,
}: {
  page: TenantPage;
  attempt: TenantAttempt | null | undefined;
  sending: PayKind | null;
  error: string | null;
  now: number | null;
  today: string;
  selectedId?: string | null;
  onSelect?: (id: CardCharge["_id"] | null) => void;
} & Actions) {
  const current = page.currentCharge;
  const phase = paymentPhase(attempt, sending, now);
  const shown = shownCharge(page, attempt, selectedId);
  const ended = page.leaseStatus === "ended";
  const extraUnpaid = page.unpaidCount - (current?.payable ? 1 : 0);
  const nextDue = shown?.kind === "rent" ? nextDueDate(page, shown, today) : null;
  const history = page.history.filter((h) => h._id !== shown?._id);
  const rentAside = current?.payable && shown && shown._id !== current._id ? [rentCard(current)] : [];
  const others = [...rentAside, ...page.extras.filter((e) => e._id !== shown?._id).map(extraCard)];
  const rentMonths = page.history.filter((h) => h.kind === "rent").length;

  return (
    <div className="column tenant">
      <header>
        <h1>Hola, {page.tenantFirstName}</h1>
        <p className="lead">
          Tu renta de {page.unitLabel}
          {page.landlordFirstName ? ` con ${page.landlordFirstName}` : ""}.
        </p>
      </header>

      {ended ? (
        <p className="note">
          {page.unpaidCount > 0
            ? "Esta renta terminó. Todavía puedes pagar lo que quedó pendiente de antes de que terminara."
            : "Esta renta terminó. Aquí está tu historial de pagos."}
        </p>
      ) : null}

      {shown ? (
        <ChargeCard
          charge={shown}
          phase={phase}
          error={error}
          now={now}
          today={today}
          nextDue={nextDue}
          onPay={onPay}
          onDismiss={onDismiss}
        />
      ) : (
        <p className="callout">Todavía no hay cobros. El primero vence el día {page.dueDay}.</p>
      )}

      <OtherCharges
        items={others}
        title={rentAside.length > 0 ? "También por pagar" : "Otros cobros"}
        today={today}
        onSelect={(id) => onSelect(id === current?._id ? null : id)}
      />

      {extraUnpaid > 0 ? (
        <p className="pay-help">
          {extraUnpaid === 1
            ? "Tienes otra renta sin pagar. Al pagar esta, aparece aquí."
            : `Tienes otras ${extraUnpaid} rentas sin pagar. Al pagar esta, aparece la siguiente.`}
        </p>
      ) : null}

      <History items={history} truncated={rentMonths >= HISTORY_LIMIT} today={today} />

      <p className="callout">
        <strong>rentacuenta nunca guarda tu dinero.</strong> CoDi deposita el pago directo en la cuenta de tu arrendador.
      </p>
    </div>
  );
}
