"use client";

import { useEffect, useState } from "react";
import { RpcError, call } from "./rpc";

type State<T> = { key: string; data: T | undefined; error: RpcError | null };

/** One call per `key` (a query that does not need to follow changes). `"skip"` makes no call. */
export function useRpcOnce<T>(path: string, args: Record<string, unknown> | "skip") {
  const key = args === "skip" ? "skip" : `${path}\u0000${JSON.stringify(args)}`;
  const [state, setState] = useState<State<T>>({ key, data: undefined, error: null });

  useEffect(() => {
    if (key === "skip") return;
    const callArgs = JSON.parse(key.slice(path.length + 1)) as Record<string, unknown>;
    const controller = new AbortController();
    call<T>(path, callArgs, { signal: controller.signal }).then(
      (data) => setState({ key, data, error: null }),
      (e) => {
        if (controller.signal.aborted) return;
        setState({ key, data: undefined, error: e instanceof RpcError ? e : new RpcError("Error") });
      },
    );
    return () => controller.abort();
  }, [key, path]);

  if (key === "skip" || state.key !== key) return { data: undefined, error: null };
  return { data: state.data, error: state.error };
}
