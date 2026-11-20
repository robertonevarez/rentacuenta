"use client";

import { useEffect, useRef } from "react";
import { recordReportView } from "./actions";

/**
 * Records the view from the browser, after the page has loaded, so link-preview bots and
 * prefetches that only fetch the HTML or the image don't count as views.
 */
export function RecordView({ token }: { token: string }) {
  const sent = useRef(false);
  useEffect(() => {
    if (sent.current) return;
    sent.current = true;
    void recordReportView(token);
  }, [token]);
  return null;
}
