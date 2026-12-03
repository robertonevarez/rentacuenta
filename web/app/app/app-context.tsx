"use client";

import { createContext, useContext } from "react";
import { RpcError, call } from "@/lib/rpc";
import { monthName } from "@/lib/format";
import type { AttemptSummary, LeaseCharge, MeInfo } from "@/lib/app-types";
import { usePolledQuery } from "@/lib/use-polled-query";
import type { Mode } from "@/lib/app-session";

/** Where a screen leads. The shell keeps a stack of these over the four tabs. */
export type Route =
  | { kind: "charge"; chargeId: string }
  | { kind: "pay"; chargeKind: LeaseCharge["kind"]; latestAttempt: AttemptSummary | null; by: "landlord" | "tenant"; chargeId: string; title: string; amountCentavos: number; who: string }
  | { kind: "receipt"; chargeId: string }
  | { kind: "rental"; leaseId: string; paying: boolean }
  | { kind: "newUnit" }
  | { kind: "newTenant" }
  | { kind: "newLease"; unitId?: string }
  | { kind: "newBank" }
  | { kind: "editLease"; leaseId: string }
  | { kind: "editTenant"; tenantId: string }
  | { kind: "endLease"; leaseId: string }
  | { kind: "extra"; leaseId: string }
  | { kind: "declare"; chargeId: string }
  | { kind: "inviteLandlord" }
  | { kind: "sentInvites" }
  | { kind: "received"; inviteId: string }
  | { kind: "month"; period: string }
  | { kind: "calc" }
  | { kind: "share" }
  | { kind: "newShare" }
  | { kind: "report"; sample?: boolean };

export function paymentRoute(charge: LeaseCharge, unitLabel: string, personName: string, by: "tenant" | "landlord"): Route {
  const concept = charge.kind === "extra" ? (charge.label ?? "Otro cobro") : `Renta de ${monthName(charge.period)}`;
  return { kind: "pay", chargeKind: charge.kind, latestAttempt: charge.latestAttempt, by, chargeId: charge._id, title: `${concept} · ${unitLabel}`, amountCentavos: charge.amountCentavos, who: `${by === "tenant" ? "Para" : "De"} ${personName}` };
}

export type Tab = "inicio" | "rentas" | "puntaje" | "cuenta";

export type AppCtx = {
  mode: Mode;
  token: string;
  me: MeInfo | undefined;
  /** The backend's Mexico City date (the demo can move it). */
  today: string;
  /** One call as the signed-in person. */
  api: <T = unknown>(path: string, args?: Record<string, unknown>) => Promise<T>;
  base: string;
  signOut: () => void;
  push: (route: Route) => void;
  /** Back one screen. */
  pop: () => void;
  /** Back to the tab's first screen. */
  home: () => void;
  tab: Tab;
  setTab: (tab: Tab) => void;
};

export const AppContext = createContext<AppCtx | null>(null);

export function useApp(): AppCtx {
  const ctx = useContext(AppContext);
  if (!ctx) throw new Error("useApp outside AppContext");
  return ctx;
}

/** A polled query as the signed-in person; "skip" makes no call. */
export function useQuery<T>(path: string, args: Record<string, unknown> | "skip" = {}): { data: T | undefined; error: RpcError | null } {
  const { token, base } = useApp();
  return usePolledQuery<T>(path, args === "skip" ? "skip" : { sessionToken: token, ...args }, base);
}

export { call };
