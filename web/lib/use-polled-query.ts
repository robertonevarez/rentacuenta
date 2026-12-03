"use client";

import { useEffect, useState } from "react";
import { RpcError, call } from "./rpc";

export const FAST_POLL_MS = 2000;
export const SLOW_POLL_MS = 10_000;
export const BACK_OFF_AFTER_MS = 5 * 60_000;

/** 2 s while the value keeps changing; 10 s once it has not changed for 5 minutes. */
export function pollDelay(unchangedForMs: number): number {
  return unchangedForMs >= BACK_OFF_AFTER_MS ? SLOW_POLL_MS : FAST_POLL_MS;
}

type State<T> = { key: string; data: T | undefined; error: RpcError | null };

/**
 * A query that follows the backend by polling (there is no reactivity): every 2 s while the tab is
 * visible, every 10 s after 5 minutes without change, immediately when the tab becomes visible, and
 * not at all after NO_AUTORIZADO. `"skip"` makes no call. `data` is undefined until the first
 * answer; a failed poll keeps the last data and sets `error`, and the next poll retries.
 */
export function usePolledQuery<T>(path: string, args: Record<string, unknown> | "skip", base?: string) {
  const key = args === "skip" ? "skip" : `${path}\u0000${JSON.stringify(args)}`;
  const [state, setState] = useState<State<T>>({ key, data: undefined, error: null });

  useEffect(() => {
    if (key === "skip") return;
    const callArgs = JSON.parse(key.slice(path.length + 1)) as Record<string, unknown>;
    const controller = new AbortController();
    let timer: ReturnType<typeof setTimeout> | undefined;
    let stopped = false;
    let lastJson: string | undefined;
    let lastChange = Date.now();
    let inFlight = false;

    const schedule = () => {
      if (stopped) return;
      clearTimeout(timer);
      timer = setTimeout(poll, pollDelay(Date.now() - lastChange));
    };

    async function poll() {
      if (stopped || inFlight) return;
      if (document.visibilityState === "hidden") return; // resumed by visibilitychange
      inFlight = true;
      try {
        const value = await call<T>(path, callArgs, { signal: controller.signal, base });
        const json = JSON.stringify(value) ?? "null";
        if (json !== lastJson) {
          lastJson = json;
          lastChange = Date.now();
          setState({ key, data: value, error: null });
        } else {
          setState((s) => (s.key === key && s.error ? { ...s, error: null } : s));
        }
      } catch (e) {
        if (stopped) return;
        const error = e instanceof RpcError ? e : new RpcError(e instanceof Error ? e.message : "Error");
        setState((s) => ({ key, data: s.key === key ? s.data : undefined, error }));
        if (error.code === "NO_AUTORIZADO") {
          stopped = true;
          return;
        }
      } finally {
        inFlight = false;
      }
      schedule();
    }

    const onVisibility = () => {
      if (document.visibilityState === "visible" && !stopped) {
        clearTimeout(timer);
        void poll();
      }
    };
    document.addEventListener("visibilitychange", onVisibility);
    void poll();

    return () => {
      stopped = true;
      clearTimeout(timer);
      controller.abort();
      document.removeEventListener("visibilitychange", onVisibility);
    };
  }, [key, path, base]);

  if (key === "skip") return { data: undefined, error: null };
  // A state from the previous arguments is not an answer to these.
  return state.key === key ? { data: state.data, error: state.error } : { data: undefined, error: null };
}
