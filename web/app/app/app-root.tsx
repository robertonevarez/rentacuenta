"use client";

import { useCallback, useEffect, useState } from "react";
import { PageLoading } from "../_components/page-loading";
import { type Mode, baseFor, loadMode, loadToken, saveMode, saveToken } from "@/lib/app-session";
import { call } from "@/lib/rpc";
import { Auth } from "./auth";
import { Shell } from "./shell";
import { BarHostContext } from "./ui";

/** `/app`: the signed-in app. Reads the saved mode and session in the browser, then shows sign-in or the app. */
export function AppRoot() {
  const [state, setState] = useState<{ mode: Mode; token: string | null } | null>(null);
  const [barHost, setBarHost] = useState<HTMLDivElement | null>(null);

  useEffect(() => {
    const first = setTimeout(() => {
      const mode = loadMode();
      setState({ mode, token: loadToken(mode) });
    }, 0);
    return () => clearTimeout(first);
  }, []);

  const signedIn = useCallback((mode: Mode, token: string) => {
    saveMode(mode);
    saveToken(mode, token);
    setState({ mode, token });
  }, []);

  const signOut = useCallback(() => {
    setState((current) => {
      if (!current) return current;
      const { mode, token } = current;
      saveToken(mode, null);
      // Signing out of the demo goes back to the production sign-in, like iOS.
      if (mode === "demo") saveMode("prod");
      if (token) void call("auth:logOut", { sessionToken: token }, { base: baseFor(mode) }).catch(() => {});
      return { mode: mode === "demo" ? "prod" : mode, token: null };
    });
  }, []);

  const chooseMode = useCallback((mode: Mode) => {
    saveMode(mode);
    setState({ mode, token: loadToken(mode) });
  }, []);

  if (!state) return <PageLoading />;
  return (
    <div className="ios">
      <BarHostContext.Provider value={barHost}>
        {state.token ? (
          <Shell key={`${state.mode}:${state.token}`} mode={state.mode} token={state.token} onSignOut={signOut} />
        ) : (
          <Auth mode={state.mode} onSignedIn={signedIn} onMode={chooseMode} />
        )}
      </BarHostContext.Provider>
      {/* Pinned actions render here, outside the scrolling page. */}
      <div ref={setBarHost} className="bar-host" />
    </div>
  );
}
