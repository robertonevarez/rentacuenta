"use client";

import { useEffect, useRef, useState } from "react";
import { PageLoading } from "../_components/page-loading";
import { mexicoToday } from "@/lib/format";
import { tenantPayErrorMessage } from "@/lib/messages";
import { call } from "@/lib/rpc";
import { isUrlToken } from "@/lib/tokens";
import type { Id, TenantAttempt, TenantPageResult } from "@/lib/types";
import { usePolledQuery } from "@/lib/use-polled-query";
import { useUrlToken } from "@/lib/use-url-token";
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

/** `/t/<token>`: the shell reads the token from the address bar, then follows the page by polling. */
export function TenantShell() {
  const token = useUrlToken("t");
  if (token === undefined) return <PageLoading />;
  if (token === null || !isUrlToken(token)) return <TenantUnavailable />;
  return <TenantPageClient token={token} />;
}

function TenantPageClient({ token }: { token: string }) {
  const { data: page, error: loadError } = usePolledQuery<TenantPageResult>("tenantPage:get", { token });
  // Computed in the browser (the shell renders nothing token-specific on the server).
  const [today] = useState(mexicoToday);
  const [attemptId, setAttemptId] = useState<Id<"payment_attempts"> | null>(null);
  const [dismissed, setDismissed] = useState<Id<"payment_attempts"> | null>(null);
  const [sending, setSending] = useState<PayKind | null>(null);
  const [error, setError] = useState<string | null>(null);
  // The extra the tenant chose to pay from "Otros cobros"; null is the month of rent.
  const [selectedId, setSelectedId] = useState<Id<"charges"> | null>(null);
  const now = useNow();
  // Requests this page left open when switching ways, so switching back resumes them: the backend
  // allows one open request of each kind, and a second push would be refused while one is pending.
  const openByKind = useRef<Partial<Record<PayKind, { id: Id<"payment_attempts">; expiresAt?: number }>>>({});

  // Follow a request that is already open (sent earlier from this page, the app or the landlord),
  // so reopening the page resumes the QR or the countdown.
  const selectedExtra = page?.status === "ok" && selectedId ? page.extras.find((e) => e._id === selectedId) : undefined;
  const target = page?.status === "ok" ? (selectedExtra ?? page.currentCharge) : null;
  const latest = target?.latestAttempt;
  const openLatest =
    latest && (latest.status === "created" || latest.status === "pending") && latest._id !== dismissed ? latest._id : null;
  if (!attemptId && !sending && openLatest) setAttemptId(openLatest);

  const { data: attempt } = usePolledQuery<TenantAttempt | null>(
    "tenantPage:attempt",
    attemptId ? { token, attemptId } : "skip",
  );

  if (!page) {
    return loadError ? <p className="pay-help">No se pudo cargar esta página. Reintentando…</p> : <PageLoading />;
  }
  if (page.status !== "ok") return <TenantUnavailable />;

  async function pay(kind: PayKind) {
    const charge = target;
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
      const result = await call<{ attemptId: Id<"payment_attempts"> }>(kind === "push" ? "tenantPage:pagarPush" : "tenantPage:pagarQr", {
        token,
        chargeId: charge._id,
      });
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

  function select(id: Id<"charges"> | null) {
    if (sending) return;
    // Open requests belong to the charge they were made for; the next charge starts fresh.
    openByKind.current = {};
    setAttemptId(null);
    setError(null);
    setSelectedId(id);
  }

  return (
    <TenantView
      page={page}
      attempt={attemptId ? attempt : null}
      sending={sending}
      error={error}
      now={now}
      today={today}
      selectedId={selectedId}
      onSelect={select}
      onPay={pay}
      onDismiss={dismiss}
    />
  );
}
