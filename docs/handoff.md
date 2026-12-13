# rentacuenta: agent handoff

> **2026-12-02: the project moved to AWS (branch `aws`) for Pey's WordPress Bounty.** Convex and Vercel are gone on that branch. Read `docs/aws.md` first; sections below that mention Convex, Vercel or `CONVEX_URL` describe `main` before the move.

Written 2026-12-01 by the previous agent, for the next agent picking up this repo. Read all of it before touching anything. When this file disagrees with the code or git log, trust the code and git log, then fix this file.

Last commit when this was written: `59ffbc8` (iOS: no "+" on Inicio's navigation bar). `main` was clean and in sync with `origin/main`.

---

## 1. The project in one minute

- **What it is:** a rent app on CoDi® (Mexico's bank-to-bank request-to-pay), built on the Pey API. A landlord (arrendador) charges rent with a CoDi® push to the tenant's celular or a QR code. The tenant approves in her bank app, the money lands in the landlord's own CLABE, and every bank-confirmed month builds a 0-100 rent score the tenant can share with "un banco o una financiera". Pitch line: "Tu renta ya es tu historial crediticio."
- **Competition:** Hackatón Nacional 2026.
  - Registration closes **2026-12-10**. As of this writing, it is not confirmed that Roberto has registered. Ask him.
  - Submissions close **2026-12-12 23:59 Mexico City time**.
  - The submission needs a **public working production demo** (rule 6.3, rentacuenta.com) plus a **recorded demo video**. It is not a live stage presentation.
  - Code written before kickoff (2026-11-14) must be declared.
  - Judging weights: use of CoDi® and the API 30%, impact 25%, technical execution 15%, design 15%, originality 15%.
- **Owner:** Roberto Nevárez (robertonevarez@bittendevelopment.com, GitHub `robertonevarez`). He is the only human on the project.
- **Stack:** Convex backend (`convex/`), Next.js 16 web on Vercel (`web/`), and a SwiftUI iOS app (`ios/`, XcodeGen, logic in the `RentacuentaCore` Swift package). One app serves landlords and tenants, with no modes.

## 2. How Roberto works (follow this)

- **Communication:** short, direct, plain English. He usually accepts a clear recommendation, so give one. He is fast and hands-on. He wants written specs, not mockups, and sourced facts (link every market or legal claim).
- **Product language:** the UI is Mexican Spanish and mobile-first. The copy rules are in `docs/decisions.md`: "arrendador" (never "casero"), "renta" (never "contrato"), "celular", "la app de tu banco", "un banco o una financiera".
- **Design taste:** very picky. He wants minimal, simple native iOS patterns (Apple HIG, Liquid Glass, system containers). He prefers levels and hierarchy over columns. iOS is the design baseline and the web follows it. `docs/design-system.md` (version 37+) is the source of truth. Run `ios/scripts/check-design-tokens.sh` after any iOS UI change.
- **Testing on his phone:**
  - He tests on **his iPhone 11** (UDID `00008030-001D259C26F2202E`). Until now he has not used the Simulator for his own checks. The new demo plan (section 8) records the landlord app in the Simulator, which he proposed himself.
  - **Never change settings on his phone, and never take screenshots of the device.**
  - If an install says "Installed, but could not launch", the phone is locked. Tell him to unlock it and open the app.
- **Don't run the iOS UI tests** (memory: 8 GB Mac, and he asked). Run `swift test` on the core package and the device compile instead.
- **Git:** never change the git identity. Vercel's Hobby plan only deploys commits authored by `robertonevarez@bittendevelopment.com`, which is already configured. Commit on `main` directly and push. There are no PRs.
- **Usual loop:** delegate bigger work to a worker subagent (no commit). Then verify it yourself, commit, push, install on his phone if iOS changed, and report what you did and did not see.
- **Reporting:** report only what you observed. Say clearly what you could not check, for example "not checked on a phone".

## 3. Hard safety rules

- **Secrets never go in git, logs or chat:** `PEY_API_KEY`, `PEY_WEBHOOK_SECRET`, `PIN_PEPPER`, `APNS_PRIVATE_KEY`, and the App Store Connect key in `~/.appstoreconnect/`.
- **Don't run a bare `npx convex env list`.** It prints values, including the multi-line APNs private key (this happened once, on 2026-12-01). To list names only, use:
  `npx convex env list 2>/dev/null | grep -E '^[A-Z_]+=' | cut -d= -f1`
  Set the key with `npx convex env set APNS_PRIVATE_KEY -- "$(cat AuthKey_XXXX.p8)"` and never read it back.
- **Real money:** the guards in `convex/pey/guards.ts` cap live requests at $100, allow only 1 centavo while `PEY_ONE_CENTAVO_ONLY` is not `"false"`, and send pushes only to allow-listed phones. Never loosen these. Every live test is $0.01. Pey's test CLABE `012180015826225713` sends money to Pey's founder with no refund.
- **Never cut demo footage so a "Simular pago" tap looks like a real bank approval.** Label any simulated footage as simulated.
- Confirm with Roberto before anything outward-facing: emails to Pey, posting anywhere, App Store Connect changes, or pointing the production website at a different backend.

## 4. Repo map

Path: `/Users/robertonevarez/projects/rentacuenta`. GitHub: `robertonevarez/rentacuenta` (private), branch `main`.

| Path | What |
| --- | --- |
| `convex/` | Backend: schema, auth (phone + SMS code), units, tenants, leases, charges (rent and "Otros cobros"), payment attempts, Pey client (`pey/`: `live.ts`, `fake.ts`, `guards.ts`, `webhook.ts`, `signature.ts`), crons and jobs, score (`lib/score.ts`), share links, tenant links, invites, receipts, push notifications (`push.ts`, `apns.ts`, `lib/notifications.ts`), demo seed (`demo.ts`, `lib/demoCast.ts`), allow-list (`allowList.ts`), dev tools (`devtools.ts`). Tests are `*.test.ts` next to the code (vitest + convex-test). `convex/_generated` is committed, because Vercel needs it. |
| `web/` | Next.js 16, plain CSS. `/` landing, `/t/[token]` tenant page (live, can pay), `/r/[token]` lender report (with OG image), `/r/ejemplo` sample report (Ana at 83.0 Excelente), `/i/[token]` invite, `/privacidad`. |
| `ios/` | `project.yml` (XcodeGen; the `.xcodeproj` is git-ignored), `Rentacuenta/` (Views, DesignSystem, Backend, Fonts, Assets), `RentacuentaCore/` (models, view models, FakeAPI, tests), `Config/` (xcconfigs), `scripts/` (`install-device.sh`, `check-design-tokens.sh`, `sync-icons.sh`, `testflight.sh`). |
| `docs/decisions.md` | Product, stack, Pey and UX decisions. The "Open items" and "This Mac" sections at the bottom are **stale** (see section 10). |
| `docs/architecture.md` | The technical spec: data model, state machines, Pey calls, webhook, guards, crons, Avisos, auth, score, API shapes, deployment (section 11), testing (section 12), assumptions and risks (section 13). |
| `docs/design-system.md` | UI rules for iOS and web, versioned. |
| `docs/flows.md` | Screen-by-screen flows. |
| `docs/plan.md` | Milestones. The status lines for Otros cobros and Historial are **stale**: both are built, pushed and on the dev deployment. |
| `docs/demo.md` | Demo video script and recording checklist. Written 2026-11-20, **outdated** (see section 8). |
| `docs/competition.md` | Competitor and market research, with sources. |
| `docs/testing.md` | How agents test: Chrome via `scripts/chrome-testing.sh` + `agent-browser`, simulator seeds, push testing. |
| `docs/review-2026-11-20.md` | An earlier code review. |
| `ios/README.md` | iOS setup, tests, design system and install scripts. |

## 5. What is built (as of `59ffbc8`)

Everything below is committed and pushed. "On dev" means deployed to the dev Convex deployment `glorious-crab-447`.

- **Milestone 1, foundation:** phone + SMS code sign-in (static code `123456` in `SMS_MODE=static`), units, tenants, leases, CLABE registration with Pey (fake on dev), the 3-hourly bank account poll, the signed webhook, the money guards, and the iOS tab app (Inicio, Rentas, Puntaje, Cuenta).
- **Milestone 2, charging:** the midnight and 08:07 jobs, "Cobrar ahora" (push or QR) for landlords, "Pagar" for tenants, live updates when the webhook marks a charge paid, and PDF receipts.
- **Milestone 3, tenant and score:** the score with history and next step, share links to `/r`, tenant links to `/t`, declared payments ("Pagado · sin CoDi®"), and the tenant-invites-landlord flow (`/i`).
- **Otros cobros** (`389652c`): one-off charges (deposit, water, electricity, gas, maintenance, or a named one) through CoDi®, on iOS and the tenant web page. On dev.
- **Historial** (`8fd5aae`): the landlord's month-by-month history from Cobros (`charges.historyForLandlord`, `charges.listForLandlordMonth`, `hasHistory`). On dev.
- **Avisos** (`de1b947`): push notifications through APNs. The events are "Pago recibido", "Renta por vencer", "Renta atrasada" and "Nuevo cobro". Verified end to end on Roberto's iPhone 11 from dev: "Pago recibido — Jorge Ruiz pagó $1,235 de Agua." arrived, with APNs status `sent`. Dev has all `APNS_*` variables with `APNS_ENV=development`.
- **Design passes since then:** text buttons in the Action blue (`4c5bf4b`, `1a60b89`), destructive text buttons in red (`54fbd6f`), text tabs "Este mes" / "Historial" and "Pagos" / "Renta" with a blue underline (`518805e`…`27a04e0`), destructive confirmations as centered alerts (`9e4b542`), the "recu" app icon on iOS and the web (`5a450fd`), a haptics vocabulary (`f91b576`), and no "+" on Inicio's navigation bar (`59ffbc8`).
- **Web:** follows the iOS look: flat page, blue primary buttons, the drifting data backdrop on the hero, and serif figures. rentacuenta.com and rentacuenta.com/r/ejemplo load. The last check showed 83.0 Excelente.

Not built:

- Xcode Cloud (`ios/ci_scripts/` does not exist).
- A live SMS provider.
- Android (optional, needs Roberto's approval).

## 6. Environments

| | Dev | Prod |
| --- | --- | --- |
| Convex | `glorious-crab-447` (`.env.local` at the repo root: `CONVEX_DEPLOYMENT=dev:glorious-crab-447`) | `nautical-sparrow-601`: **exists but is empty**, with no env vars, functions or data. Never deployed. |
| Convex env | `APNS_BUNDLE_ID`, `APNS_ENV`, `APNS_KEY_ID`, `APNS_PRIVATE_KEY`, `APNS_TEAM_ID`, `APP_ENV`, `PEY_MODE` (fake), `PEY_ONE_CENTAVO_ONLY`, `PEY_PUSH_EXPIRATION_SECONDS`, `PEY_WEBHOOK_SECRET`, `PIN_PEPPER` | Needs: `APP_ENV=prod`, `PIN_PEPPER` (a new value, different from dev), `PEY_WEBHOOK_SECRET`, `PEY_MODE` (`live` once the key exists, `fake` until then), `PEY_API_KEY` (live only), `PEY_ONE_CENTAVO_ONLY=true`, `PEY_PUSH_EXPIRATION_SECONDS=600`, the `APNS_*` variables with `APNS_ENV` matching the iOS build (section 8), and optionally `SMS_MODE=static`. Full list: `docs/architecture.md` section 11. |
| Web | local `npm run dev -w web` on port 3100. `web/.env.example` points at dev. There is no `web/.env.local`. | Vercel project `rentacuenta`, root `web`, auto-deploys every push to `main`. `NEXT_PUBLIC_CONVEX_URL` is set in Vercel production but encrypted. **Which deployment it points at is unknown** (almost certainly dev, since prod is empty). Check with Roberto or the Vercel dashboard before changing it. |
| iOS | `ios/Config/Local.xcconfig` (git-ignored): `CONVEX_URL = https:/$()/glorious-crab-447.convex.cloud`. Debug uses it. | Release reads `Local.xcconfig`, then `ios/Config/Release.local.xcconfig` (git-ignored, **does not exist yet**). Until that file sets the prod URL, Release also talks to dev. |

- Phone numbers: the backend accepts 10 digits matching `^[2-9][0-9]{9}$` after stripping Mexican prefixes (`convex/lib/validation.ts`). A US 10-digit number passes this format, but this has not been tested end to end.
- In `SMS_MODE=static` no SMS is ever sent, and `123456` works for every phone.
- Pey has no sandbox. Live means real banks, at $0.01.
- One Pey key allows one webhook URL: `https://<deployment>.convex.site/pey/webhook`. With a single key, it belongs to prod and dev stays fake (`docs/architecture.md` section 11).
- The App Store Connect API key is at `~/.appstoreconnect/rentacuenta.env` (plus `private_keys/`). `install-device.sh` uses it for automatic signing, team `497964PB6L`, bundle `com.rentacuenta.app`.

## 7. Commands

Run from the repo root unless noted. Node 24.

**Checks (run before every commit that touches the area):**

```sh
npm test                    # vitest (convex) + web tests
npm run -s typecheck
npm run -s lint
(cd web && npx next build)
(cd ios/RentacuentaCore && swift test)
ios/scripts/check-design-tokens.sh
```

**iOS device compile** (no simulator, no UI tests):

```sh
cd ios && xcodegen generate --quiet && xcodebuild build-for-testing -project Rentacuenta.xcodeproj -scheme Rentacuenta -destination 'generic/platform=iOS' -derivedDataPath build/DerivedData-device > /tmp/rc-build.txt 2>&1
grep -E "TEST BUILD SUCCEEDED|error:" /tmp/rc-build.txt
```

**Install on Roberto's iPhone** (Debug, dev backend). The phone must be unlocked:

```sh
cd ios && ./scripts/install-device.sh 00008030-001D259C26F2202E > /tmp/rc-install.txt 2>&1
grep -E "0xE8|Launched|Install failed|Installed, but" /tmp/rc-install.txt
```

**Dev backend:**

```sh
npx convex dev --once                       # push functions and schema to dev
npx convex run demo:reset '{}'              # reset the demo cast (optional: "demoDate":"YYYY-MM-DD","anaPhone":"<10 digits>")
npx convex run demo:links '{}'              # Ana's /t and /r URLs
npx convex run push:sendTest '{"phone":"<10 digits>"}'   # dev only
npx convex run push:recent '{"userId":"<id>"}'
npx convex run allowList:add '{"phone":"<10 digits>","label":"..."}'   # add --prod for prod
```

**Web visual checks:**

- `docs/testing.md` says to use headless Chrome: run `scripts/chrome-testing.sh` with `fireAndForget`, then `agent-browser --cdp 9333 ...`.
- Recent sessions used the Safari MCP tools instead (`navigate_to_url`, `screenshot`, `set_viewport_size`, `evaluate_javascript`) against a production build:

```sh
cd web && npx next build && npx next start -p 3123    # run start with fireAndForget
lsof -tiTCP:3123 -sTCP:LISTEN | xargs kill            # stop it afterwards
```

- Screenshots go in `/tmp`, never in the repo.

**Commit and push** (message in a file, with the trailer):

```sh
git add <paths> && git commit -q -F /tmp/rc-msg.txt && git fetch -q && git rebase -q origin/main && git push -q origin HEAD:main
```

- Message style: a short subject like the recent log ("iOS: …", "Web: …", "Historial: …").
- Body line: `Co-authored-by: factory-droid[bot] <138933559+factory-droid[bot]@users.noreply.github.com>`.
- Vercel deploys the web automatically on push. Convex is never deployed by Vercel: run `npx convex dev --once` (dev) or `npx convex deploy` (prod) yourself.

**Demo cast on dev** (all sign in with code `123456`):

| Role | Name | Celular | Rental |
| --- | --- | --- | --- |
| Arrendador | Carlos Ramírez | 55 1111 0001 | collects 5 rentas |
| Tenant (star) | Ana López | 55 2222 0002 (seed default; `anaPhone` overrides) | Depto 3, $12,500 |
| Tenant | Luis Hernández | 55 3333 0003 | Depto 1 |
| Tenant | María Fernández | 55 3333 0004 | Depto 2 |
| Tenant | Jorge Ruiz | 55 3333 0005 | Casa Coyoacán |
| Tenant | Sofía Torres | 55 3333 0006 | Local 2 |

- Carlos's phone is fixed in the seed: `demo.seed` and `demo.reset` only take `demoDate` and `anaPhone`.
- Ana's score is 79.8 Bueno before the demo payment and 83.0 Excelente if she pays on the due date. A payment one day late gives 82.9, so the reset must run on recording day.
- On a live deployment, Ana's demo charge is stored as 1 centavo and shown as "$0.01 (demo)".

## 8. The demo: current direction (proposed, awaiting Roberto's go)

Most recent conversation (2026-11-26):

- Roberto **does not want to handle two phones** on camera. He wants the demo **driven from the Simulator**, while still using **real phone numbers and the real Pey API**.
- He has two numbers: a **Mexican one** and an **American one**.

The plan I proposed:

- **Carlos (landlord):** the iOS app in the **iOS Simulator**, screen-recorded on the Mac. The Mac is Apple silicon (arm64), with Xcode 27.2 and the iOS 27.2 Simulator runtime installed. On Apple silicon the Simulator can receive real APNs pushes, so "Pago recibido" should also appear there. **This is not tested yet.**
- **Ana (tenant):** her web page `/t/<token>` in Safari or a second Simulator, screen-recorded. It shows "Pagado" and the receipt live.
- **The bank approval is the one step that must happen on a real phone.** Bank apps don't run in the Simulator. Roberto approves the $0.01 CoDi® push in his bank app on his phone, for about 5 seconds, screen-recorded on the phone or filmed. That makes one phone, not two.
- **Ana = Roberto's Mexican number.** It must be the number registered for CoDi® in his bank app, because that's where the push goes. Pass it as `anaPhone` to `demo.reset` and add it to the prod allow-list.
- **Carlos = the American number**, used only to sign in. It needs no CoDi®. Open questions:
  - The seed hard-codes Carlos at `5511110001`, so using another number needs a small change: a `carlosPhone` argument to `demo.seed` / `demo.reset`, plus tests.
  - It's untested whether a US number passes the iOS phone input and the backend end to end.
  - Simple fallback: keep Carlos on `55 1111 0001`. Nobody sees his number on camera.
- **Payee CLABE:** Carlos's CLABE must be a different account from the one Roberto's bank app pays from. A bank may reject a CoDi® payment to the same account it comes from (**unverified**). If Pey has not authorized third-party accounts in writing, the payee is Roberto's own second account (`docs/decisions.md`, Pey fallback). His name may then show as the payee in the bank app, so decide whether to blur it.
- **Key shot:** a split screen of the Simulator recording (Carlos) and the phone recording (bank app). He taps approve on the phone, and seconds later Carlos's row turns "Pagado" in the Simulator. Sync the clips by their clocks or a clap. This replaces the old two-phone camera take (shot 6 in `docs/demo.md`).
- **Fallback if the Pey key never arrives:**
  - Record on fake Pey with "Simular pago", captioned "Pago simulado", and drop the bank-app shots (the "simulated cut" in `docs/demo.md`).
  - The public site should probably stay in fake mode either way: judges can't approve a CoDi® push without Roberto's number, but they can tap "Simular pago" and sign in with `123456`.
  - **This conflicts with "prod = live Pey"**, so decide it with Roberto. One option is a separate fake-mode deployment for the public demo. Another is live prod with a note for judges.

My last message asked "Should I start?". Roberto then asked for this handoff instead, so **the plan is not approved yet**. Confirm with him first.

### Steps once approved, in order

1. **Prod backend:**
   - `npx convex deploy` to `nautical-sparrow-601`.
   - Set the env vars from section 6. Generate a new `PIN_PEPPER` and webhook secret, and never print them.
   - Run `npx convex run --prod demo:seed '{}'`.
   - Run `npx convex run --prod allowList:add '{"phone":"<Mexican number>","label":"iPhone de Roberto (demo)"}'`.
   - Until the key arrives, run `PEY_MODE=fake`.
2. **APNs on prod:**
   - A Simulator build or a Debug device build has a **development** token.
   - A Release build (TestFlight or a Release direct install) has a **production** token.
   - Set prod's `APNS_ENV` to match whatever build records the demo. The backend keeps tokens of the other environment but doesn't send to them.
3. **iOS against prod:**
   - Create `ios/Config/Release.local.xcconfig` (git-ignored) with `CONVEX_URL = https:/$()/nautical-sparrow-601.convex.cloud`.
   - For the Simulator, build and run with that URL. One simulator at a time, and shut it down afterwards.
   - Test sign-in, a charge, "Cobrar ahora" and the push notification in the Simulator.
4. **Web against prod:** this is outward-facing, so confirm with Roberto first. Set Vercel production `NEXT_PUBLIC_CONVEX_URL` to `https://nautical-sparrow-601.convex.cloud` and redeploy. Check `/`, `/r/ejemplo`, `/t/<token>` and `/r/<token>` on rentacuenta.com.
5. **When the Pey key arrives:**
   - Set `PEY_API_KEY`, `PEY_MODE=live` and `PEY_WEBHOOK_SECRET` (Pey's) on prod.
   - Register the webhook URL `https://nautical-sparrow-601.convex.site/pey/webhook` with Pey.
   - Register the payee CLABE live and wait for ACTIVE (webhook, or the 3-hourly poll).
   - Then send a **$0.01 test push to the Mexican number** and confirm the webhook marks the charge paid.
6. **Rewrite `docs/demo.md`** for Simulator + one phone:
   - add Otros cobros, Historial, the text tabs, and the "Pago recibido" notification in the payment shot;
   - update the cast numbers and the score figures;
   - add the public-site mode decision and the honest-labeling rules.
7. **Recording prep (Dec 11):** a rehearsal, `demo:reset` with that day's date and `anaPhone`, a Focus that lets only the bank app through on the phone, a clean Simulator status bar (`xcrun simctl status_bar booted override ...`), a printed voice-over, and decisions on what to blur.

## 9. Other open work (smaller)

- **Wrong copy for extras:** `YA_PAGADO` always says "Esta renta ya está pagada.", even for Otros cobros (water, deposit…). Use a neutral or kind-aware message, such as "Este cobro ya está pagado." for extras. It lives in:
  - `web/lib/messages.ts:9` and its test;
  - `ios/RentacuentaCore/Sources/RentacuentaCore/Messages.swift:23`;
  - `PaymentTests.swift`, `Milestone3Tests.swift`;
  - `docs/architecture.md:761` and `docs/design-system.md` (Cobrar ahora sheet).
- **Stale docs:**
  - `docs/plan.md`: the Otros cobros and Historial "not yet on the dev deployment" lines are wrong. Avisos is not mentioned as done. Milestone 4 status is missing.
  - `docs/decisions.md` "Open items" and "This Mac": the Convex CLI login and the App Store Connect key are done (the key is in `~/.appstoreconnect/`). XcodeGen is installed. Free disk is now about 58 GB, not 104 GB.
- **Not yet checked by Roberto on his phone:** the CanvasSection lists, the Otros cobros flows, and Historial.
- **Unanswered design questions:** should the iOS eyebrows (small section labels) go? Is the 160px gap on desktop web OK?
- **Optional:**
  - Xcode Cloud. Needs the App Store Connect app record, plus `ios/ci_scripts/ci_post_clone.sh` to install XcodeGen and generate the project.
  - TestFlight via `ios/scripts/testflight.sh`. A direct install is enough for the demo.

## 10. Waiting on Roberto

| Item | Why it matters | Status at handoff |
| --- | --- | --- |
| Pey API key active | Real CoDi® pushes (30% of the score). Expected around 2026-11-27. | **Unknown, ask.** |
| Pey's answers (legal@pey.mx): third-party CLABEs in writing, the maximum push expiration, the restricted "inmuebles" activity, who can own the key | Whether Carlos can be anyone other than Roberto | Unknown |
| His Mexican number registered for CoDi® in his bank app, and a $0.01 push received | The approval shot | Not done |
| A second bank account for the payee CLABE | A payment to the same account may be rejected | Not decided |
| Hackathon registration | Hard deadline 2026-12-10 | **Unknown, ask.** |
| Approval of the plan in section 8, and the public-site mode (fake vs live) | Unblocks the prod deploy | Pending |
| Which deployment Vercel production points at, and approval to repoint it | The public demo | Unknown |

## 11. Gotchas

- **One build or simulator at a time.** The Mac has 8 GB of RAM.
- **`convex/_generated` must be committed** after a schema or function change (run `npx convex dev --once` to regenerate), or the Vercel build breaks.
- **The midnight job overwrites the stored "today".** The demo reset must run on recording day, Mexico City time.
- **Never use ports 5000, 7000 or 5432.** Web dev runs on 3100, Chrome CDP on 9333, and recent production previews on 3123.
- **The iOS fake backend** runs with the launch arguments `-useFakeBackend -fakeSeed empty|landlord|landlordWithLease|tenant|both|landlordHistory`. Without a `CONVEX_URL`, the app runs in demo mode in memory.
- **Avisos prompt:** never shown with the fake backend unless you pass `-showAvisosPrompt`. iOS remembers the permission answer per install, so delete and reinstall to see the prompt again.
- **"Simular pago"** appears on pending requests whenever `auth.me` returns `fakePey: true` (any fake-mode deployment, Debug or Release). On a live deployment it must not appear.
- **Pey sends no webhook for a rejected or expired push.** Attempts expire on a timer (600 s push, 600 s QR). Don't tap "Cobrar ahora" again while a request is pending: it resumes the same request.
- **Each live demo take costs $0.01** and needs a fresh `demo:reset` (same date) before the next take.
