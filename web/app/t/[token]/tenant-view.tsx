import { QrCode } from "../../_components/qr-code";
import { UnavailableState } from "../../_components/unavailable";
import { formatCountdown, formatDateTime, formatMoney, formatShortDate } from "@/lib/format";
import { attemptFailureMessage } from "@/lib/messages";
import type { Badge, TenantAttempt, TenantCharge, TenantHistoryItem, TenantPage } from "@/lib/types";

export type PayKind = "push" | "qr";

export type PaymentPhase =
  | { name: "idle" }
  | { name: "preparing"; kind: PayKind }
  | { name: "waiting"; kind: PayKind; qrString?: string; expiresAt?: number }
  | { name: "paid"; paidAt?: number }
  | { name: "expired"; kind: PayKind }
  | { name: "failed"; kind: PayKind; message: string };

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

const BADGE_CLASS: Record<Badge, string> = {
  Pagado: "paid",
  "Pagado · sin CoDi": "neutral",
  Pendiente: "pending",
  Atrasado: "late",
};

export function StatusBadge({ badge }: { badge: Badge }) {
  return <span className={`badge ${BADGE_CLASS[badge]}`}>{badge}</span>;
}

/** One line about a charge's state: "Vence el 5 dic", "Venció el 5 dic", "Pagada el 3 nov", "Pagada sin CoDi". */
function chargeLine(charge: Pick<TenantHistoryItem, "status" | "paidVia" | "paidDate" | "dueDate">): string {
  if (charge.status === "paid") {
    if (charge.paidVia === "declared") return "Pagada sin CoDi";
    return charge.paidDate ? `Pagada el ${formatShortDate(charge.paidDate)}` : "Pagada";
  }
  if (charge.status === "late" || charge.status === "expired") return `Venció el ${formatShortDate(charge.dueDate)}`;
  return `Vence el ${formatShortDate(charge.dueDate)}`;
}

function Countdown({ expiresAt, now }: { expiresAt?: number; now: number | null }) {
  if (expiresAt === undefined || now === null) return null;
  return <p className="countdown">Vence en {formatCountdown(expiresAt - now)}</p>;
}

type Actions = {
  onPay: (kind: PayKind) => void;
  onDismiss: () => void;
};

const OTHER: Record<PayKind, PayKind> = { push: "qr", qr: "push" };
const START_LABEL: Record<PayKind, string> = { push: "Pagar con CoDi en mi celular", qr: "Mostrar código QR" };
const AGAIN_LABEL: Record<PayKind, string> = { push: "Enviar de nuevo", qr: "Mostrar otro código" };

function PaymentPanel({
  phase,
  error,
  now,
  canPay,
  onPay,
  onDismiss,
}: { phase: PaymentPhase; error: string | null; now: number | null; canPay: boolean } & Actions) {
  const errorLine = error ? (
    <p className="error-text" role="alert">
      {error}
    </p>
  ) : null;

  switch (phase.name) {
    case "idle":
      if (!canPay) return errorLine;
      return (
        <div className="pay-panel">
          <div className="actions">
            <button type="button" className="button primary" onClick={() => onPay("push")}>
              {START_LABEL.push}
            </button>
            <button type="button" className="button secondary" onClick={() => onPay("qr")}>
              {START_LABEL.qr}
            </button>
          </div>
          {errorLine}
          <p className="pay-help">
            Te llega una solicitud de CoDi a tu celular y la apruebas en la app de tu banco. Si abriste esta página en otra
            pantalla, muestra el código QR y escanéalo con la app de tu banco.
          </p>
        </div>
      );
    case "preparing":
      return (
        <div className="pay-panel">
          <p className="pay-message">{phase.kind === "push" ? "Enviando la solicitud…" : "Preparando el código…"}</p>
        </div>
      );
    case "waiting":
      return (
        <div className="pay-panel">
          {phase.kind === "qr" && phase.qrString ? <QrCode value={phase.qrString} /> : null}
          <p className="pay-message">
            {phase.kind === "qr" ? "Escanea este código con la app de tu banco." : "Esperando el pago…"}
          </p>
          {phase.kind === "push" ? (
            <p className="pay-help">Abre la app de tu banco en tu celular para aprobar el pago.</p>
          ) : null}
          <Countdown expiresAt={phase.expiresAt} now={now} />
          <p className="pay-help">Puedes cerrar esta página. La renta se marca pagada sola.</p>
        </div>
      );
    case "paid":
      return (
        <div className="pay-panel">
          <p className="pay-done" aria-hidden="true">
            ✓
          </p>
          <p className="pay-message">Pagado</p>
          <p className="pay-help">{phase.paidAt ? `Pagaste · ${formatDateTime(phase.paidAt)}` : "Pagaste"}</p>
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
              <p className="pay-message">La solicitud venció.</p>
              {phase.kind === "push" ? <p className="pay-help">No se aprobó a tiempo.</p> : null}
            </>
          ) : (
            <p className="error-text" role="alert">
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

function ChargeCard({
  charge,
  phase,
  error,
  now,
  onPay,
  onDismiss,
}: { charge: TenantCharge | TenantHistoryItem; phase: PaymentPhase; error: string | null; now: number | null } & Actions) {
  const canPay = "payable" in charge && charge.payable;
  return (
    <section className="pay-card centered" aria-label="Renta por pagar">
      <p className="pay-period">Renta de {charge.periodLabel}</p>
      <p className="pay-amount">{formatMoney(charge.amountCentavos)}</p>
      <p className="pay-status">
        <StatusBadge badge={charge.badge} /> <span>{chargeLine(charge)}</span>
      </p>
      <div aria-live="polite">
        <PaymentPanel phase={phase} error={error} now={now} canPay={canPay} onPay={onPay} onDismiss={onDismiss} />
      </div>
    </section>
  );
}

function History({ items }: { items: TenantHistoryItem[] }) {
  if (items.length === 0) return null;
  return (
    <section className="tenant-section" aria-labelledby="historial">
      <h2 id="historial">Tus pagos</h2>
      <ul className="ledger-rows history">
        {items.map((item) => (
          <li key={item._id}>
            <span className="ledger-who">
              <strong>{item.periodLabel}</strong>
              <span>{chargeLine(item)}</span>
            </span>
            <span className="ledger-what">
              <span className="amount">{formatMoney(item.amountCentavos)}</span>
              <StatusBadge badge={item.badge} />
            </span>
          </li>
        ))}
      </ul>
    </section>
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
 * The tenant page ("tú"). The landlord holds this link too, so it shows only what
 * `tenantPage.get` returns: never the score, phones or the CLABE.
 */
export function TenantView({
  page,
  attempt,
  sending,
  error,
  now,
  onPay,
  onDismiss,
}: {
  page: TenantPage;
  attempt: TenantAttempt | null | undefined;
  sending: PayKind | null;
  error: string | null;
  now: number | null;
} & Actions) {
  const current = page.currentCharge;
  const phase = paymentPhase(attempt, sending, now);
  // A request that just got paid keeps its own month on the card even after the current charge moves on.
  const shown = (attempt && page.history.find((h) => h._id === attempt.chargeId && h._id !== current?._id)) || current;
  const ended = page.leaseStatus === "ended";
  const extraUnpaid = page.unpaidCount - (current?.payable ? 1 : 0);

  return (
    <div className="column tenant">
      <header className="centered">
        <h1>Hola, {page.tenantFirstName}</h1>
        <p className="lead">
          Tu renta de {page.unitLabel}
          {page.landlordFirstName ? ` con ${page.landlordFirstName}` : ""}.
        </p>
      </header>

      {ended ? (
        <p className="note centered">
          {page.unpaidCount > 0
            ? "Esta renta terminó. Todavía puedes pagar lo que quedó pendiente de antes de que terminara."
            : "Esta renta terminó. Aquí está tu historial de pagos."}
        </p>
      ) : null}

      {shown ? (
        <ChargeCard charge={shown} phase={phase} error={error} now={now} onPay={onPay} onDismiss={onDismiss} />
      ) : (
        <p className="callout centered">Todavía no hay cobros. El primero vence el día {page.dueDay}.</p>
      )}

      {extraUnpaid > 0 ? (
        <p className="pay-help centered">
          {extraUnpaid === 1
            ? "Tienes otra renta sin pagar. Al pagar esta, aparece aquí."
            : `Tienes otras ${extraUnpaid} rentas sin pagar. Empieza por la más antigua; al pagarla, aparece la siguiente.`}
        </p>
      ) : null}

      <History items={page.history} />

      <p className="callout centered">
        <strong>rentacuenta nunca guarda tu dinero.</strong> CoDi deposita el pago directo en la cuenta de tu arrendador.
      </p>
    </div>
  );
}
