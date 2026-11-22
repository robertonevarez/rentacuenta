import type { ReactNode } from "react";

export type StatusTone = "paid" | "pending" | "late" | "neutral";

/** A status as a colored word, never color alone. */
export function StatusText({ tone, children }: { tone: StatusTone; children: ReactNode }) {
  return <span className={`status-text ${tone}`}>{children}</span>;
}
