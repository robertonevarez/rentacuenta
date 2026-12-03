"use client";

import { useEffect, useRef, useState } from "react";
import { PrintButton } from "../_components/print-button";
import { QrCode } from "../_components/qr-code";
import type { PaymentAttempt, Receipt } from "@/lib/app-types";
import { formatCountdown, formatDateTime, formatLongDate, formatMoney } from "@/lib/format";
import { appErrorMessage, attemptFailureMessage } from "@/lib/messages";
import { useApp, useQuery } from "./app-context";
import { LoadError, Loading, Screen, useAction } from "./ui";

function useNow(): number | null {
  const [now, setNow] = useState<number | null>(null);
  useEffect(() => {
    const tick = () => setNow(Date.now());
    const first = setTimeout(tick, 0);
    const id = setInterval(tick, 1000);
    return () => {
      clearTimeout(first);
      clearInterval(id);
    };
  }, []);
  return now;
}

/**
 * The payment moment, as the iOS payment sheet: it asks the backend for a CoDi request (the landlord's
 * "Cobrar ahora" as a push or a QR, the tenant's "Pagar" as a push to their own celular), then follows
 * the attempt until the bank confirms it, it expires or it fails.
 */
export function PayScreen({ by, chargeId, payKind, title }: { by: "landlord" | "tenant"; chargeId: string; payKind: "push" | "qr"; title: string }) {
  const { api, me, push, pop } = useApp();
  const [attemptId, setAttemptId] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [nonce, setNonce] = useState(0);
  const startedFor = useRef<number | null>(null);
  const now = useNow();
  const simulate = useAction();

  useEffect(() => {
    if (startedFor.current === nonce) return;
    startedFor.current = nonce;
    api<{ attemptId: string }>(by === "landlord" ? "payments:cobrarAhora" : "payments:pagarPush", by === "landlord" ? { chargeId, kind: payKind } : { chargeId }).then(
      (r) => setAttemptId(r.attemptId),
      (e) => setError(appErrorMessage(e)),
    );
  }, [api, by, chargeId, payKind, nonce]);

  const { data: attempt } = useQuery<PaymentAttempt>("attempts:get", attemptId ? { attemptId } : "skip");

  function retry() {
    setAttemptId(null);
    setError(null);
    setNonce((n) => n + 1);
  }

  const paid = attempt && (attempt.status === "paid" || attempt.chargeStatus === "paid");
  const timedOut = attempt?.expiresAt !== undefined && now !== null && now >= attempt.expiresAt;
  const expired = attempt && (attempt.status === "expired" || (timedOut && !paid));
  const failed = attempt?.status === "failed";
  const amount = attempt ? formatMoney(attempt.amountCentavos) : null;

  return (
    <Screen title={by === "landlord" ? "Cobrar ahora" : "Pagar renta"} back={!paid}>
      <p className="pay-period">{attempt ? `${attempt.tenantName} · ${attempt.unitLabel}` : title}</p>
      {amount ? <p className="pay-amount">{amount}</p> : null}

      <div className="pay-panel app-pay">
        {error ? (
          <>
            <p className="error-text" role="alert">{error}</p>
            <div className="actions">
              <button type="button" className="button primary" onClick={retry}>Intentar de nuevo</button>
              <button type="button" className="button secondary" onClick={pop}>Cerrar</button>
            </div>
          </>
        ) : !attempt ? (
          <p className="pay-message" aria-busy="true">Preparando…</p>
        ) : paid ? (
          <>
            <p className="pay-done" aria-hidden="true">✓</p>
            <p className="pay-message" role="status">Pagado</p>
            <p className="pay-help">{attempt.paidAt ? formatDateTime(attempt.paidAt) : "Confirmado por el banco"}</p>
            <div className="actions">
              <button type="button" className="button primary" onClick={() => { pop(); push({ kind: "receipt", chargeId }); }}>
                Ver recibo
              </button>
              <button type="button" className="button secondary" onClick={pop}>Listo</button>
            </div>
          </>
        ) : failed ? (
          <>
            <p className="pay-message" role="alert">No se pudo enviar</p>
            <p className="pay-help">{attemptFailureMessage(attempt.failureCode)}</p>
            <div className="actions">
              <button type="button" className="button primary" onClick={retry}>Intentar de nuevo</button>
              <button type="button" className="button secondary" onClick={pop}>Cerrar</button>
            </div>
          </>
        ) : expired ? (
          <>
            <p className="pay-message">{attempt.kind === "qr" ? "El código venció" : "La solicitud venció"}</p>
            <div className="actions">
              <button type="button" className="button primary" onClick={retry}>
                {attempt.kind === "qr" ? "Mostrar otro código" : "Enviar de nuevo"}
              </button>
              <button type="button" className="button secondary" onClick={pop}>Cerrar</button>
            </div>
          </>
        ) : (
          <>
            {attempt.kind === "qr" && attempt.qrString ? (
              <>
                <p className="pay-message" role="status">Escanéalo con la app de tu banco</p>
                <QrCode value={attempt.qrString} />
              </>
            ) : attempt.status === "created" ? (
              <p className="pay-message" aria-busy="true">Preparando…</p>
            ) : (
              <>
                <p className="pay-message" role="status">{by === "landlord" ? `Solicitud enviada a ${attempt.tenantName}` : "Revisa tu celular"}</p>
                <p className="pay-help">{by === "landlord" ? "Se aprueba en la app de su banco." : "Aprueba la solicitud de CoDi en la app de tu banco."}</p>
              </>
            )}
            {attempt.expiresAt !== undefined && now !== null ? (
              <p className="countdown">{attempt.kind === "qr" ? "El código vence en" : "La solicitud vence en"} {formatCountdown(attempt.expiresAt - now)}</p>
            ) : null}
            <div className="actions">
              {me?.fakePey ? (
                <button type="button" className="button primary" disabled={simulate.working} onClick={() => simulate.run(() => api("devtools:simulatePayment", { attemptId: attempt._id }))}>
                  Simular pago
                </button>
              ) : null}
              <button type="button" className="button secondary" onClick={pop}>Cerrar</button>
            </div>
            {simulate.error ? <p className="error-text" role="alert">{simulate.error}</p> : null}
          </>
        )}
      </div>
    </Screen>
  );
}

/** The receipt of a paid charge: what was paid, when, how, and the bank's tracking key. Printable as a PDF. */
export function ReceiptScreen({ chargeId }: { chargeId: string }) {
  const { data: receipt, error } = useQuery<Receipt>("receipts:get", { chargeId });
  if (!receipt) {
    return (
      <Screen title="Recibo" back>
        {error ? <LoadError error={error} /> : <Loading />}
      </Screen>
    );
  }
  const month = receipt.periodLabel.charAt(0).toUpperCase() + receipt.periodLabel.slice(1);
  const lines: [string, string][] = [
    ["Folio", receipt.folio],
    ["Arrendador", receipt.landlordName],
    ["Inquilino", receipt.tenantName],
    ["Propiedad", receipt.unitLabel],
    ["Monto", formatMoney(receipt.amountCentavos)],
    ["Vencía el", formatLongDate(receipt.dueDate)],
    ["Pagado el", receipt.paidAt ? formatDateTime(receipt.paidAt) : formatLongDate(receipt.paidDate)],
    ["Método", receipt.paidVia === "declared" ? "Pagado sin CoDi" : "Pagado con CoDi"],
  ];
  if (receipt.trackingKey) lines.push(["Clave de rastreo", receipt.trackingKey]);
  if (receipt.codiFolio) lines.push(["Folio CoDi", receipt.codiFolio]);
  return (
    <Screen title={receipt.kind === "extra" ? "Recibo de pago" : "Recibo de renta"} lead={`${receipt.unitLabel} · ${receipt.kind === "extra" ? (receipt.concept ?? "Otro cobro") : month}`} back>
      <ul className="ledger-rows">
        {lines.map(([label, value]) => (
          <li key={label}>
            <div className="ledger-head">
              <span className="note">{label}</span>
              <span className="amount app-wrap">{value}</span>
            </div>
          </li>
        ))}
      </ul>
      <div className="actions app-actions-start">
        <PrintButton />
      </div>
    </Screen>
  );
}
