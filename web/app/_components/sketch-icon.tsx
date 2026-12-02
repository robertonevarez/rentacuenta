/**
 * The app's sketchyicons glyphs (ios/Rentacuenta/Assets.xcassets/Icons, from @sketchyicons/static
 * 0.5.0, Lucide shapes with a hand-drawn line; see ios/ThirdPartyNotices/sketchyicons.txt). Inline so
 * the stroke follows the text color in light and dark mode, where the iOS assets are black templates.
 */
const GLYPHS = {
  smartphone: [
    "M7.58 2.34Q12 1.57 17.09 2.19C18.4 1.84 18.85 2.35 18.74 4.16Q18.88 12 19.36 19.73C19.33 21.31 18.13 22.3 17.28 21.66Q12 20.8 6.9 22.03C5.94 22.11 5.05 21.11 5.18 20.44Q6.71 12 4.59 3.45C5.73 3 5.48 1.8 6.77 2.33Q6.91 2.21 6.59 1.53",
    "M12 18.01Q12.01 18 12.01 18",
  ],
  landmark: [
    "M10.09 17.81Q10.39 14.5 10 11.01",
    "M11.05 2C12.05 1.93 12.06 1.7 12.71 2.44Q17.31 3.09 20.85 5.94C20.95 6.05 21.16 6.18 21 6.52C21.04 6.75 20.69 6.99 20.63 7.06Q12 6.38 3.41 7.12C3.34 7.13 2.94 6.98 2.88 6.72C2.93 6.45 2.97 6.08 3.39 5.91Q6.69 3.09 11.03 2.4",
    "M14.18 18.2Q13.44 14.5 13.92 11.1",
    "M17.99 17.89Q18.72 14.5 18.15 11.03",
    "M3.1 21.98Q12 23.06 21.05 21.86",
    "M5.88 18.08Q6.44 14.5 6.18 11.2",
  ],
} as const;

export function SketchIcon({ name }: { name: keyof typeof GLYPHS }) {
  return (
    <svg
      className={`sketch-icon sketch-icon-${name}`}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth={2}
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
      focusable="false"
    >
      {GLYPHS[name].map((d) => (
        <path key={d} d={d} />
      ))}
    </svg>
  );
}
