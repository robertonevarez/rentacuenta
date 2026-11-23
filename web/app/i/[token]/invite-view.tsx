import { UnavailableState } from "../../_components/unavailable";
import { formatDateTime } from "@/lib/format";
import { downloadUrl } from "@/lib/site";
import type { InviteResult } from "@/lib/types";

function expiryDay(ms: number): string {
  return formatDateTime(ms).split(",")[0];
}

/** The invite landing ("tú"). Shows only what `invites.getPublic` returns: no phones, no amounts. */
export function InviteView({ invite, appUrl = downloadUrl() }: { invite: InviteResult; appUrl?: string | null }) {
  switch (invite.status) {
    case "unavailable":
      return (
        <UnavailableState
          title="Esta invitación ya no está disponible"
          body="Quizá la cancelaron o ya venció. Pídele una nueva a quien te invitó."
        />
      );
    case "accepted":
      return (
        <UnavailableState
          title="Esta invitación ya fue aceptada"
          body={`Abre rentacuenta para ver la renta de ${invite.unitLabel} y cobrarla con CoDi.`}
        />
      );
    case "declined":
      return (
        <UnavailableState
          title="Esta invitación fue rechazada"
          body={`Si fue un error, pídele a ${invite.fromFirstName} que te envíe una nueva.`}
        />
      );
    case "pending":
      return (
        <div className="column invite">
          <header>
            <h1 className="leading-title">
              {invite.fromFirstName} te invita a cobrar la renta de {invite.unitLabel}
            </h1>
            <p className="lead">Al aceptar se crea la renta y tu inquilino te paga con CoDi, directo a tu cuenta.</p>
          </header>
          {appUrl ? null : (
            <p className="callout">
              La app para iPhone está por salir. Cuando la tengas, sigue estos pasos para aceptar la invitación.
            </p>
          )}
          <article className="block">
            <h2 className="block-title">Cómo aceptarla</h2>
            <ol className="steps">
              <li>{appUrl ? "Descarga rentacuenta en tu iPhone." : "Instala rentacuenta en tu iPhone."}</li>
              <li>Entra con el celular al que te llegó esta invitación.</li>
              <li>En Inicio verás la invitación. Acéptala y elige la CLABE donde quieres recibir la renta.</li>
            </ol>
          </article>
          {appUrl ? (
            <div className="actions">
              <a className="button primary" href={appUrl}>
                Descargar rentacuenta
              </a>
            </div>
          ) : null}
          <p className="pay-help">La invitación vence el {expiryDay(invite.expiresAt)}.</p>
        </div>
      );
  }
}
