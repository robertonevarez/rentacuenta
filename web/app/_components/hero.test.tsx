import { readFileSync } from "node:fs";
import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";
import { BACKDROP_ROWS, HeroBackdrop, REPEATS, driftSeconds } from "./hero-backdrop";
import { SAMPLE_CHARGES, SampleCobros } from "./sample-cobros";

const css = readFileSync(new URL("../globals.css", import.meta.url), "utf8").replace(/\/\*[\s\S]*?\*\//g, "");
const tokens = readFileSync(new URL("../tokens.css", import.meta.url), "utf8");

/** The body of each `@media <query> { ... }` block, one level of nesting deep. */
function mediaBlocks(query: RegExp): string[] {
  return [...css.matchAll(/@media([^{]*)\{((?:[^{}]*\{[^{}]*\})*[^{}]*)\}/g)]
    .filter(([, q]) => query.test(q))
    .map(([, , body]) => body);
}

describe("HeroBackdrop", () => {
  const html = renderToStaticMarkup(<HeroBackdrop />);

  it("is decoration only: hidden from assistive technology", () => {
    expect(html.startsWith('<div class="hero-backdrop" aria-hidden="true">')).toBe(true);
    expect(html).not.toMatch(/<(a|button)\b/);
  });

  it("has the 8 iOS lines and then the same lines reversed, each repeated end to end", () => {
    expect(BACKDROP_ROWS).toHaveLength(16);
    expect(BACKDROP_ROWS.slice(8)).toEqual(BACKDROP_ROWS.slice(0, 8).reverse());
    expect(html.match(/class="hero-backdrop-row"/g)).toHaveLength(16);
    expect(html.match(/class="hero-backdrop-group"/g)).toHaveLength(16 * REPEATS);
    // One loop moves the strip by exactly one repeat, split around the center.
    const drift = /@keyframes hero-backdrop-drift\s*\{\s*from\s*\{\s*transform:\s*translateX\(([\d.]+)%\);\s*\}\s*to\s*\{\s*transform:\s*translateX\(-([\d.]+)%\)/.exec(css);
    expect(Number(drift?.[1]) + Number(drift?.[2])).toBeCloseTo(100 / REPEATS);
  });

  it("sets each item in its type role and formats amounts like the rest of the site", () => {
    expect(html).toContain('<span class="hero-backdrop-name">Ana López</span>');
    expect(html).toContain('<span class="hero-backdrop-amount amount">$12,500</span>');
    expect(html).toContain('<span class="hero-backdrop-score">83.0</span>');
    expect(html).toContain('<span class="hero-backdrop-word">Pagado</span>');
  });

  it("drifts slowly, at roughly the iOS 6 to 10.5 px per second, with staggered row offsets", () => {
    expect([0, 1, 2, 3, 4].map(driftSeconds)).toEqual([98, 79, 66, 56, 98]);
    expect(html).toContain('style="--row-offset:2;--drift-duration:66s"');
  });

  it("is still with Reduce Motion, hidden with Increase Contrast and left out of print", () => {
    const reduced = mediaBlocks(/prefers-reduced-motion:\s*reduce/).join("");
    expect(reduced).toMatch(/\.hero-backdrop,\s*\.hero-backdrop-strip\s*\{\s*animation:\s*none/);
    expect(mediaBlocks(/prefers-contrast:\s*more/).join("")).toMatch(/\.hero-backdrop\s*\{\s*display:\s*none/);
    expect(mediaBlocks(/print/).join("")).toMatch(/\.hero-backdrop,\s*\.hero::before\s*\{\s*display:\s*none/);
  });

  it("takes its ink, tilt and fade from tokens, ink at 7% and 14% in dark mode", () => {
    expect(tokens).toMatch(/--backdrop-ink:\s*color-mix\(in srgb, var\(--ink\) 7%, transparent\);/);
    expect(tokens).toMatch(/--backdrop-ink:\s*color-mix\(in srgb, var\(--ink\) 14%, transparent\);/);
    expect(tokens).toMatch(/--backdrop-tilt:\s*-14deg;/);
    expect(tokens).toMatch(/--backdrop-fade-end:\s*55%;/);
  });
});

describe("hero glow", () => {
  it("is the emerald at 12% rising over the lower 40% of the hero", () => {
    expect(tokens).toMatch(/--canvas-glow:\s*color-mix\(in srgb, var\(--primary\) 12%, transparent\);/);
    expect(tokens).toMatch(/--canvas-glow-height:\s*40%;/);
    const glow = /\.hero::before\s*\{([^}]*)\}/.exec(css)?.[1] ?? "";
    expect(glow).toMatch(/height:\s*var\(--canvas-glow-height\)/);
    expect(glow).toMatch(/to top,\s*var\(--canvas-glow\)/);
    expect(glow).toMatch(/pointer-events:\s*none/);
  });
});

describe("SampleCobros", () => {
  const html = renderToStaticMarkup(<SampleCobros />);

  it("server-renders the start state: Luis paid, Ana pending, Jorge late, $9,800 of $37,300", () => {
    expect(SAMPLE_CHARGES.map((c) => c.status)).toEqual(["paid", "pending", "late"]);
    expect(html).toContain('<span class="ledger-total-value" aria-hidden="true">$9,800</span>');
    expect(html).toContain('<span class="visually-hidden">$9,800</span>');
    expect(html).toContain("cobrado de $37,300");
    expect(html).toContain('<span class="status-swap"><span><span class="status-text pending">Pendiente</span></span>');
    expect(html).not.toContain("status-swap landed");
  });

  it("has one bar segment per rent, the paid one first", () => {
    expect(html).toContain(
      '<div class="ledger-bar" aria-hidden="true"><span class="ledger-segment paid"></span>' +
        '<span class="ledger-segment"></span><span class="ledger-segment"></span></div>',
    );
  });

  it("marks paid rows with a dimmed amount and an ink check, Ana's waiting hidden", () => {
    expect(html).toContain(
      '<span class="ledger-amount paid"><span class="ledger-check" aria-hidden="true">✓</span><span class="amount">$9,800</span></span>',
    );
    expect(html).toContain(
      '<span class="ledger-amount"><span class="ledger-check" aria-hidden="true">✓</span><span class="amount">$12,500</span></span>',
    );
    expect(html.match(/ledger-check/g)).toHaveLength(2);
    const check = /\.ledger-check\s*\{([^}]*)\}/.exec(css)?.[1] ?? "";
    expect(check).toMatch(/color:\s*var\(--ink\)/);
    expect(check).not.toMatch(/--primary/);
  });

  it("never announces the loop", () => {
    expect(html).not.toContain("aria-live");
    expect(html).toContain('aria-label="Ejemplo de la pantalla Cobros del arrendador"');
  });

  it("drops every transition with Reduce Motion", () => {
    const reduced = mediaBlocks(/prefers-reduced-motion:\s*reduce/).join("");
    for (const selector of [".ledger-total-value", ".ledger-segment::after", ".ledger-amount", ".ledger-check", ".status-swap,", ".status-swap.landed > :last-child"]) {
      expect(reduced, selector).toContain(selector);
    }
    expect(reduced).toMatch(/transition:\s*none/);
  });
});
