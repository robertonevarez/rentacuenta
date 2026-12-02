/**
 * The app's sketchyicons glyphs (ios/Rentacuenta/Assets.xcassets/Icons, from @sketchyicons/static
 * 0.5.0, Lucide shapes with a hand-drawn line; see ios/ThirdPartyNotices/sketchyicons.txt). Inline so
 * the stroke follows the text color in light and dark mode, where the iOS assets are black templates.
 */
const GLYPHS = {
  house: [
    "M14.58 21.07Q15.92 17 14.83 12.96C15.04 12.75 14.65 12.16 14.07 11.86Q12 11.27 10.34 11.66C9.75 12.46 9.37 12.9 9.26 12.71Q8.49 17 9.26 21.6",
    "M2.79 10.12C2.81 9.67 3.49 9.08 3.97 8.33Q7.28 5.56 10.25 2.21C11.61 2.01 12.04 1.1 13.74 2.24Q17.05 5.16 20.62 8.19C20.96 8.62 21.36 9.36 21.4 9.7Q21.65 14.5 20.91 19.29C21.28 20.08 20.58 20.86 18.96 20.91Q12 22.51 5.31 21.21C4.58 20.37 3.2 20.15 3.58 19.12Q2.48 14.5 2.73 9.97",
  ],
  "building-2": [
    "M9.89 11.98Q12 11.79 14.02 12.02",
    "M10.04 8.01Q12 7.73 13.94 8.04",
    "M13.95 21.43Q13.6 19.5 14.18 18.05C13.65 17.54 12.79 15.62 12.28 15.87C10.96 15.96 10.05 16.73 9.99 18.32Q10.1 19.5 10.57 21.29",
    "M5.76 10.2Q5 9.72 4.16 9.67C3.05 9.86 2.02 11.28 1.64 12.59Q3.2 15.5 1.93 18.53C2.04 19.78 3.31 21.25 3.47 20.59Q12 21.32 19.95 20.91C20.76 20.58 21.87 19.78 22.25 19.23Q21.28 14 21.53 9.39C21.8 7.76 21.31 7.25 20.44 7.11Q19 7.58 18.43 7.48",
    "M6.25 21.02Q4.88 13 6.26 4.73C5.9 4.57 7.57 2.87 8.6 2.91Q12 3.04 15.95 2.92C17.48 3.22 17.8 4.39 18.01 5.56Q19.3 13 17.97 21.29",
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
