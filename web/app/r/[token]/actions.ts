"use server";

import { fetchMutation } from "convex/nextjs";
import { api, convexOptions } from "@/lib/convex";
import { isUrlToken } from "@/lib/tokens";

/** Counts one view of a lender report. Errors are swallowed: a missed count must not break the page. */
export async function recordReportView(token: unknown): Promise<void> {
  if (typeof token !== "string" || !isUrlToken(token)) return;
  try {
    await fetchMutation(api.reports.recordView, { token }, convexOptions());
  } catch (error) {
    console.error("reports.recordView failed", error);
  }
}
