# rentacuenta: build plan

Written 2026-11-17 (day 4 of the build). Submissions close Sat 2026-12-12 at 23:59 Mexico City time. Hackathon registration closes 2026-12-10. The build ends 2026-12-10, which leaves two days for the backup video and the submission. Details live in `decisions.md` and `architecture.md`.

## Dependencies on Roberto

| Item | Needed by | Blocks |
| --- | --- | --- |
| Convex CLI login on this Mac | now | All backend work in the cloud. Local work can start without it. |
| Both iPhones connected to this Mac once by cable, with Developer Mode on | Nov 21 | The first direct install |
| App Store Connect app record for `com.rentacuenta.app`, plus the one-time Xcode Cloud setup in Xcode | Dec 1 | Xcode Cloud builds to TestFlight |
| Pey API key applied for, and the email sent | today | Every real payment |
| Pey API key active | Nov 27 | Live payment #1. Until then, Pey is simulated. |
| Both iPhones have CoDi® registered and receive a 0.01 push | as soon as the key is active | The live demo |
| Second Pey key (dev) | optional | Without it, live tests run against prod |
| Hackathon registration | Dec 10 | The submission |

## Milestones

### 1. Foundation (Nov 17-22)
- The npm workspace (`convex`, `web`), Node 24, typecheck, lint and test scripts.
- The Convex schema for all tables, and the dev deployment.
- Day-1 check: `crypto.subtle` works inside Convex mutations.
- Phone + PIN sign-up and login, with lockout and sessions (replaced on 2026-11-19 by phone + SMS code, with a static demo code).
- The landlord adds a CLABE, which registers it with Pey (simulated until the key arrives), and the 3-hourly status poll.
- Units, tenants and leases.
- The webhook endpoint with Standard Webhooks verification, simulated-Pey mode and the money-safety guards.
- iOS: the XcodeGen project, the `RentacuentaCore` package, login, the landlord "Cobros" screen and the screens to add a unit, tenant and lease.
- Web: the Next.js skeleton and the landing page, deployed to Vercel (rentacuenta.com if DNS is ready).
- The app installed directly on both iPhones from this Mac.

**Done when:** automated tests pass, an agent can sign up and add a tenant in the simulator, the webhook rejects unsigned requests on the cloud URL, and the directly installed app opens on a real iPhone.

**Status (2026-11-19): done, tagged `milestone-1`.** Beyond the list: phone + SMS code sign-in (static code 123456 until an SMS provider is chosen), one input per screen, the monochrome palette with Lora 500 headings, the animated welcome backdrop, and every common Mexican phone format accepted. Still open from this milestone: the latest web changes are not deployed to rentacuenta.com yet.

**Main app overhaul (2026-11-19, before milestone 2): done.** Tab bar (Inicio, Rentas, Cuenta for everyone; the landlord and tenant modes were dropped the same day for one home that stacks "Tu renta" over "Cobros", with `charges.listForTenant`), flat left-aligned ledger on Cobros with live-payment animation, one "Nueva renta" flow, Rentas tab and rental detail with a twelve-month strip (`charges.listForLease`), Cuenta tab with the CLABE. "Cobrar ahora" and "Compartir enlace" on the rental detail come with milestones 2 and 3. Puntaje became a fourth tab on 2026-11-21.

### 2. Charging (Nov 23-28)
- The daily jobs: midnight and 08:07, with charge creation, late marking, expiry and reminders.
- "Cobrar ahora" (push) for landlords, and "Pagar" (push to own phone or QR) for tenants. Each request first checks the CLABE with Pey and stops if it is no longer ACTIVE.
- The webhook marks charges paid, and the landlord's row turns green live.
- PDF receipts.
- **Live payment #1** (0.01 pesos), if the Pey key is active.

### 3. Tenant and score (Nov 29-Dec 4)
- iOS tenant side (in Inicio, Rentas and Cuenta; "Tu renta" with the next due date and history is done): "Pagar", score, share links (create and revoke).
- Web: the tenant page `/t/[token]` with live updates, and the lender report `/r/[token]` with link previews, plus `/r/ejemplo`.
- After a lease ends, the tenant can still pay charges due on or before the end date and keeps seeing the payment history.
- The rent score, declared payments, "Generar nuevo enlace", and the tenant-invites-landlord flow (`/i/[token]`).
- **Live payment #2.**

**Otros cobros (2026-11-24): built, not yet on the dev deployment.** One-off charges (deposit, water, electricity, gas, maintenance or a named one) on the backend (`charges.createExtra`, `charges.deleteExtra`, the `kind`, `category` and `label` fields), iOS (rental detail "Otros cobros" and "Nuevo cobro", Cobros totals, "Eliminar cobro", the tenant's rows in Inicio and the rental detail, receipts) and the web tenant page. The schema change needs `npm run dev` once to reach `glorious-crab-447`. Not checked yet in the simulator, in a browser or on a phone.

**Historial (2026-11-24): built, not yet on the dev deployment.** The landlord's month history from Cobros: `charges.historyForLandlord`, `charges.listForLandlordMonth` and `hasHistory` on `charges.listForLandlord` (no schema change; the functions need `npm run dev` once to reach `glorious-crab-447`), iOS (the "Historial" row, Historial and the month detail, which shares Cobros' ledger through `MonthLedger` and `MonthLedgerSections`) and the fake seed `landlordHistory`. Not checked yet in the simulator or on a phone.

### 3b. Xcode Cloud (once the app record exists, by Dec 4)
- A `ci_scripts/ci_post_clone.sh` that installs XcodeGen and generates the project.
- An Xcode Cloud workflow that builds `main` and delivers to TestFlight.

### 4. Demo ready (Dec 5-10)
- The demo seed (Ana López, $12,500 rent, 79.8 going to 83.0) and the demo reset.
- The privacy notice (LFPDPPP draft) and the final landing page.
- Deploy to prod, with the Pey webhook pointed at prod. The final build through Xcode Cloud and TestFlight (or a direct install if Xcode Cloud isn't ready).
- A full rehearsal of the 2-minute script.
- **Live payment #3** on prod.
- Dec 11-12: Roberto records the backup video and submits.

### 5. Android (optional)
Only if Roberto approves it after milestone 4 passes.

## How each milestone is checked
1. Automated: `npm run typecheck`, `npm run lint` and `npm test` (Convex and web), plus `swift test` on `RentacuentaCore` and the iOS build with its UI tests, run one at a time.
2. Validator agents walk through the milestone in the simulator (AXe) and in a browser (agent-browser).
3. Roberto approves one live 0.01 peso payment at the end of milestones 2, 3 and 4.
