# Handoff: fix the design issues of the web app (`/app`)

## Update 2026-12-03 (second pass)

Done on this branch since the notes below:

- The page is its own scroller (`.ios-page`). Pinned actions render through a portal into `.bar-host`, outside it, and the page fades out under the tab bar and the main button with a CSS mask (`--pinned`). The mask paints nothing, so the glow stays untouched (gap 5). The pinned submit of a question step names its form (`form=`), since it now sits outside it.
- Received invite is a sheet like iOS; "Compartir mi puntaje" opens a sheet (name, then consent with "Acepto", then "Enlace listo"); "Enlaces" lists the links.
- "Lo que ve el banco" pushes the person's own report inside the app (route `report`; the sample with `sample: true`), tab bar visible.
- Puntaje has the trend chart (`score-chart.tsx`, from `score.mine` `history`, third month on, two points or more) and the 32 rhythm between sections.
- Payment day is a scroll-snap wheel (`Wheel` in `ui.tsx`, `--wheel-row-height`).
- Server errors show on the step whose answer caused them (`Question.errors`, `useAction().code`), and the flow goes back there.
- Rental detail, charge detail, Historial month, receipt and payment sheet wording and order follow iOS ("Por mes", month titles, "Renta de noviembre", receipt lines, grouped payment lines centered in the room left).
- Late dot stays on the first line when the detail wraps; 24 between lists, 8 above a list footer.

Decided 2026-12-03: the tab bar stays as on iOS (hidden on payment and question sheets, visible everywhere else), and the welcome copy for uninvited visitors stays word for word as on iOS ("Por ahora, solo con invitación." and the phone step's pointer to the demo). Every screen was checked against real demo data (commit 87ce11f).

Written 2026-12-03 for the next agent. Read this whole file before editing.

## The job

The product owner wants the signed-in web app at `/app` to match the iOS app's design system, and all remaining design issues fixed. The iOS app is the reference. Do not redesign it, and do not edit it.

The owner's feedback so far, in order:

1. "I don't think this is close to the iOS design system, please review the design system and refactor" (led to `c2e6f30`).
2. "fix the primary buttons width, it should match the toolbar always, and right now it has a "background-like property" which messed with the gradient, check for all of these types of instances" (led to `c973215`).
3. "The tab bar should be visible always doesn't it?" (see "Open question" below).

## Where things are

- Branch: `claude/project-thread-rysxt7`, pushed. No PR; do not open one or push elsewhere unless the owner asks.
- Reference: `docs/design-system.md` ("Main app: a calm ledger", "Layout: centered", "Simplicity rules", sections 1 to 7), then `ios/Rentacuenta/DesignSystem/*.swift` and `ios/Rentacuenta/Views/*.swift`. When the doc and the Swift code disagree, check the code.
- Web app: `web/app/app/` (`shell.tsx` tabs and route stack, `ui.tsx` components, `app.css` styles, one file per screen group). Tokens: the `body:has(.ios), .ios` block in `web/app/tokens.css`. Icons: `web/app/_components/sketch-icon.tsx`. Shared button and payment styles: `web/app/globals.css`.
- Read `web/AGENTS.md` before using Next.js APIs.

## Rules that must hold

- Every main button is exactly as wide as the floating tab bar (`--bar-width`), at every viewport width.
- Nothing behind a pinned button or bar paints a background, gradient or fade. The canvas glow shows through untouched. Only the tab bar capsule, round nav buttons and the add menu have their own fill.
- A custom property that uses `var(--bg)` must be declared in the `.ios` block, or it takes the gray web page color (this caused a smudge behind the welcome headline).
- Stylesheets other than `tokens.css` use tokens for spacing, radius, type size and color (`web/app/design-tokens.test.ts` enforces it).
- One primary action per screen, pinned at the bottom. One question per screen in forms.
- UI copy is Spanish and follows the iOS wording.

## Open question: tab bar visibility

Today the web hides the tab bar on the routes in `SHEETS` (`shell.tsx`): payment, the add and edit flows, declare, new CLABE and invite. This copies iOS, where those are sheets that cover the tab bar, while tabs and pushed screens keep it. The sign-in screens have no tab bar either.

The owner asked whether it should always be visible and has not decided. Ask before changing it. Two mismatches to fix either way:

- "Lo que ve el banco" (`puntaje.tsx`) opens `/r/ejemplo/` in a new browser tab: the app shell is gone, and it shows the sample, not the person's own report. iOS pushes `ReportPreviewView` with the tab bar visible.
- A received invite (route `received`) is a sheet on iOS but keeps the tab bar on the web.

## Known gaps

1. Puntaje has no score trend chart (iOS `ScoreTrendChart` in `ScoreParts.swift`).
2. "Lo que ve el banco" needs the person's own report preview (see above).
3. The payment day is a `select`, not a wheel.
4. Server errors in a question flow show only on the last step.
5. Rows scroll visibly behind the pinned button, with nothing between them. Any fix must respect the "no backing" rule.

## Not yet verified

Do a screen by screen comparison with iOS; the list above is not a full audit. These were never looked at in a browser, or only in part: tenant role screens (Tu renta, Pagar, a rental you pay), Historial and a month, receipt, received and sent invites, most question flows past the first step, payment states other than choose and waiting (QR, paid, failed, expired), Puntaje's empty and building states, share links, "Cómo se calcula", error and loading states.

## How to run and check

- Dev server: `npm run dev -- -p 3100` in `web/`, then http://localhost:3100/app/. One may already be running; the owner wants it left running.
- The demo backend limits sign-in codes to 5 per phone per hour. Do not hammer it. To see signed-in screens, replace `window.fetch` for `/rpc` in the page with fixed data (shapes in `web/lib/app-types.ts`; answer with `{"status":"success","value":...}`), then sign in through "Explorar como demo". A reload removes the replacement. Clear `localStorage` afterwards.
- Check at 375x812 and 1280x800, in light and dark.
- Before committing, in `web/`: `npx tsc --noEmit -p .`, `npx eslint .`, `npx vitest run` (191 tests passed at `c973215`).
- Do not commit the untracked files at the repo root and in `ios/`.

## Out of scope

`ios/`, `aws/` (including the sign-in code limit, which waits for the owner's own confirmation), and any deploy.
