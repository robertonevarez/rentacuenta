"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { SketchIcon } from "../_components/sketch-icon";
import type { MeInfo } from "@/lib/app-types";
import { baseFor, type Mode } from "@/lib/app-session";
import { mexicoToday } from "@/lib/format";
import { RpcError, call } from "@/lib/rpc";
import { usePolledQuery } from "@/lib/use-polled-query";
import { AppContext, type AppCtx, type Route, type Tab } from "./app-context";
import { ChargeScreen, DeclareScreen, ExtraScreen, MonthScreen } from "./screens-charges";
import { Inicio } from "./inicio";
import { PayScreen, ReceiptScreen } from "./screens-pay";
import { Cuenta, NewBankScreen, SentInvitesScreen } from "./cuenta";
import { CalcScreen, NewShareScreen, Puntaje, ReportScreen, ShareScreen } from "./puntaje";
import { EditLeaseScreen, EditTenantScreen, EndLeaseScreen, InviteLandlordScreen, NewLeaseScreen, NewTenantScreen, NewUnitScreen, ReceivedInviteScreen, RentalScreen, Rentas } from "./rentas";
import { LoadError, Loading } from "./ui";

const TABS: { id: Tab; label: string; icon: "house" | "building-2" | "chart-line" | "circle-user" }[] = [
  { id: "inicio", label: "Inicio", icon: "house" },
  { id: "rentas", label: "Rentas", icon: "building-2" },
  { id: "puntaje", label: "Puntaje", icon: "chart-line" },
  { id: "cuenta", label: "Cuenta", icon: "circle-user" },
];

/** The routes iOS presents as sheets: they cover the tab bar and close with an X. */
const SHEETS: Route["kind"][] = ["pay", "newUnit", "newTenant", "newLease", "newBank", "editLease", "editTenant", "endLease", "extra", "declare", "inviteLandlord", "received", "newShare"];

/** The signed-in app: four tabs for everyone (what each shows follows what the person collects or pays), and a stack of detail screens over them. */
export function Shell({ mode, token, onSignOut }: { mode: Mode; token: string; onSignOut: () => void }) {
  const base = baseFor(mode);
  const [tab, setTabState] = useState<Tab>("inicio");
  const [stack, setStack] = useState<Route[]>([]);
  const page = useRef<HTMLElement>(null);
  const { data: me, error: meError } = usePolledQuery<MeInfo>("auth:me", { sessionToken: token }, base);

  // A dead session (NO_AUTORIZADO) goes back to sign-in.
  useEffect(() => {
    if (meError?.code === "NO_AUTORIZADO") onSignOut();
  }, [meError, onSignOut]);

  // The session lasts a month from the last use: renew on opening.
  useEffect(() => {
    void call("auth:renewSession", { sessionToken: token }, { base }).catch(() => {});
  }, [token, base]);

  const api = useCallback(
    async <T,>(path: string, args: Record<string, unknown> = {}) => {
      try {
        return await call<T>(path, { sessionToken: token, ...args }, { base });
      } catch (e) {
        if (e instanceof RpcError && e.code === "NO_AUTORIZADO") onSignOut();
        throw e;
      }
    },
    [token, base, onSignOut],
  );

  const push = useCallback((route: Route) => setStack((s) => [...s, route]), []);
  const pop = useCallback(() => setStack((s) => s.slice(0, -1)), []);
  const home = useCallback(() => setStack([]), []);
  const setTab = useCallback((next: Tab) => {
    setTabState(next);
    setStack([]);
  }, []);

  // The page is its own scroller: each tab and each screen starts at the top.
  useEffect(() => {
    const main = page.current;
    if (!main) return;
    main.scrollTo?.({ top: 0 });
    if (!main.contains(document.activeElement)) main.focus({ preventScroll: true });
  }, [tab, stack.length]);

  const ctx: AppCtx = useMemo(
    () => ({ mode, token, me, today: me?.today ?? mexicoToday(), base, api, signOut: onSignOut, push, pop, home, tab, setTab }),
    [mode, token, me, base, api, onSignOut, push, pop, home, tab, setTab],
  );

  const route = stack[stack.length - 1];
  const sheet = !!route && SHEETS.includes(route.kind);
  return (
    <AppContext.Provider value={ctx}>
      <main ref={page} tabIndex={-1} className="ios-page">
        {!me ? (meError ? <LoadError error={meError} /> : <Loading />) : null}
        {me ? (route ? <RouteView key={stack.length} route={route} /> : <TabView tab={tab} />) : null}
      </main>
      {sheet || !me ? null : (
        <nav className="app-tabs" aria-label="Secciones de la app">
          <ul>
            {TABS.map((t) => (
              <li key={t.id}>
                <button type="button" className="app-tab" aria-current={tab === t.id ? "page" : undefined} onClick={() => setTab(t.id)}>
                  <SketchIcon name={t.icon} />
                  <span>{t.label}</span>
                  {t.id === "inicio" && me.pendingInvites.length > 0 ? <span className="app-tab-count">{me.pendingInvites.length}</span> : null}
                </button>
              </li>
            ))}
          </ul>
        </nav>
      )}
    </AppContext.Provider>
  );
}

function TabView({ tab }: { tab: Tab }) {
  switch (tab) {
    case "inicio":
      return <Inicio />;
    case "rentas":
      return <Rentas />;
    case "puntaje":
      return <Puntaje />;
    case "cuenta":
      return <Cuenta />;
  }
}

function RouteView({ route }: { route: Route }) {
  switch (route.kind) {
    case "charge":
      return <ChargeScreen chargeId={route.chargeId} />;
    case "pay":
      return <PayScreen latestAttempt={route.latestAttempt} chargeKind={route.chargeKind} by={route.by} chargeId={route.chargeId} title={route.title} amountCentavos={route.amountCentavos} who={route.who} />;
    case "receipt":
      return <ReceiptScreen chargeId={route.chargeId} />;
    case "rental":
      return <RentalScreen leaseId={route.leaseId} paying={route.paying} />;
    case "newUnit":
      return <NewUnitScreen />;
    case "newTenant":
      return <NewTenantScreen />;
    case "newLease":
      return <NewLeaseScreen unitId={route.unitId} />;
    case "newBank":
      return <NewBankScreen />;
    case "editLease":
      return <EditLeaseScreen leaseId={route.leaseId} />;
    case "editTenant":
      return <EditTenantScreen tenantId={route.tenantId} />;
    case "endLease":
      return <EndLeaseScreen leaseId={route.leaseId} />;
    case "extra":
      return <ExtraScreen leaseId={route.leaseId} />;
    case "declare":
      return <DeclareScreen chargeId={route.chargeId} />;
    case "inviteLandlord":
      return <InviteLandlordScreen />;
    case "sentInvites":
      return <SentInvitesScreen />;
    case "received":
      return <ReceivedInviteScreen inviteId={route.inviteId} />;
    case "calc":
      return <CalcScreen />;
    case "month":
      return <MonthScreen period={route.period} />;
    case "share":
      return <ShareScreen />;
    case "newShare":
      return <NewShareScreen />;
    case "report":
      return <ReportScreen sample={route.sample} />;
  }
}
