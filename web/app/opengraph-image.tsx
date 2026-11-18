import { ImageResponse } from "next/og";
import { BRAND_COLOR, PITCH, SITE_NAME } from "@/lib/site";

export const alt = `${SITE_NAME}: ${PITCH}`;
export const size = { width: 1200, height: 630 };
export const contentType = "image/png";

export default function OpengraphImage() {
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
          background: BRAND_COLOR,
          color: "#ffffff",
          fontFamily: "sans-serif",
        }}
      >
        <div style={{ fontSize: 44, fontWeight: 800 }}>{SITE_NAME}</div>
        <div style={{ fontSize: 84, fontWeight: 800, lineHeight: 1.1, maxWidth: 1000 }}>{`${PITCH}.`}</div>
        <div style={{ fontSize: 34, opacity: 0.9 }}>Pagos de renta con CoDi, confirmados por el banco.</div>
      </div>
    ),
    size,
  );
}
