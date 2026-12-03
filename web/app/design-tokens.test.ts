import { readdirSync, readFileSync } from "node:fs";
import { join, relative } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";

const appDir = fileURLToPath(new URL(".", import.meta.url));

function walk(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const path = join(dir, entry.name);
    return entry.isDirectory() ? walk(path) : [path];
  });
}

const files = walk(appDir);
const rel = (path: string) => relative(appDir, path);

const TOKEN_PROPERTIES =
  /(?:^|[;{\s])((?:padding|margin)(?:-[a-z-]+)?|gap|row-gap|column-gap|border(?:-[a-z]+)*-radius|font-size|max-width)\s*:\s*([^;}]+)/g;
const RAW_LENGTH = /(?<![\w-])-?(?:\d+\.?\d*|\.\d+)(?:px|rem|em)\b/;

/** Returns "property: value" for each declaration that uses a raw length instead of a token. */
export function rawCssLengths(css: string): string[] {
  const source = css.replace(/\/\*[\s\S]*?\*\//g, "").replace(/@media[^{]*/g, "");
  return [...source.matchAll(TOKEN_PROPERTIES)]
    .filter(([, , value]) => RAW_LENGTH.test(value))
    .map(([, property, value]) => `${property}: ${value.trim()}`);
}

const INLINE_STYLE =
  /\b(padding|margin|gap|rowGap|columnGap|borderRadius|fontSize|maxWidth)[A-Za-z]*\s*:\s*(-?\d[\d.]*|["'`][^"'`]*?\d(?:px|rem|em)\b[^"'`]*["'`])/g;

/** Returns "key: value" for each inline style entry with a numeric or raw length value. */
export function rawInlineStyles(tsx: string): string[] {
  return [...tsx.matchAll(INLINE_STYLE)].map(([, key, value]) => `${key}: ${value}`);
}

describe("design tokens", () => {
  const tokens = readFileSync(join(appDir, "tokens.css"), "utf8");

  it("defines every token from docs/design-system.md", () => {
    const required = [
      ...["1", "2", "3", "4", "6", "8", "12", "16"].map((n) => `--space-${n}`),
      "--screen-margin",
      "--section-gap",
      "--section-header-gap",
      "--card-gap",
      "--stack-tight",
      "--stack-regular",
      "--field-gap",
      "--inline-gap",
      "--button-stack-gap",
      "--min-tap-target",
      "--button-height",
      "--input-height",
      "--content-max-width",
      "--text-max-width",
      "--column-max-width",
      "--button-weight",
      "--radius-sm",
      "--radius-full",
      ...["display", "title", "headline", "body", "subheadline", "footnote", "status"].flatMap((role) => [
        `--type-${role}-size`,
        `--type-${role}-weight`,
      ]),
      "--line-height-body",
      "--line-height-title",
      "--font-body",
      "--font-display",
      ...["bg", "ink", "ink-secondary", "ink-tertiary", "on-ink", "primary", "on-primary", "border", "fill", "danger"].map((c) => `--${c}`),
      ...["paid", "pending", "late", "neutral"].map((status) => `--status-${status}-text`),
      ...["backdrop-ink", "backdrop-tilt", "backdrop-lift", "backdrop-fade-end", "backdrop-halo", "topbar-height"].map((t) => `--${t}`),
    ];
    const missing = required.filter((name) => !new RegExp(`${name}\\s*:`).test(tokens));
    expect(missing).toEqual([]);
  });

  it("sizes every type role on phones at its iOS point size (1rem = 16 pt)", () => {
    const phone = /:root\s*\{([^{}]*)\}/.exec(tokens.replace(/\/\*[\s\S]*?\*\//g, ""))?.[1] ?? "";
    const ios: Record<string, number> = {
      display: 34,
      title: 22,
      "hero-number": 48,
      "score-hero": 64,
      headline: 17,
      body: 17,
      subheadline: 15,
      footnote: 13,
      status: 15,
      eyebrow: 13,
    };
    for (const [role, points] of Object.entries(ios)) {
      const value = new RegExp(`--type-${role}-size:\\s*([\\d.]+)rem\\s*;`).exec(phone)?.[1];
      expect(Number(value) * 16, role).toBe(points);
    }
    // scoreHeroTracking is -1.6 pt at 64 pt.
    expect(tokens).toMatch(/--letter-spacing-score-hero:\s*-0\.025em;/);
  });

  it("keeps 4 and 8 inside a group as on iOS, with roomier breaks between blocks and sections", () => {
    expect(tokens).toMatch(/--stack-tight:\s*var\(--space-1\);/);
    expect(tokens).toMatch(/--stack-regular:\s*var\(--space-2\);/);
    expect(tokens).toMatch(/--section-header-gap:\s*var\(--space-3\);/);
    expect(tokens).toMatch(/--content-gap:\s*var\(--space-8\);/);
    expect(tokens).toMatch(/--row-padding:\s*var\(--space-4\);/);
    expect(tokens).toMatch(/--section-break:\s*var\(--space-12\);/);
    expect(tokens).toMatch(/--section-padding:\s*var\(--space-20\);/);
    expect(tokens).toMatch(/--section-padding:\s*var\(--space-32\);/);
    const css = readFileSync(join(appDir, "globals.css"), "utf8").replace(/\/\*[\s\S]*?\*\//g, "");
    expect(/\.report-section,\s*\.tenant-section\s*\{([^}]*)\}/.exec(css)?.[1]).toMatch(/margin-top:\s*var\(--section-break\)/);
    expect(/(?:^|\n)p\s*\{([^}]*)\}/.exec(css)?.[1]).toMatch(/margin:\s*0 0 var\(--stack-regular\)/);
  });

  it("shows the report's numbers as stacked rows, never a grid of columns", () => {
    const css = readFileSync(join(appDir, "globals.css"), "utf8").replace(/\/\*[\s\S]*?\*\//g, "");
    const stats = [...css.matchAll(/([^{}]*\.report-stats[^{}]*)\{([^{}]*)\}/g)].map(([, , body]) => body).join(";");
    expect(stats).not.toMatch(/display:\s*grid|grid-template-columns/);
    expect(/\.report-stats div\s*\{([^}]*)\}/.exec(css)?.[1]).toMatch(/border-top:\s*1px solid var\(--border\)/);
  });

  it("sets the score like iOS ScoreHero: Lora 64 tracked in, the scale in body on its baseline", () => {
    const css = readFileSync(join(appDir, "globals.css"), "utf8").replace(/\/\*[\s\S]*?\*\//g, "");
    const score = /\.report-score\s*\{([^}]*)\}/.exec(css)?.[1] ?? "";
    expect(score).toMatch(/font-size:\s*var\(--type-score-hero-size\)/);
    expect(score).toMatch(/letter-spacing:\s*var\(--letter-spacing-score-hero\)/);
    const max = /\.report-score-max\s*\{([^}]*)\}/.exec(css)?.[1] ?? "";
    expect(max).toMatch(/font-family:\s*var\(--font-body\)/);
    expect(max).toMatch(/font-size:\s*var\(--type-body-size\)/);
    expect(max).toMatch(/color:\s*var\(--ink-secondary\)/);
  });

  it("drops the card tokens: the web has no cards", () => {
    for (const name of ["--surface", "--radius-md", "--radius-lg", "--card-padding", "--backdrop-clearing"]) {
      expect(tokens, name).not.toMatch(new RegExp(`${name}\\s*:`));
    }
  });

  it("has no eyebrows and no rules between page parts", () => {
    const css = readFileSync(join(appDir, "globals.css"), "utf8").replace(/\/\*[\s\S]*?\*\//g, "");
    expect(css).not.toMatch(/\.eyebrow\b/);
    expect(css).not.toMatch(/\.soon\b/);
    const rules = [...css.replace(/@(?:media|supports)[^{]*\{/g, "").matchAll(/([^{}]+)\{([^{}]*)\}/g)].map(([, selector, body]) => ({
      selector: selector.trim(),
      body,
    }));
    const separators = [".topbar", ".section", ".section.band", ".footer", ".report-section,\n.tenant-section", ".report-footer"];
    for (const selector of separators) {
      const bodies = rules.filter((r) => r.selector === selector).map((r) => r.body);
      expect(bodies.length, selector).toBeGreaterThan(0);
      for (const body of bodies) expect(body, selector).not.toMatch(/border/);
    }
    expect(rules.some((r) => r.selector === ".block")).toBe(false);
  });

  it("separates the old card blocks with hairlines above and below instead of boxes", () => {
    const css = readFileSync(join(appDir, "globals.css"), "utf8").replace(/\/\*[\s\S]*?\*\//g, "");
    const rule = /\.callout,\s*\.placeholder,\s*\.report-summary,\s*\.report-preview,\s*\.pay-charge,\s*\.invite \.block\s*\{([^}]*)\}/.exec(css)?.[1] ?? "";
    expect(rule).toMatch(/border-block:\s*1px solid var\(--border\)/);
    expect(/\.blocks > \* \+ \*\s*\{([^}]*)\}/.exec(css)?.[1] ?? "").toMatch(/border-top:\s*1px solid var\(--border\)/);
  });

  it("draws nothing that looks like a card: no panel fills, rounded boxes or shadows", () => {
    const css = readFileSync(join(appDir, "globals.css"), "utf8").replace(/\/\*[\s\S]*?\*\//g, "");
    expect(css).not.toMatch(/var\(--surface\)/);
    expect(css).not.toMatch(/box-shadow/);
    const rules = [...css.replace(/@(?:media|supports)[^{]*\{/g, "").matchAll(/([^{}]+)\{([^{}]*)\}/g)].map(([, selector, body]) => ({
      selector: selector.trim(),
      body,
    }));
    // Capsules (buttons, bar segments, the paid mark) and the QR code, which bank apps need dark on white, may round.
    const rounded = rules
      .filter(({ body }) => /border-radius:/.test(body))
      .filter(({ body }) => !/border-radius:\s*(?:var\(--radius-full\)|inherit)\s*(?:;|$)/.test(body))
      .map(({ selector }) => selector);
    expect(rounded).toEqual([".qr-code"]);
    // A box is a border on every side; dividers are a single hairline on one edge.
    const boxed = rules
      .filter(({ body }) => /(?:^|[;\s])border:\s*1px/.test(body))
      .map(({ selector }) => selector)
      .filter((selector) => !/^\.button$/.test(selector));
    expect(boxed).toEqual([]);
  });

  it("gives the landing's band its own dark palette, navy and lifted a step in dark mode", () => {
    const bands = [...tokens.replace(/\/\*[\s\S]*?\*\//g, "").matchAll(/\.band\s*\{([^{}]*)\}/g)].map(([, body]) => body);
    expect(bands).toHaveLength(2);
    expect(bands[0]).toMatch(/--bg:\s*#0a1f3d;/);
    expect(bands[0]).toMatch(/--ink:\s*#f5f5f5;/);
    const css = readFileSync(join(appDir, "globals.css"), "utf8").replace(/\/\*[\s\S]*?\*\//g, "");
    expect(/\.section\.band\s*\{([^}]*)\}/.exec(css)?.[1]).toMatch(/background:\s*var\(--bg\)/);
  });

  // Each :root block that sets the palette (light, dark, print) is checked on its own.
  const colorBlocks = [...tokens.replace(/\/\*[\s\S]*?\*\//g, "").matchAll(/:root\s*\{([^{}]*)\}/g)]
    .map(([, body]) => body)
    .filter((body) => /--ink\s*:/.test(body));

  it("keeps the palette neutral (R = G = B) except status, danger and the blue primary", () => {
    expect(colorBlocks).toHaveLength(3);
    const hued = colorBlocks.flatMap((body) =>
      [...body.matchAll(/(--[\w-]+)\s*:\s*#([0-9a-f]{6})\s*;/gi)]
        .filter(([, , hex]) => !(hex.slice(0, 2) === hex.slice(2, 4) && hex.slice(2, 4) === hex.slice(4, 6)))
        .map(([, name]) => name),
    );
    const allowed = /^--(?:status-[\w-]+|danger|primary|on-primary-ink)$/;
    expect(hued.filter((name) => !allowed.test(name))).toEqual([]);
  });

  it("sets --primary to Apple's button blue #0071e3 and --on-primary to white in every palette", () => {
    for (const body of colorBlocks) {
      expect(body).toMatch(/--primary:\s*#0071e3\s*;/i);
      expect(body).toMatch(/--on-primary:\s*#ffffff\s*;/i);
    }
  });

  it("uses --primary for the primary button and brand shapes, never for text, links or focus rings", () => {
    const rules = [...readFileSync(join(appDir, "globals.css"), "utf8")
      .replace(/\/\*[\s\S]*?\*\//g, "")
      .replace(/@media[^{]*\{/g, "")
      .matchAll(/([^{}]+)\{([^{}]*)\}/g)]
      .map(([, selector, body]) => ({ selector: selector.trim(), body }));
    const body = (selector: string) => rules.filter((r) => r.selector === selector).map((r) => r.body).join(";");
    expect(body(".button.primary")).toMatch(/background:\s*var\(--primary\)/);
    expect(body(".button.primary")).toMatch(/color:\s*var\(--on-primary\)/);
    expect(body(".button.secondary")).not.toMatch(/--primary/);
    expect(body(".ledger-segment::after")).toMatch(/background:\s*var\(--primary\)/);
    expect(body(".ledger-check")).not.toMatch(/--primary/);
    expect(body(".points-bar-fill")).toMatch(/fill:\s*var\(--primary\)/);
    expect(body(".pay-done")).toMatch(/background:\s*var\(--primary\)/);
    expect(body(".pay-done")).toMatch(/(?:^|[;\s])color:\s*var\(--on-primary\)/);
    const misuse = rules
      .flatMap(({ selector, body }) =>
        [...body.matchAll(/(?:^|[;\s])((?:color|outline(?:-color)?|text-decoration(?:-color)?)\s*:[^;]*var\(--primary\))/g)].map(
          ([, decl]) => `${selector}: ${decl}`,
        ),
      );
    expect(misuse).toEqual([]);
  });

  it("detects raw lengths, and allows 0, auto, percentages and var()", () => {
    expect(rawCssLengths(".a { padding: 0.6rem 0; gap: 10px; border-radius: 14px; font-size: 1.1em }")).toHaveLength(4);
    expect(rawCssLengths(".a { margin: 0 auto; padding: var(--space-2) 0; border-radius: 50%; }")).toEqual([]);
    expect(rawCssLengths("@media (max-width: 720px) { .a { padding: 0; } }")).toEqual([]);
    expect(rawInlineStyles("<div style={{ padding: 12, borderRadius: \"8px\" }} />")).toHaveLength(2);
    expect(rawInlineStyles("<div style={{ padding: \"var(--space-2)\" }} />")).toEqual([]);
  });

  it("sets every button in Allo medium (500) through --button-weight", () => {
    expect(tokens).toMatch(/--button-weight:\s*500\s*;/);
    const css = readFileSync(join(appDir, "globals.css"), "utf8")
      .replace(/\/\*[\s\S]*?\*\//g, "")
      .replace(/@media[^{]*\{/g, "");
    const buttonRules = [...css.matchAll(/([^{}]+)\{([^{}]*)\}/g)]
      .map(([, selector, body]) => ({ selector: selector.trim(), body }))
      .filter(({ selector }) => /\.button\b|(?:^|[\s,>])button\b/.test(selector));
    expect(buttonRules.some(({ selector, body }) => selector === ".button" && /font-weight:\s*var\(--button-weight\)/.test(body))).toBe(true);
    const otherWeights = buttonRules
      .flatMap(({ selector, body }) => [...body.matchAll(/font-weight:\s*([^;]+)/g)].map(([, v]) => `${selector}: ${v.trim()}`))
      .filter((entry) => !entry.endsWith("var(--button-weight)"));
    expect(otherWeights).toEqual([]);
  });

  it("sets every Lora heading to 500 and every sans headline to Allo 500", () => {
    expect(tokens).toMatch(/--type-heading-weight:\s*500\s*;/);
    for (const role of ["display", "title", "hero-number"]) {
      expect(tokens).toMatch(new RegExp(`--type-${role}-weight:\\s*var\\(--type-heading-weight\\)\\s*;`));
    }
    expect(tokens).toMatch(/--type-headline-weight:\s*500\s*;/);
  });

  it("keeps every serif (Lora) element at or below medium (500)", () => {
    const vars = new Map([...tokens.matchAll(/(--[\w-]+)\s*:\s*([^;]+);/g)].map(([, name, value]) => [name, value.trim()]));
    const resolve = (value: string): string => {
      const ref = /^var\((--[\w-]+)\)$/.exec(value.trim());
      return ref ? resolve(vars.get(ref[1]) ?? "") : value.trim();
    };
    const rules = [...readFileSync(join(appDir, "globals.css"), "utf8")
      .replace(/\/\*[\s\S]*?\*\//g, "")
      .replace(/@media[^{]*\{/g, "")
      .matchAll(/([^{}]+)\{([^{}]*)\}/g)]
      .map(([, selector, body]) => ({
        raw: selector.trim(),
        selectors: selector.includes("(") ? [] : selector.split(",").map((s) => s.trim()),
        body,
      }));
    const serif = new Set(rules.filter((r) => /font-family:\s*var\(--font-display\)/.test(r.body)).flatMap((r) => r.selectors));
    expect([...serif].sort()).toEqual([
      ".closing-title",
      ".footer-wordmark",
      ".hero-backdrop-name",
      ".hero-backdrop-score",
      ".ledger-total",
      ".pay-amount",
      ".report-score",
      ".stat-figure",
      ".statement",
      ".step-index",
      ".wordmark",
      "h1",
      "h2",
    ]);
    for (const selector of serif) {
      const weights = rules
        .filter((r) => r.selectors.includes(selector))
        .flatMap((r) => [...r.body.matchAll(/font-weight:\s*([^;]+)/g)].map(([, v]) => Number(resolve(v))));
      expect(weights.length, selector).toBeGreaterThan(0);
      expect(weights.every((w) => w <= 500), selector).toBe(true);
    }
    const guard = rules.find((r) => r.raw.endsWith(":is(strong, b)"));
    for (const selector of serif) expect(guard?.raw, selector).toContain(selector);
    expect(guard?.body).toMatch(/font-weight:\s*var\(--type-heading-weight\)/);
  });

  it("keeps every sans (Allo) element, bold markup included, at or below medium (500)", () => {
    const vars = new Map([...tokens.matchAll(/(--[\w-]+)\s*:\s*([^;]+);/g)].map(([, name, value]) => [name, value.trim()]));
    const resolve = (value: string): string => {
      const ref = /^var\((--[\w-]+)\)$/.exec(value.trim());
      return ref ? resolve(vars.get(ref[1]) ?? "") : value.trim();
    };
    const rules = [...readFileSync(join(appDir, "globals.css"), "utf8")
      .replace(/\/\*[\s\S]*?\*\//g, "")
      .replace(/@media[^{]*\{/g, "")
      .matchAll(/([^{}]+)\{([^{}]*)\}/g)]
      .map(([, selector, body]) => ({ selector: selector.trim(), body }));
    const heavy = rules
      .flatMap(({ selector, body }) => [...body.matchAll(/font-weight:\s*([^;]+)/g)].map(([, v]) => ({ selector, weight: Number(resolve(v)) })))
      .filter(({ weight }) => !(weight <= 500));
    expect(heavy).toEqual([]);
    // Browsers draw <strong> and <b> at 700 unless the stylesheet says otherwise.
    const bold = rules.find(({ selector }) => /^strong,\s*b$/.test(selector));
    expect(bold?.body).toMatch(/font-weight:\s*var\(--type-headline-weight\)/);
  });

  const cssFiles = files.filter((f) => f.endsWith(".css") && !f.endsWith(".module.css") && rel(f) !== "tokens.css");

  it("finds the stylesheets to check", () => {
    expect(cssFiles.map(rel)).toContain("globals.css");
  });

  it.each(cssFiles.map((f) => [rel(f), f]))("%s uses only tokens for spacing, radius, type size and max width", (_, file) => {
    expect(rawCssLengths(readFileSync(file, "utf8"))).toEqual([]);
  });

  it.each(cssFiles.map((f) => [rel(f), f]))("%s takes font weights from tokens.css", (_, file) => {
    const css = readFileSync(file, "utf8").replace(/\/\*[\s\S]*?\*\//g, "");
    const raw = [...css.matchAll(/font-weight\s*:\s*([^;}]+)/g)].map(([, v]) => v.trim()).filter((v) => !/^var\(--[\w-]+\)$/.test(v));
    expect(raw).toEqual([]);
  });

  it.each(cssFiles.map((f) => [rel(f), f]))("%s takes colors from tokens.css", (_, file) => {
    const css = readFileSync(file, "utf8").replace(/\/\*[\s\S]*?\*\//g, "");
    expect(css.match(/#[0-9a-f]{3,8}\b|rgba?\(|hsla?\(/gi) ?? []).toEqual([]);
  });

  // The Open Graph image is rendered by Satori into a 1200x630 PNG, which does not support CSS variables.
  const tsxFiles = files.filter(
    (f) => f.endsWith(".tsx") && !f.endsWith(".test.tsx") && !rel(f).startsWith("opengraph-image"),
  );

  it.each(tsxFiles.map((f) => [rel(f), f]))("%s has no raw inline spacing or radius", (_, file) => {
    expect(rawInlineStyles(readFileSync(file, "utf8"))).toEqual([]);
  });
});
