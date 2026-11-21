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
          body="Puede que haya vencido o que se haya cancelado. Pídele a quien te invitó que te envíe una nueva."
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
          <header className="centered">
            <p className="eyebrow">Invitación</p>
            <h1>
              {invite.fromFirstName} te invitó a cobrar la renta de {invite.unitLabel} con rentacuenta
            </h1>
            <p className="lead">
              Cobra la renta con CoDi: el pago llega directo a tu cuenta y cada mes queda confirmado por el banco.
            </p>
          </header>
          {appUrl ? null : (
            <p className="callout centered">
              La app para iPhone está por salir. Cuando la tengas, sigue estos pasos para aceptar la invitación.
            </p>
          )}
          <article className="card">
            <h2 className="card-title">Cómo aceptarla</h2>
            <ol className="steps">
              <li>{appUrl ? "Descarga rentacuenta en tu iPhone." : "Instala rentacuenta en tu iPhone."}</li>
              <li>Entra con el celular al que te llegó esta invitación.</li>
              <li>En Inicio verás la invitación. Acéptala y elige la CLABE donde quieres recibir la renta.</li>
            </ol>
          </article>
          {appUrl ? (
            <div className="actions centered">
              <a className="button primary" href={appUrl}>
                Descargar rentacuenta
              </a>
            </div>
          ) : null}
          <p className="pay-help centered">La invitación vence el {expiryDay(invite.expiresAt)}.</p>
        </div>
      );
  }
}
