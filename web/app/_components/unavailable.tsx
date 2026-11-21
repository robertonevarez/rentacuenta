import Link from "next/link";
import type { ReactNode } from "react";

/**
 * The one layout for a link that can't be shown: a title, one sentence and a way forward. Without
 * children the way forward is a quiet link to the landing.
 */
export function UnavailableState({ title, body, children }: { title: string; body: string; children?: ReactNode }) {
  return (
    <div className="column centered empty-state">
      <h1 className="empty-title">{title}</h1>
      <p className="lead">{body}</p>
      <div className="actions">
        {children ?? (
          <Link className="text-link" href="/">
            Ir a rentacuenta
          </Link>
        )}
      </div>
    </div>
  );
}
