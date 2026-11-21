"use client";

import { type Preloaded, useMutation, usePreloadedQuery, useQuery } from "convex/react";
import { useEffect, useRef, useState } from "react";
import type { Id } from "../../../../convex/_generated/dataModel";
import { api } from "@/lib/convex";
import { tenantPayErrorMessage } from "@/lib/messages";
import { type PayKind, TenantUnavailable, TenantView } from "./tenant-view";

/** The current time, ticking every second once mounted; null during the server render. */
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

export function TenantPageClient({
  preloaded,
  token,
  today,
}: {
  preloaded: Preloaded<typeof api.tenantPage.get>;
  token: string;
  today: string;
}) {
  const page = usePreloadedQuery(preloaded);
  const pagarPush = useMutation(api.tenantPage.pagarPush);
  const pagarQr = useMutation(api.tenantPage.pagarQr);
  const [attemptId, setAttemptId] = useState<Id<"payment_attempts"> | null>(null);
  const [dismissed, setDismissed] = useState<Id<"payment_attempts"> | null>(null);
  const [sending, setSending] = useState<PayKind | null>(null);
  const [error, setError] = useState<string | null>(null);
  const now = useNow();
  // Requests this page left open when switching ways, so switching back resumes them: the backend
  // allows one open request of each kind, and a second push would be refused while one is pending.
  const openByKind = useRef<Partial<Record<PayKind, { id: Id<"payment_attempts">; expiresAt?: number }>>>({});

  // Follow a request that is already open (sent earlier from this page, the app or the landlord),
  // so reopening the page resumes the QR or the countdown.
  const latest = page.status === "ok" ? page.currentCharge?.latestAttempt : null;
  const openLatest =
    latest && (latest.status === "created" || latest.status === "pending") && latest._id !== dismissed ? latest._id : null;
  if (!attemptId && !sending && openLatest) setAttemptId(openLatest);

  const attempt = useQuery(api.tenantPage.attempt, attemptId ? { token, attemptId } : "skip");

  if (page.status !== "ok") return <TenantUnavailable />;

  async function pay(kind: PayKind) {
    const charge = page.status === "ok" ? page.currentCharge : null;
    if (!charge || sending) return;
    const previous = attemptId;
    if (attempt && attempt._id === previous && attempt.status === "pending" && attempt.chargeStatus !== "paid") {
      openByKind.current[attempt.kind] = { id: attempt._id, expiresAt: attempt.expiresAt };
    }
    const resumable = openByKind.current[kind];
    delete openByKind.current[kind];
    if (resumable && resumable.id !== previous && resumable.expiresAt !== undefined && resumable.expiresAt > Date.now() + 1000) {
      setDismissed(previous);
      setError(null);
      setAttemptId(resumable.id);
      return;
    }
    if (previous) setDismissed(previous);
    setAttemptId(null);
    setError(null);
    setSending(kind);
    try {
      const result = await (kind === "push" ? pagarPush : pagarQr)({ token, chargeId: charge._id });
      setAttemptId(result.attemptId);
    } catch (e) {
      setError(tenantPayErrorMessage(e));
      // A refused switch (for example a second push while one is open) keeps the request that
      // was on screen, with the error under it, instead of dropping back to the start.
      if (previous) {
        setDismissed(null);
        setAttemptId(previous);
      }
    } finally {
      setSending(null);
    }
  }

  function dismiss() {
    if (attemptId) setDismissed(attemptId);
    setAttemptId(null);
    setError(null);
  }

  return (
    <TenantView
      page={page}
      attempt={attemptId ? attempt : null}
      sending={sending}
      error={error}
      now={now}
      today={today}
      onPay={pay}
      onDismiss={dismiss}
    />
  );
}
