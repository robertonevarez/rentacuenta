import Link from "next/link";
import type { ReactNode } from "react";

/**
 * The one layout for a link that can't be shown, left-aligned like the iOS EmptyState: a title, one
 * sentence and a way forward. Without children the way forward is a secondary button to the landing.
 */
export function UnavailableState({ title, body, children }: { title: string; body: string; children?: ReactNode }) {
  return (
    <div className="column">
      <h1 className="leading-title">{title}</h1>
      <p className="lead">{body}</p>
      <div className="actions">
        {children ?? (
          <Link className="button secondary" href="/">
            Ir a rentacuenta
          </Link>
        )}
      </div>
    </div>
  );
}
