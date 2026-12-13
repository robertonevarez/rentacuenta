import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";
import { InviteView } from "./invite-view";

const base = { fromFirstName: "Ana", unitLabel: "Casa Coyoacán", expiresAt: Date.UTC(2026, 11, 4, 18, 0) };

describe("invite page", () => {
  it("invites the landlord and explains how to accept", () => {
    const html = renderToStaticMarkup(<InviteView invite={{ status: "pending", ...base }} />);
    expect(html).toContain('<header><h1 class="leading-title">Ana te invita a cobrar la renta de Casa Coyoacán</h1>');
    expect(html).not.toContain("centered");
    expect(html).toContain("Entra con el celular al que te llegó esta invitación.");
    expect(html).toContain('<h2 class="block-title">Cómo aceptarla</h2>');
    expect(html).toContain("La invitación vence el 4 dic.");
    expect(html).not.toContain("eyebrow");
  });

  it("promises no download until the app has a real link", () => {
    const html = renderToStaticMarkup(<InviteView invite={{ status: "pending", ...base }} appUrl={null} />);
    expect(html).not.toContain("Descargar");
    expect(html).not.toContain('href="/#app"');
    expect(html).toContain("La app para iPhone está por salir.");
    expect(html).toContain("Instala rentacuenta en tu iPhone.");
  });

  it("shows the download button once there is a real URL", () => {
    const url = "https://testflight.apple.com/join/abc123";
    const html = renderToStaticMarkup(<InviteView invite={{ status: "pending", ...base }} appUrl={url} />);
    expect(html).toContain(`href="${url}"`);
    expect(html).toContain("Descargar rentacuenta");
    expect(html).not.toContain("está por salir");
  });

  it("offers a way back to the landing, as a secondary button, when the invite can't be shown", () => {
    const html = renderToStaticMarkup(<InviteView invite={{ status: "unavailable" }} />);
    expect(html).toContain('<a class="button secondary" href="/">Ir a rentacuenta</a>');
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
