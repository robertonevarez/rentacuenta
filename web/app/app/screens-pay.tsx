"use client";

import { useEffect, useState } from "react";
import { PrintButton } from "../_components/print-button";
import { QrCode } from "../_components/qr-code";
import { isOpenAttempt } from "@/lib/app-ledger";
import type { AttemptSummary, LeaseCharge, PaymentAttempt, Receipt } from "@/lib/app-types";
import { formatCountdown, formatDateTime, formatLongDate, formatMoney } from "@/lib/format";
import { appErrorMessage, attemptFailureMessage } from "@/lib/messages";
import { useApp, useQuery } from "./app-context";
import { SketchIcon } from "../_components/sketch-icon";
import { BottomBar, ChoiceRow, LoadError, Loading, Primary, Rows, Screen, Secondary, SectionTitle, Sheet, ValueRow, useAction } from "./ui";

export function useNow(): number | null {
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
 * The payment moment, as the iOS payment sheet ("Cobrar ahora" for the landlord, "Pagar renta" for the
 * tenant). The header stays the same in every phase: month and property, the amount and the other
 * person. The landlord chooses a push or a QR first; the tenant has one way, a push to their own
 * celular. Then it follows the attempt until the bank confirms it, it expires or it fails.
 */
export function PayScreen({ latestAttempt, chargeKind, by, chargeId, title, amountCentavos, who }: { latestAttempt: AttemptSummary | null; chargeKind: LeaseCharge["kind"]; by: "landlord" | "tenant"; chargeId: string; title: string; amountCentavos: number; who: string }) {
  const { api, me, push, pop } = useApp();
  const [attemptId, setAttemptId] = useState<string | null>(() =>
    isOpenAttempt(latestAttempt, Date.now()) && (by === "landlord" || latestAttempt.kind === "push")
      ? latestAttempt._id
      : null,
  );
  const [sending, setSending] = useState<"push" | "qr" | null>(null);
  const [error, setError] = useState<string | null>(null);
  const now = useNow();
  const simulate = useAction();
  const other = who.replace(/^(De|Para) /, "");
  const firstName = other.split(" ")[0];

  function start(kind: "push" | "qr") {
    setError(null);
    setSending(kind);
    api<{ attemptId: string }>(by === "landlord" ? "payments:cobrarAhora" : "payments:pagarPush", by === "landlord" ? { chargeId, kind } : { chargeId }).then(
      (r) => setAttemptId(r.attemptId),
      (e) => {
        setError(appErrorMessage(e));
        setSending(null);
      },
    );
  }

  const { data: attempt, error: attemptError } = useQuery<PaymentAttempt>("attempts:get", attemptId ? { attemptId } : "skip");
  const paid = attempt && (attempt.status === "paid" || attempt.chargeStatus === "paid");
  const timedOut = attempt?.expiresAt !== undefined && now !== null && now >= attempt.expiresAt;
  const expired = attempt && !paid && (attempt.status === "expired" || timedOut);
  const failed = attempt?.status === "failed";
  const kind = attempt?.kind ?? sending ?? latestAttempt?.kind;

  function again(next: "push" | "qr") {
    setAttemptId(null);
    start(next);
  }

  return (
    <Sheet title={by === "landlord" ? "Cobrar ahora" : chargeKind === "extra" ? "Pagar cobro" : "Pagar renta"} onClose={pop}>
      <div className="app-pay-head">
        <p className="pay-period">{title}</p>
        <p className="pay-amount">{formatMoney(attempt?.amountCentavos ?? amountCentavos)}</p>
        <p>{who}</p>
      </div>

      <div className="pay-panel app-pay">
        {paid ? (
          <>
            <p className="pay-done" aria-hidden="true">✓</p>
            <div className="pay-group">
              <p className="pay-message pay-title" role="status">Pagado</p>
              <p className="pay-help">{by === "landlord" ? `${firstName} pagó` : "Pagaste"}{attempt.paidAt ? ` · ${formatDateTime(attempt.paidAt)}` : ""}</p>
            </div>
            <BottomBar>
              <Primary onClick={pop}>Listo</Primary>
              <Secondary onClick={() => { pop(); push({ kind: "receipt", chargeId }); }}>Ver recibo</Secondary>
            </BottomBar>
          </>
        ) : failed ? (
          <>
            <p className="error-text" role="alert">{attemptFailureMessage(attempt.failureCode)}</p>
            <BottomBar>
              <Primary onClick={() => again(attempt.kind)}>Intentar de nuevo</Primary>
              {by === "landlord" ? <Secondary onClick={() => again(attempt.kind === "qr" ? "push" : "qr")}>{attempt.kind === "qr" ? "Enviar a su celular" : "Mostrar código QR"}</Secondary> : null}
            </BottomBar>
          </>
        ) : expired ? (
          <>
            <div className="pay-group">
              <p className="pay-message">{attempt.kind === "qr" ? "El código venció." : "La solicitud venció."}</p>
              {attempt.kind === "push" ? <p className="pay-help">{by === "landlord" ? `${firstName} no la aprobó a tiempo.` : "No la aprobaste a tiempo."}</p> : null}
            </div>
            <BottomBar>
              <Primary onClick={() => again(attempt.kind)}>{attempt.kind === "qr" ? "Mostrar otro código" : "Enviar de nuevo"}</Primary>
              {by === "landlord" ? <Secondary onClick={() => again(attempt.kind === "qr" ? "push" : "qr")}>{attempt.kind === "qr" ? "Enviar a su celular" : "Mostrar código QR"}</Secondary> : null}
            </BottomBar>
          </>
        ) : attempt && attempt.status !== "created" ? (
          <>
            {attempt.kind === "qr" && attempt.qrString ? (
              <>
                <QrCode value={attempt.qrString} />
                <div className="pay-group">
                  <p className="pay-message" role="status">Muéstrale este código.</p>
                  <p className="pay-help">Lo escanea con la app de su banco.</p>
                </div>
              </>
            ) : (
              <>
                <p className="pay-mark" aria-hidden="true">
                  <SketchIcon name="smartphone" />
                </p>
                <div className="pay-group">
                  <p className="pay-message" role="status">Esperando el pago…</p>
                  <p className="pay-help">{by === "landlord" ? `Pídele a ${firstName} que la apruebe en la app de su banco.` : "Abre la app de tu banco para aprobar el pago."}</p>
                </div>
              </>
            )}
            <div className="pay-group">
              {attempt.expiresAt !== undefined && now !== null ? <p className="countdown">Vence en {formatCountdown(attempt.expiresAt - now)}</p> : null}
              <p className="pay-help">Puedes cerrar. El pago se actualiza cuando el banco lo confirma.</p>
            </div>
            {me?.fakePey ? (
              <button type="button" className="app-text-button" disabled={simulate.working} onClick={() => simulate.run(() => api("devtools:simulatePayment", { attemptId: attempt._id }))}>
                Simular pago (prueba)
              </button>
            ) : null}
            {simulate.error ? <p className="error-text" role="alert">{simulate.error}</p> : null}
          </>
        ) : sending || attemptId ? (
          <p className="pay-message" aria-busy={!attemptError}>
            {attemptError ? "Esperando reconexión…" : sending ? (kind === "qr" ? "Preparando el código…" : "Enviando la solicitud…") : "Consultando la solicitud…"}
          </p>
        ) : by === "landlord" ? (
          <div className="app-choices">
            <SectionTitle>¿Cómo quieres cobrar?</SectionTitle>
            <Rows>
              <ChoiceRow icon="smartphone" title="Enviar a su celular" detail="Le llega una solicitud de CoDi®." onClick={() => start("push")} />
              <ChoiceRow icon="qr-code" title="Mostrar código QR" detail="Lo escanea aquí con la app de su banco." onClick={() => start("qr")} />
            </Rows>
          </div>
        ) : (
          <>
            <p className="pay-help">Te llega una solicitud de CoDi® a tu celular y la apruebas en la app de tu banco.</p>
            <BottomBar>
              <Primary onClick={() => start("push")}>Enviar a mi celular</Primary>
            </BottomBar>
          </>
        )}
        {error ? <p className="error-text" role="alert">{error}</p> : null}
        {attemptError ? <LoadError error={attemptError} /> : null}
      </div>
    </Sheet>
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
    ["Pagó", receipt.tenantName],
    ["Recibió", receipt.landlordName],
    ["Propiedad", receipt.unitLabel],
    receipt.kind === "extra" ? ["Concepto", receipt.concept ?? "Otro cobro"] : ["Mes", month],
    ["Monto", formatMoney(receipt.amountCentavos)],
    ["Fecha de pago", formatLongDate(receipt.paidDate)],
    ["Forma de pago", receipt.paidVia === "declared" ? "Pagado sin CoDi®" : "Pagado con CoDi®"],
  ];
  if (receipt.trackingKey) lines.push(["Clave de rastreo", receipt.trackingKey]);
  if (receipt.codiFolio) lines.push(["Folio CoDi®", receipt.codiFolio]);
  return (
    <Screen title={receipt.kind === "extra" ? "Recibo de pago" : "Recibo de renta"} lead={`${receipt.unitLabel} · ${receipt.kind === "extra" ? (receipt.concept ?? "Otro cobro") : month}`} back>
      <Rows>
        {lines.map(([label, value]) => (
          <ValueRow key={label} label={label} value={value} />
        ))}
      </Rows>
      <BottomBar>
        <PrintButton />
      </BottomBar>
    </Screen>
  );
}
