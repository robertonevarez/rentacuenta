import { readFile } from "node:fs/promises";
import { join } from "node:path";
import { ImageResponse } from "next/og";
import { BACKGROUND_COLOR, BORDER_COLOR, INK_COLOR, INK_SECONDARY_COLOR, SITE_NAME } from "./site";
import { formatPoints, plural } from "./format";
import type { Report } from "./types";

export const REPORT_OG_SIZE = { width: 1200, height: 630 };
export const REPORT_OG_ALT = "Historial de renta verificado con CoDi®";

/**
 * The link preview of a lender report: tier, score and months only, never the name. `null` gives
 * the generic card, used for unknown, revoked and expired links alike.
 */
export async function reportOgImage(summary: Pick<Report, "tier" | "score" | "monthsCounted"> | null) {
  // Satori needs the font bytes (TTF, OTF or WOFF, not WOFF2); next/font can't supply them here.
  const fontsDir = join(process.cwd(), "assets/fonts");
  const [lora, allo] = await Promise.all([
    readFile(join(fontsDir, "Lora-Medium.ttf")),
    readFile(join(fontsDir, "Allo-Regular.otf")),
  ]);

  return new ImageResponse(
    (
      <div
        style={{
          width: "100%",
          height: "100%",
          display: "flex",
          flexDirection: "column",
          justifyContent: "space-between",
          padding: "72px",
          background: BACKGROUND_COLOR,
          color: INK_COLOR,
          fontFamily: "Allo",
        }}
      >
        <div style={{ display: "flex", fontFamily: "Lora", fontSize: 44, letterSpacing: "-0.01em" }}>{SITE_NAME}</div>
        {summary ? (
          <div style={{ display: "flex", flexDirection: "column" }}>
            <div style={{ display: "flex", fontSize: 34, color: INK_SECONDARY_COLOR }}>Puntaje de renta</div>
            <div style={{ display: "flex", alignItems: "baseline", fontFamily: "Lora", letterSpacing: "-0.02em" }}>
              <span style={{ fontSize: 160, lineHeight: 1 }}>
                {summary.score === null ? "—" : formatPoints(summary.score)}
              </span>
              <span style={{ fontSize: 64, marginLeft: 32 }}>{summary.tier}</span>
            </div>
          </div>
        ) : (
          <div style={{ display: "flex", fontFamily: "Lora", fontSize: 88, lineHeight: 1.05, letterSpacing: "-0.02em" }}>
            Historial de renta
          </div>
        )}
        <div
          style={{
            display: "flex",
            borderTop: `2px solid ${BORDER_COLOR}`,
            paddingTop: 28,
            fontSize: 32,
            color: INK_SECONDARY_COLOR,
          }}
        >
          {summary
            ? `${plural(summary.monthsCounted, "mes verificado", "meses verificados")} con CoDi®`
            : "Pagos de renta verificados con CoDi®."}
        </div>
      </div>
    ),
    {
      ...REPORT_OG_SIZE,
      fonts: [
        { name: "Lora", data: lora, weight: 500, style: "normal" },
        { name: "Allo", data: allo, weight: 400, style: "normal" },
      ],
    },
  );
}
