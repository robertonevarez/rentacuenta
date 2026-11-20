import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";
import { InviteView } from "./invite-view";

const base = { fromFirstName: "Ana", unitLabel: "Casa Coyoacán", expiresAt: Date.UTC(2026, 11, 4, 18, 0) };

describe("invite page", () => {
  it("invites the landlord and explains how to accept", () => {
    const html = renderToStaticMarkup(<InviteView invite={{ status: "pending", ...base }} />);
    expect(html).toContain("Ana te invitó a cobrar la renta de Casa Coyoacán con rentacuenta");
    expect(html).toContain("Entra con el celular al que te llegó esta invitación.");
    expect(html).toContain("Descargar rentacuenta");
    expect(html).toContain("La invitación vence el 4 dic.");
  });

  it("says when it was already accepted or declined", () => {
    expect(renderToStaticMarkup(<InviteView invite={{ status: "accepted", ...base }} />)).toContain(
      "Esta invitación ya fue aceptada",
    );
    expect(renderToStaticMarkup(<InviteView invite={{ status: "declined", ...base }} />)).toContain(
      "Esta invitación fue rechazada",
    );
  });

  it("is generic when unavailable (unknown, revoked or expired)", () => {
    const html = renderToStaticMarkup(<InviteView invite={{ status: "unavailable" }} />);
    expect(html).toContain("Esta invitación ya no está disponible");
    expect(html).not.toContain("Ana");
  });
});
