"use client";

import { useEffect, useRef } from "react";
import { call } from "@/lib/rpc";

/**
 * Records the view from the browser, after the page has loaded, so link-preview bots and
 * prefetches that only fetch the HTML or the image don't count as views. A missed count must not
 * break the page, so errors are swallowed.
 */
export function RecordView({ token }: { token: string }) {
  const sent = useRef(false);
  useEffect(() => {
    if (sent.current) return;
    sent.current = true;
    call("reports:recordView", { token }).catch((error) => console.error("reports:recordView failed", error));
  }, [token]);
  return null;
}
