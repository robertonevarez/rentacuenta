import type { ReactNode } from "react";

/** The one layout for a link that can't be shown: a title, one sentence and an optional action. */
export function UnavailableState({ title, body, children }: { title: string; body: string; children?: ReactNode }) {
  return (
    <div className="column centered empty-state">
      <h1 className="empty-title">{title}</h1>
      <p className="lead">{body}</p>
      {children ? <div className="actions">{children}</div> : null}
    </div>
  );
}
