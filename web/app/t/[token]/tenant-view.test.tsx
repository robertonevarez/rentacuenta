import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";
import type { Id } from "../../../../convex/_generated/dataModel";
import type { TenantAttempt, TenantCharge, TenantPage } from "@/lib/types";
import { TenantUnavailable, TenantView, chargeLine, dueLine, nextDueDate, paymentPhase } from "./tenant-view";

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

const TODAY = "2026-11-03";

function render(page: TenantPage, attempt: TenantAttempt | null = null, now: number | null = null, today = TODAY) {
  return renderToStaticMarkup(
    <TenantView
      page={page}
      attempt={attempt}
      sending={null}
      error={null}
      now={now}
      today={today}
      onPay={noop}
      onDismiss={noop}
    />,
  );
}

function historyOf(count: number): TenantPage["history"] {
  return Array.from({ length: count }, (_, i) => {
    const index = 2026 * 12 + 10 - i;
    const period = `${Math.floor(index / 12)}-${String((index % 12) + 1).padStart(2, "0")}`;
    return {
      _id: `c_${period}` as Id<"charges">,
      period,
      periodLabel: period,
      dueDate: `${period}-05`,
      amountCentavos: 1_250_000,
      status: "paid" as const,
      paidVia: "codi" as const,
      paidDate: `${period}-05`,
      badge: "Pagado" as const,
    };
  });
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
    expect(html).toContain("Pagada el 3 oct");
  });

  it("makes the push primary on phones and the QR primary on wide screens, the other way a secondary button under it", () => {
    const html = render(pageWith());
    expect(html).toContain(
      '<div class="actions pay-narrow"><button type="button" class="button primary">Pagar con CoDi en mi celular</button><button type="button" class="button secondary">Mostrar código QR</button></div>',
    );
    expect(html).toContain(
      '<div class="actions pay-wide"><button type="button" class="button primary">Mostrar código QR</button><button type="button" class="button secondary">Enviar a mi celular</button></div>',
    );
    expect(html).toContain(
      '<p class="pay-help pay-narrow">La apruebas en la app de tu banco. ¿Estás en una computadora? Muestra el código QR y escanéalo con tu celular.</p>',
    );
    expect(html).toContain('<p class="pay-help pay-wide">Escanea el código con la app de tu banco.</p>');
    expect(html).not.toContain("link-button");
    expect(html).not.toContain("eyebrow");
  });

  it("is left-aligned like iOS, except the charge, which is centered like the iOS payment sheet", () => {
    const html = render(pageWith());
    expect(html).toContain('<div class="column tenant"><header><h1>Hola, Ana</h1>');
    expect(html.match(/centered/g)).toHaveLength(1);
    expect(html).toContain('<section class="pay-charge centered"');
  });

  it("says the due date's tense from today's date, not from the status", () => {
    expect(render(pageWith(), null, null, "2026-11-04")).toContain("Vence el 5 nov");
    expect(render(pageWith(), null, null, "2026-11-05")).toContain("Vence hoy");
    expect(render(pageWith(), null, null, "2026-11-06")).toContain("Venció el 5 nov");
  });

  it("states the charge's status as a colored word followed by its detail", () => {
    const html = render(pageWith());
    expect(html).toContain('<span class="status-text pending">Pendiente</span> · <span>Vence el 5 nov</span>');
    expect(html).not.toContain("badge");
  });

  it("lists each past month in two levels: month and amount, then the status word and its detail", () => {
    const html = render(pageWith());
    expect(html).toContain(
      '<div class="ledger-head"><strong>octubre 2026</strong><span class="amount">$12,500</span></div>' +
        '<p class="ledger-detail"><span class="status-text paid">Pagado</span> · <span>Pagada el 3 oct</span></p>',
    );
  });

  it("leaves the shown charge out of Tus pagos", () => {
    const html = render(pageWith());
    expect(html).toContain("octubre 2026");
    expect(html.split("noviembre 2026")).toHaveLength(2);
  });

  it("says when only the last 12 months are listed", () => {
    const twelve = historyOf(12);
    const paid: TenantCharge = { ...payable, ...twelve[0], payable: false, latestAttempt: null };
    const html = render(pageWith({ history: twelve, currentCharge: paid, unpaidCount: 0 }));
    expect(html).toContain("Mostrando los últimos 12 meses");
    expect(render(pageWith({ history: historyOf(11) }))).not.toContain("Mostrando los últimos 12 meses");
  });

  it("shows a paid charge without pay buttons, with the next due date", () => {
    const paid: TenantCharge = { ...payable, status: "paid", paidVia: "codi", paidDate: "2026-11-03", badge: "Pagado", payable: false };
    const html = render(pageWith({ currentCharge: paid, unpaidCount: 0 }));
    expect(html).toContain("Pagada el 3 nov");
    expect(html).toContain("La próxima vence el 5 dic");
    expect(html).not.toContain("Pagar con CoDi en mi celular");
  });

  it("shows the success state once, with the next due date, when the tracked request is paid", () => {
    const html = render(pageWith(), attempt({ status: "paid", chargeStatus: "paid", paidAt: Date.UTC(2026, 10, 20, 17, 42) }));
    expect(html).toContain("Pagaste · 20 nov, 11:42");
    expect(html).toContain("La próxima vence el 5 dic");
    expect(html).toContain("Listo");
    const card = html.slice(html.indexOf("pay-charge"), html.indexOf("</section>"));
    expect(card).not.toContain("status-text");
    expect(card).not.toContain("Pagada el");
    expect(card.match(/>Pagado</g)).toHaveLength(1);
  });

  it("offers switching from a pending push to the QR and back, with a countdown named for each", () => {
    const now = Date.UTC(2026, 10, 20, 17, 0);
    const push = render(pageWith(), attempt({ expiresAt: now + 599_000 }), now);
    expect(push).toContain("La solicitud vence en 9:59");
    expect(push).toContain('<button type="button" class="button secondary">Mejor muestra el código QR</button>');
    const qr = render(pageWith(), attempt({ kind: "qr", qrString: "codi-qr-test", expiresAt: now + 599_000 }), now);
    expect(qr).toContain("El código vence en 9:59");
    expect(qr).toContain('<button type="button" class="button secondary">Mejor envíalo a mi celular</button>');
  });

  it("shows the QR and the countdown while a QR request is open", () => {
    const now = Date.UTC(2026, 10, 20, 17, 0);
    const html = render(pageWith(), attempt({ kind: "qr", qrString: "codi-qr-test", expiresAt: now + 582_000 }), now);
    expect(html).toContain('aria-label="Código QR de CoDi"');
    expect(html).toContain("El código vence en 9:42");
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

describe("due dates", () => {
  it("says hoy, venció or vence from Mexico City's date", () => {
    expect(dueLine("2026-11-20", "2026-11-20")).toBe("Vence hoy");
    expect(dueLine("2026-11-20", "2026-11-21")).toBe("Venció el 20 nov");
    expect(dueLine("2026-11-20", "2026-11-19")).toBe("Vence el 20 nov");
    // A late charge whose due date is tomorrow can't happen, but the date wins over the status.
    expect(chargeLine({ status: "late", paidVia: undefined, paidDate: undefined, dueDate: "2026-11-20" }, "2026-11-20")).toBe(
      "Vence hoy",
    );
    expect(chargeLine({ status: "paid", paidVia: "codi", paidDate: "2026-11-21", dueDate: "2026-11-20" }, "2026-11-25")).toBe(
      "Pagada el 21 nov",
    );
  });

  it("puts the next due date on the following month's pay day, clamped to the month's end", () => {
    const page = (dueDay: number) => pageWith({ dueDay, currentCharge: { ...payable, payable: false, status: "paid" } });
    expect(nextDueDate(page(21), { _id: chargeId, period: "2026-11" }, TODAY)).toBe("2026-12-21");
    expect(nextDueDate(page(31), { _id: chargeId, period: "2026-11" }, TODAY)).toBe("2026-12-31");
    expect(nextDueDate(page(31), { _id: chargeId, period: "2026-12" }, TODAY)).toBe("2027-01-31");
    expect(nextDueDate(page(31), { _id: chargeId, period: "2027-01" }, TODAY)).toBe("2027-02-28");
    expect(nextDueDate(page(31), { _id: chargeId, period: "2028-01" }, TODAY)).toBe("2028-02-29");
    expect(nextDueDate(page(31), { _id: chargeId, period: "2027-03" }, TODAY)).toBe("2027-04-30");
    expect(nextDueDate({ ...page(5), leaseStatus: "ended" }, { _id: chargeId, period: "2026-11" }, TODAY)).toBeNull();
  });

  it("points to another unpaid charge that is still ahead", () => {
    const later: TenantCharge = { ...payable, _id: "c_dec" as Id<"charges">, period: "2026-12", dueDate: "2026-12-05" };
    expect(nextDueDate(pageWith({ currentCharge: later }), { _id: chargeId, period: "2026-11" }, TODAY)).toBe("2026-12-05");
    expect(nextDueDate(pageWith({ currentCharge: later }), { _id: chargeId, period: "2026-11" }, "2026-12-06")).toBeNull();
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
