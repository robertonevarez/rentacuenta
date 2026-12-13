import { encode } from "uqr";

/**
 * The CoDi® QR as an inline SVG. Always dark on white with a four-module quiet zone, in both color
 * schemes, because bank apps can't read an inverted code.
 */
export function QrCode({ value, label = "Código QR de CoDi®" }: { value: string; label?: string }) {
  const { data, size } = encode(value, { ecc: "M", border: 4 });
  let path = "";
  data.forEach((row, y) =>
    row.forEach((dark, x) => {
      if (dark) path += `M${x} ${y}h1v1h-1z`;
    }),
  );
  return (
    <svg className="qr-code" viewBox={`0 0 ${size} ${size}`} role="img" aria-label={label} shapeRendering="crispEdges">
      <rect width={size} height={size} fill="#ffffff" />
      <path d={path} fill="#000000" />
    </svg>
  );
}
