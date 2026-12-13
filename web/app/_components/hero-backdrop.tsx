import type { CSSProperties } from "react";
import { formatMoney } from "@/lib/format";

type BackdropItem =
  | { kind: "name"; text: string }
  | { kind: "amount"; centavos: number }
  | { kind: "score"; text: string }
  | { kind: "word"; text: string };

const name = (text: string): BackdropItem => ({ kind: "name", text });
const amount = (centavos: number): BackdropItem => ({ kind: "amount", centavos });
const score = (text: string): BackdropItem => ({ kind: "score", text });
const word = (text: string): BackdropItem => ({ kind: "word", text });

/** The same lines as the iOS welcome backdrop (WelcomeBackdrop.swift). */
const lines: BackdropItem[][] = [
  [name("Ana López"), amount(1_250_000), score("83.0"), word("Pagado")],
  [score("79.8"), word("Depto 3"), name("Luis Ortega"), amount(980_000)],
  [amount(720_000), word("Excelente"), name("Mariana Ruiz"), score("88.4")],
  [name("Jorge Méndez"), word("CoDi®"), amount(1_100_000), word("Pagado")],
  [word("5 dic"), score("83.0"), name("Sofía Herrera"), amount(1_480_000)],
  [amount(860_000), name("Daniel Cruz"), word("Bueno"), score("76.2")],
  [name("Ana López"), word("Pagado"), amount(1_250_000), word("15 dic")],
  [score("91.0"), name("Carmen Flores"), amount(650_000), word("CoDi®")],
];

/** Taller than the hero so the tilted edges never show inside the fade. */
export const BACKDROP_ROWS = [...lines, ...[...lines].reverse()];

/**
 * Each row repeats its items this many times end to end and drifts by exactly one repeat per loop.
 * iOS needs four on a phone; eight keep a 2,560 px wide screen covered. globals.css shifts the strip
 * by 100% / REPEATS (12.5%) per loop, so the two must change together.
 */
export const REPEATS = 8;

/**
 * CSS can't measure a repeat, so the loop length assumes a typical one (measured in Chromium at
 * 1,440 px: 530-650 px, Lora and Allo loaded) to land near the iOS speeds of 6 to 10.5 px per second.
 */
const TYPICAL_REPEAT_WIDTH = 590;
const BASE_SPEED = 6;
const SPEED_STEP = 1.5;

export function driftSeconds(index: number): number {
  return Math.round(TYPICAL_REPEAT_WIDTH / (BASE_SPEED + SPEED_STEP * (index % 4)));
}

function Item({ item }: { item: BackdropItem }) {
  switch (item.kind) {
    case "name":
      return <span className="hero-backdrop-name">{item.text}</span>;
    case "amount":
      return <span className="hero-backdrop-amount amount">{formatMoney(item.centavos)}</span>;
    case "score":
      return <span className="hero-backdrop-score">{item.text}</span>;
    case "word":
      return <span className="hero-backdrop-word">{item.text}</span>;
  }
}

/**
 * The hero's backdrop, ported from the iOS welcome screen: a tilted field of the app's own data in
 * faint ink that fades in, drifts sideways row by row (alternating direction) and fades out toward
 * the middle of the hero. Decoration only, so it is hidden from assistive technology.
 */
export function HeroBackdrop() {
  return (
    <div className="hero-backdrop" aria-hidden="true">
      <div className="hero-backdrop-field">
        {BACKDROP_ROWS.map((items, index) => (
          <div
            key={index}
            className="hero-backdrop-row"
            style={{ "--row-offset": index % 3, "--drift-duration": `${driftSeconds(index)}s` } as CSSProperties}
          >
            <div className="hero-backdrop-strip">
              {Array.from({ length: REPEATS }, (_, copy) => (
                <span key={copy} className="hero-backdrop-group">
                  {items.map((item, i) => (
                    <Item key={i} item={item} />
                  ))}
                </span>
              ))}
            </div>
          </div>
        ))}
      </div>
    </div>
  );
}
