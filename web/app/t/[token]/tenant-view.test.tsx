import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";
import type { Id } from "../../../../convex/_generated/dataModel";
import type { TenantAttempt, TenantCharge, TenantPage } from "@/lib/types";
import { TenantUnavailable, TenantView, paymentPhase } from "./tenant-view";

const chargeId = "c_nov" as Id<"charges">;
const attemptId = "a1" as Id<"payment_attempts">;

const payable: TenantCharge = {
  _id: chargeId,
  period: "2026-11",
  periodLabel: "noviembre 2026",
  amountCentavos: 1_250_000,
  dueDate: "2026-11-05",
  status: "sent",
  paidVia: undefined,
  paidDate: undefined,
  badge: "Pendiente",
  payable: true,
  latestAttempt: null,
};

function pageWith(overrides: Partial<TenantPage> = {}): TenantPage {
  return {
    status: "ok",
    tenantFirstName: "Ana",
    unitLabel: "Depto 3",
    landlordFirstName: "Carlos",
    leaseStatus: "active",
    rentCentavos: 1_250_000,
    dueDay: 5,
    currentCharge: payable,
    unpaidCount: 1,
    history: [
      {
        _id: chargeId,
        period: "2026-11",
        periodLabel: "noviembre 2026",
        dueDate: "2026-11-05",
        amountCentavos: 1_250_000,
        status: "sent",
        paidVia: undefined,
        paidDate: undefined,
        badge: "Pendiente",
      },
      {
        _id: "c_oct" as Id<"charges">,
        period: "2026-10",
        periodLabel: "octubre 2026",
        dueDate: "2026-10-05",
        amountCentavos: 1_250_000,
        status: "paid",
        paidVia: "codi",
        paidDate: "2026-10-03",
        badge: "Pagado",
      },
    ],
    ...overrides,
  };
}

const noop = () => {};

function render(page: TenantPage, attempt: TenantAttempt | null = null, now: number | null = null) {
  return renderToStaticMarkup(
    <TenantView page={page} attempt={attempt} sending={null} error={null} now={now} onPay={noop} onDismiss={noop} />,
  );
}

function attempt(overrides: Partial<TenantAttempt>): TenantAttempt {
  return {
    _id: attemptId,
    kind: "push",
    status: "pending",
    qrString: undefined,
    expiresAt: undefined,
    failureCode: undefined,
    amountCentavos: 1_250_000,
    chargeId,
    chargeStatus: "sent",
    paidAt: undefined,
    ...overrides,
  };
}

describe("tenant page", () => {
  it("greets the tenant and offers both ways to pay a payable charge", () => {
    const html = render(pageWith());
    expect(html).toContain("Hola, Ana");
    expect(html).toContain("Tu renta de Depto 3 con Carlos.");
    expect(html).toContain("Renta de noviembre 2026");
    expect(html).toContain("$12,500");
    expect(html).toContain("Vence el 5 nov");
    expect(html).toContain("Pagar con CoDi en mi celular");
    expect(html).toContain("Mostrar código QR");
    expect(html).toContain("Pagada el 3 oct");
  });

  it("shows a paid charge without pay buttons", () => {
    const paid: TenantCharge = { ...payable, status: "paid", paidVia: "codi", paidDate: "2026-11-03", badge: "Pagado", payable: false };
    const html = render(pageWith({ currentCharge: paid, unpaidCount: 0 }));
    expect(html).toContain("Pagada el 3 nov");
    expect(html).not.toContain("Pagar con CoDi en mi celular");
  });

  it("shows the success state when the tracked request is paid", () => {
    const html = render(pageWith(), attempt({ status: "paid", chargeStatus: "paid", paidAt: Date.UTC(2026, 10, 20, 17, 42) }));
    expect(html).toContain("Pagado");
    expect(html).toContain("Pagaste · 20 nov, 11:42");
    expect(html).toContain("Listo");
  });

  it("shows the QR and the countdown while a QR request is open", () => {
    const now = Date.UTC(2026, 10, 20, 17, 0);
    const html = render(pageWith(), attempt({ kind: "qr", qrString: "codi-qr-test", expiresAt: now + 582_000 }), now);
    expect(html).toContain('aria-label="Código QR de CoDi"');
    expect(html).toContain("Vence en 9:42");
  });

  it("offers a retry once the request expires, even before the backend marks it", () => {
    const now = Date.UTC(2026, 10, 20, 17, 0);
    const html = render(pageWith(), attempt({ expiresAt: now - 1 }), now);
    expect(html).toContain("La solicitud venció.");
    expect(html).toContain("Enviar de nuevo");
  });

  it("explains a failed request without Pey's wording", () => {
    const html = render(pageWith(), attempt({ status: "failed", failureCode: "SERVICE_UNAVAILABLE" }));
    expect(html).toContain("CoDi no está disponible. Intenta de nuevo.");
    expect(html).toContain("Intentar de nuevo");
  });

  it("notes the other unpaid months and an ended lease", () => {
    const html = render(pageWith({ unpaidCount: 3, leaseStatus: "ended" }));
    expect(html).toContain("Tienes otras 2 rentas sin pagar");
    expect(html).toContain("Esta renta terminó");
  });

  it("never shows a score or a phone", () => {
    const html = render(pageWith());
    expect(html).not.toMatch(/puntaje|\d{2} \d{4} \d{4}/i);
  });

  it("has a clear unavailable state", () => {
    expect(renderToStaticMarkup(<TenantUnavailable />)).toContain("Este enlace ya no está disponible");
  });
});

describe("paymentPhase", () => {
  it("moves from preparing to waiting to paid", () => {
    expect(paymentPhase(null, "qr", null)).toEqual({ name: "preparing", kind: "qr" });
    expect(paymentPhase(attempt({ status: "created" }), null, null).name).toBe("preparing");
    expect(paymentPhase(attempt({}), null, null).name).toBe("waiting");
    expect(paymentPhase(attempt({ status: "expired", chargeStatus: "paid" }), null, null).name).toBe("paid");
    expect(paymentPhase(null, null, null)).toEqual({ name: "idle" });
  });
});
