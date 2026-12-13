"use client";

import { useEffect, useRef, useState } from "react";
import { formatMoney } from "@/lib/format";
import { StatusText } from "./status-text";

/** Three of the demo rentals (docs/architecture.md, "Demo data as built"), paid first like the bar. */
export const SAMPLE_CHARGES = [
  { name: "Luis Hernández", unit: "Depto 1", centavos: 980_000, status: "paid", label: "Pagado" },
  { name: "Ana López", unit: "Depto 3", centavos: 1_250_000, status: "pending", label: "Pendiente" },
  { name: "Jorge Ruiz", unit: "Casa Coyoacán", centavos: 1_500_000, status: "late", label: "Atrasado" },
] as const;

/** The row whose CoDi® payment lands in the loop. */
const LANDING = 1;

const startCollected = SAMPLE_CHARGES.filter((c) => c.status === "paid").reduce((sum, c) => sum + c.centavos, 0);
const landedCollected = startCollected + SAMPLE_CHARGES[LANDING].centavos;
const sampleTotal = SAMPLE_CHARGES.reduce((sum, c) => sum + c.centavos, 0);
const startPaidCount = SAMPLE_CHARGES.filter((c) => c.status === "paid").length;

const FIRST_DELAY_MS = 2_500;
const COUNT_MS = 700;
/** From the payment landing to the reset: the count-up, then a hold of about four seconds. */
const LANDED_MS = 5_000;
const RESET_FADE_MS = 300;
/** From the reset to the next payment; one loop is LANDED_MS + START_MS (9.5 s). */
const START_MS = 4_500;

/** Whole pesos while counting, so the total never flashes centavos. */
const pesos = (centavos: number) => formatMoney(Math.round(centavos / 100) * 100);

/**
 * The sample of the iOS Cobros screen under the hero. It server-renders the start state (Ana
 * pending) and then loops a CoDi® payment landing: Ana's status turns Pagado, her bar segment fills,
 * the total counts up and her amount gets the paid check. The loop only runs on screen, in a visible
 * tab and without Reduce Motion; assistive technology always gets the start state, with no announcements.
 */
export function SampleCobros() {
  const ref = useRef<HTMLElement>(null);
  const pendingWord = useRef<HTMLSpanElement>(null);
  const paidWord = useRef<HTMLSpanElement>(null);
  const [landed, setLanded] = useState(false);
  const [swapWidth, setSwapWidth] = useState<number>();
  const [shown, setShown] = useState(startCollected);
  const [fading, setFading] = useState(false);

  useEffect(() => {
    const node = ref.current;
    if (!node) return;
    const reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)");
    let onScreen = false;
    let running = false;
    let timer: ReturnType<typeof setTimeout> | undefined;
    let frame: number | undefined;

    const clear = () => {
      clearTimeout(timer);
      if (frame !== undefined) cancelAnimationFrame(frame);
      timer = undefined;
      frame = undefined;
    };

    const countUp = () => {
      const started = performance.now();
      const step = (now: number) => {
        const progress = Math.min(1, (now - started) / COUNT_MS);
        const eased = 1 - (1 - progress) ** 3;
        setShown(startCollected + (landedCollected - startCollected) * eased);
        frame = progress < 1 ? requestAnimationFrame(step) : undefined;
      };
      frame = requestAnimationFrame(step);
    };

    const land = () => {
      setLanded(true);
      setSwapWidth(paidWord.current?.offsetWidth);
      countUp();
      timer = setTimeout(reset, LANDED_MS);
    };

    const reset = () => {
      setLanded(false);
      setSwapWidth(pendingWord.current?.offsetWidth);
      setFading(true);
      timer = setTimeout(() => {
        setShown(startCollected);
        setFading(false);
        timer = setTimeout(land, START_MS - RESET_FADE_MS);
      }, RESET_FADE_MS);
    };

    const update = () => {
      const shouldRun = onScreen && !document.hidden && !reduceMotion.matches;
      if (shouldRun === running) return;
      running = shouldRun;
      clear();
      if (shouldRun) {
        timer = setTimeout(land, FIRST_DELAY_MS);
      } else {
        setLanded(false);
        setFading(false);
        setShown(startCollected);
        setSwapWidth(undefined);
      }
    };

    const observer = new IntersectionObserver(([entry]) => {
      onScreen = entry.isIntersecting;
      update();
    });
    observer.observe(node);
    document.addEventListener("visibilitychange", update);
    reduceMotion.addEventListener("change", update);

    return () => {
      clear();
      observer.disconnect();
      document.removeEventListener("visibilitychange", update);
      reduceMotion.removeEventListener("change", update);
    };
  }, []);

  const paidCount = startPaidCount + (landed ? 1 : 0);

  return (
    <aside className="ledger" aria-label="Ejemplo de la pantalla Cobros del arrendador" ref={ref}>
      <p className="ledger-month">Ejemplo · Noviembre 2026</p>
      <p className="ledger-total">
        <span className={fading ? "ledger-total-value fading" : "ledger-total-value"} aria-hidden="true">
          {pesos(shown)}
        </span>
        <span className="visually-hidden">{formatMoney(startCollected)}</span>
      </p>
      <p className="ledger-sub">cobrado de {formatMoney(sampleTotal)}</p>
      <div className="ledger-bar" aria-hidden="true">
        {SAMPLE_CHARGES.map((charge, index) => (
          <span key={charge.unit} className={index < paidCount ? "ledger-segment paid" : "ledger-segment"} />
        ))}
      </div>
      <ul className="ledger-rows">
        {SAMPLE_CHARGES.map((charge, index) => {
          const lands = index === LANDING;
          const paid = charge.status === "paid" || (lands && landed);
          return (
            <li key={charge.unit}>
              <div className="ledger-head">
                <strong>{charge.name}</strong>
                <span className={paid ? "ledger-amount paid" : "ledger-amount"}>
                  {charge.status === "paid" || lands ? (
                    <span className="ledger-check" aria-hidden="true">
                      ✓
                    </span>
                  ) : null}
                  <span className="amount">{formatMoney(charge.centavos)}</span>
                </span>
              </div>
              <p className="ledger-detail">
                {lands ? (
                  <span
                    className={landed ? "status-swap landed" : "status-swap"}
                    style={swapWidth === undefined ? undefined : { width: swapWidth }}
                  >
                    <span ref={pendingWord}>
                      <StatusText tone={charge.status}>{charge.label}</StatusText>
                    </span>
                    <span ref={paidWord} aria-hidden="true">
                      <StatusText tone="paid">Pagado</StatusText>
                    </span>
                  </span>
                ) : (
                  <StatusText tone={charge.status}>{charge.label}</StatusText>
                )}{" "}
                · {charge.unit}
              </p>
            </li>
          );
        })}
      </ul>
    </aside>
  );
}
