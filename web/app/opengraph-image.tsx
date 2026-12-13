import { readFile } from "node:fs/promises";
import { join } from "node:path";
import { ImageResponse } from "next/og";
import { BACKGROUND_COLOR, BORDER_COLOR, INK_COLOR, INK_SECONDARY_COLOR, PITCH, SITE_NAME } from "@/lib/site";

export const alt = `${SITE_NAME}: ${PITCH}`;
export const size = { width: 1200, height: 630 };
export const contentType = "image/png";
export const dynamic = "force-static";

export default async function OpengraphImage() {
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
        <div style={{ display: "flex", fontFamily: "Lora", fontSize: 44, letterSpacing: "-0.01em" }}>
          {SITE_NAME}
        </div>
        <div
          style={{
            display: "flex",
            fontFamily: "Lora",
            fontSize: 88,
            lineHeight: 1.05,
            letterSpacing: "-0.02em",
            maxWidth: 1000,
          }}
        >
          {`${PITCH}.`}
        </div>
        <div
          style={{
            display: "flex",
            borderTop: `2px solid ${BORDER_COLOR}`,
            paddingTop: 28,
            fontSize: 32,
            color: INK_SECONDARY_COLOR,
          }}
        >
          Pagos de renta con CoDi®, confirmados por el banco.
        </div>
      </div>
    ),
    {
      ...size,
      fonts: [
        { name: "Lora", data: lora, weight: 500, style: "normal" },
        { name: "Allo", data: allo, weight: 400, style: "normal" },
      ],
    },
  );
}
