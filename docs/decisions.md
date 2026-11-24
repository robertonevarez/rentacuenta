# rentacuenta: decisions and open items

Rebuilt on 2026-11-17 from the earlier planning transcript. The original research folder is lost. Today is day 4 of the build: kickoff was 2026-11-14 and submissions close 2026-12-12 at 23:59 Mexico City time.

## Product
- A two-sided rent app on CoDi, using the Pey API. Tenants get a bank-confirmed rent history and a 0-100 rent score they can share with lenders, with their consent. Landlords get rent straight to their own CLABE, plus light property management.
- Either side can start: a landlord adds tenants, or a tenant invites their landlord by phone.
- Pitch on proof of payment, not on fees. Lending, credit bureau reporting and the down payment plan are pitch only.
- Pitch line: "Tu renta ya es tu historial crediticio."
- The UI is in Spanish, mobile-first and usable with one thumb. Written specs only, no mockups. Market facts must be researched online, with sources.

## Hackathon
- Submission is a public working demo link.
- The demo is a recorded video (VOD) sent with the submission, not a live stage presentation (decided 2026-11-20). Script and recording checklist in docs/demo.md.
- Judging weights: use of CoDi and the API 30%, impact 25%, technical execution 15%, design 15%, originality 15%.
- Registration closes 2026-12-10.
- Rule 6.3 requires a working production demo.
- Code written before kickoff must be declared.

## Stack
- **Convex** is the source of truth. It holds the data and runs the daily jobs, the Pey calls, the signed webhook (Standard Webhooks) and the score.
- There are two Convex deployments, dev and prod. Each gets its own Pey API key and webhook URL, if Pey allows two keys.
- **iOS app** in SwiftUI with the Convex Swift client. It is one app for landlords and tenants, with no modes to switch (decided 2026-11-19). The project is generated with XcodeGen, and the logic lives in a `RentacuentaCore` Swift package. It reaches the demo iPhones by direct install from this Mac (development signing, valid up to a year). Xcode Cloud building to TestFlight is added later, once Roberto creates the App Store Connect app record (decided 2026-11-17).
- Both demo phones are iPhones.
- **Web** in Next.js on Vercel, with plain CSS, rendered on the server:
  - the tenant page (`/t/<token>`);
  - the lender report (`/r/<token>`, with link previews);
  - the landing page for judges, with a sample report at `/r/ejemplo` showing Ana López at 83.0 Excelente.
- **Android** in Kotlin is an optional fifth milestone, only with explicit approval.
- **Repo:** private GitHub repo `rentacuenta`, with the folders `/convex`, `/web` and `/ios`.
- **Domain:** Roberto owns rentacuenta.com. The iOS bundle ID is `com.rentacuenta.app`, with iOS 26 as the minimum (raised from 18 for Liquid Glass).
- **Confirmed 2026-11-17:** a charge shows "Atrasado" only after the 3-day grace; the score covers all of a tenant's leases across landlords; the lender report shows the tenant's full name and no address.
- **Tooling:**
  - Node 24 LTS for the project.
  - The local web dev server runs on port 3100.
  - Ports 5000, 7000 and 5432 are off-limits.
  - Only one iOS simulator and one build run at a time.

## Pey integration
- Collect only; Pey has no payouts. The app never holds funds.
- Each landlord's CLABE is registered with Register Bank Account, and every charge uses that landlord's `bankAccountId`.
- **Fallback:** if Pey hasn't authorized third-party accounts in writing by demo day, Roberto, who owns the API key, is the demo landlord with his own CLABE. The code is the same either way.
- Payment links are dropped, because they can't route money to a landlord. Only CoDi push and QR are used.
- No webhook fires when a push is rejected or expires, so attempts are marked expired based on time.
- The bank-account webhook fires only when an account becomes active. Pending accounts are checked every 3 hours to catch errors, and so are live ACTIVE accounts that active leases pay into, because Pey sends nothing when a working CLABE falls to ERROR (fake accounts never fall, so they are skipped). The account is also checked with Pey right before every payment request (decided 2026-11-20), so a CLABE that fell between polls stops the request and the landlord sees "CoDi no aceptó esta CLABE." instead of the tenant getting a request that cannot be paid.
- Amounts are sent to Pey in pesos. Convex stores whole centavos.
- **Money safety:**
  - The backend refuses any request over $100 MXN.
  - Agent tests and checkpoint payments are always 0.01 pesos.
  - Pey's test CLABE is limited to 0.01 pesos.
  - Pushes go only to an allow-list of phone numbers. An empty list means nothing is sent.
  - Pey runs in fake mode on dev by default, with signed simulated webhooks.
  - **Fake requests skip the real-money rules (decided 2026-11-20):** fake Pey cannot move money, and on dev every rent is real-sized (for example $12,500), so the $100 cap, the test-CLABE 0.01 rule, one-centavo mode and the push allow-list apply only to requests that go to live Pey (the lease's bank account was registered live). An invalid amount, a paid charge, an account that is not ACTIVE or not the landlord's, and a request already pending are refused in both modes.
- Secrets live only in Convex environment variables and in git-ignored `.env.local` files.

## Flows and rules
- **Midnight (Mexico City):**
  - create this month's charges;
  - mark late charges;
  - expire old payment requests;
  - store today's date for every screen to use.
- **08:07:** send a push on the due day, and a reminder push 3 days later.
- **Paying:**
  - The landlord can tap "Cobrar ahora" to send a push.
  - The tenant can tap "Pagar" to send a push to their own phone or show a QR code.
  - A QR code expires after 10 minutes.
  - **Where the QR shows (decided 2026-11-20, replacing "the tenant can show a QR" above):** a CoDi QR is paid by scanning it with a bank app, so a QR on the payer's own screen is useless. The landlord's "Cobrar ahora" offers "Enviar a su celular" (push) or "Mostrar código QR" (shown on the landlord's phone, in person). The tenant's "Pagar" in the iOS app is a push to their own celular only. The tenant web page `/t/<token>` gets a QR in milestone 3.
  - **Simular pago (decided 2026-11-20):** while the backend runs fake Pey, the iOS app shows a "Simular pago" button on pending requests. `auth.me` tells the app with `fakePey`.
- **Charge statuses:** scheduled, sent, paid, late and expired. Each attempt is tracked separately.
- **Ending a lease (decided 2026-11-20):** an end date in the future keeps the lease active until the midnight after it, so the months up to the end are still charged; untouched charges due after the end are removed. The lease's tenant link is revoked only when the lease actually ends. After it ends, the tenant can still pay charges due on or before the end date and still sees the payment history (milestone 3), and those charges are never marked late.
- **Otros cobros (decided 2026-11-24 by the product owner):** a landlord can add one-off charges to an active rental from its detail ("Nuevo cobro"): Depósito, Mantenimiento, Agua, Luz, Gas, or Otro with a name of up to 24 characters, an amount up to $1,000,000 and a due date (today by default, within a year either way, not after the rental's end). Each has its own numRef, CoDi concept ("Agua nov 2026 Depto 3") and receipt ("Depósito en garantía" for a deposit, else its name, instead of the month), and reads Pendiente, Atrasado (after the same 3 days of grace) or Pagado. Extras never count toward the score, the lender report or the twelve-month strip, never get the 08:07 pushes and never change the one-rent-charge-per-month rule. Cobros counts this month's extras in its totals and bar. The tenant pays each from its own row in the app and on `/t/<token>`; the pinned "Pagar" stays the earliest unpaid rent. An unpaid extra with no request in flight can be deleted ("Eliminar cobro"); paid ones can't. After "Crear cobro" the sheet closes instead of opening "Cobrar ahora": many extras are created ahead of their due date, and the new row is one tap from "Cobrar ahora". The demo seed adds Ana's paid deposit in her lease's first month. Out of scope: recurring extras, splitting, late fees, refunds and extras created by the tenant.
- **Historial (decided 2026-11-24 by the product owner):** a landlord can look back at what they collected, month by month and per year, from a "Historial" row in Cobros (Inicio) after the month's sections, shown once they have a charge in an earlier month (also when every rental ended). Historial shows the current year's total ("Cobrado en 2026", the amount, "de $X" for everything due in the year's months so far), then one row per month with charges through the current one, newest first ("Octubre 2026", the collected amount, "3 de 3 pagadas" or "2 de 3 pagadas · 1 atrasada"), grouped under year labels only when the history spans more than one year. A month opens its detail, the same ledger as Cobros for that month (the total "cobrado de $X" with its bar, "Sin pagar" for a month that is over, "Pagado"), and each charge opens its charge detail. A charge belongs to a month by the month the charge was due (its period), the same rule as Cobros, so a month adds up to what Cobros showed then; an October charge paid in November stays in October. Amounts count CoDi payments and payments marked paid without CoDi, rent and "Otros cobros" alike. Charges of ended rentals and of tenants that are gone stay in; rentals the landlord pays as a tenant never appear (only what they collect). A month detail never adds Cobros' earlier unpaid months. Out of scope: charts, export or PDF, taxes, filters and the web.
- **Duplicate payments:** a QR paid twice, or a payment for a charge already paid, is recorded but not shown in the app.

## Rent score (0-100, explainable)
- On-time rate: 40 points. A month counts as on time if paid by the due day plus 3 days of grace.
- Length of history: 30 points, for up to 24 months.
- Current streak: 20 points, for up to 12 months.
- Average days late: 10 points, full at 0 days and zero at 15 days or more.
- A month counts once it's paid, or once the grace period ends unpaid, whichever comes first.
- Tiers: 80 and up is Excelente, 60 to 79 is Bueno. Below 60, or under 3 months of history, is En construcción.
- Only CoDi-confirmed payments count. Payments the landlord declares by hand are shown as "Pagado · sin CoDi" and are excluded.
- **Demo:** the seeded history gives 79.8 Bueno. The live payment brings it to 83.0 Excelente.
- Seeded data is flagged as seeded.

## Auth and privacy
- **Login (2026-11-19):** phone number plus a 6-digit code by SMS, one flow for new and returning people (phone, code, and a name only for a new phone). This replaces phone plus PIN. Codes last 10 minutes, 5 wrong tries burn a code, and a phone can get 5 codes an hour. Sessions last 180 days.
- **SMS for the demo:** real SMS is the production intent, but no provider is wired up yet. The demo runs in static mode: no SMS is sent, the code is always `123456` (`SMS_STATIC_CODE`), and the app does not mention it: the app reads like production, and the code is given outside the app (rentacuenta.com and the hackathon submission) (decided 2026-11-19). Anyone who knows a phone number can sign in as that person in this mode, so it is for the demo only; with `APP_ENV=prod` the backend always uses live mode and refuses the static code.
- **Welcome and the demo picker (2026-11-21, requested by the product owner):** Welcome has "Empezar" (primary, the one flow for new and returning people, unchanged) and "Iniciar sesión" (secondary: phone and code only; a celular without an account gets "No hay una cuenta con este celular." and "Crear cuenta", which opens Empezar with it). While SMS runs in static mode, "Iniciar sesión" first lists the seeded demo cast ("¿Con qué cuenta entras?") and signs a tapped account in with one tap, so the demo needs no typing. This relaxes "the app does not mention the code" for the demo only: the code itself is still never shown, and with live SMS or in prod the list is empty and the screen reads like production.
- **Private links:**
  - the tenant web link, which the landlord can reset with "Generar nuevo enlace";
  - the lender share link, which expires in 30 days and can be revoked;
  - the landlord invite link.
- **Privacy:**
  - Landlords never see the tenant's score.
  - The lender report leaves out phone numbers, landlord details and declared payments.
  - The tenant consents each time they share.
  - Receipts say they are not an official tax invoice (CFDI).
  - The privacy notice follows LFPDPPP and needs a lawyer before any real use.

## UX
- Fully native iOS following Apple's Human Interface Guidelines, with the system's Liquid Glass look (decided 2026-11-19). Apple's List, Form, buttons, toolbars and sheets own margins, insets, corners and glass; our design system covers only custom views (status text, rent row content), colors and type roles. The minimum iOS version is 26.
- The look is neutral monochrome, black ink on white/neutral gray (decided 2026-11-19, replacing the warm ivory palette, which had replaced añil `#3D35B5` the same day): no hue outside status (R = G = B), near-black canvas with dark gray rows in dark mode, ink primary buttons with white text (inverted in dark mode), and status as the only color. Layout and type are still inspired by the Claude apps. Display type is the Lora serif and everything else is Allo, both under the SIL OFL, on iOS and the web. Inspired by, not copied: no Anthropic logos, marks, fonts or accent color.
- Centered and simple (decided 2026-11-19): sign-in, question flows and empty states are centered; native list rows stay leading-aligned. One primary action per screen, no repeated labels, one-line helper text. The web is one centered 38rem column. Every button is Allo medium (500). Rules and sources in docs/design-system.md ("Layout: centered", "Simplicity rules").
- Status is always said in words, never by color alone: on Cobros by the section and detail line ("Por cobrar", "3 días tarde", "Pagado"), elsewhere as a colored word at the start of the line under a row's title (badges were removed on 2026-11-22).
- Every empty state uses the Inicio choices layout (decided 2026-11-19): a left-aligned serif title, one sentence, and the ways forward as rows with a chevron, on the flat canvas (`EmptyState`). No centered `ContentUnavailableView`.
- One surface (decided 2026-11-20): every iOS screen, including sign-in, the question flows and sheets, sits on the white canvas (near-black in dark mode); the gray grouped background is gone from iOS (it stays on the web page). A question's field is a rounded row in the quiet fill color. Loading, close buttons, help text and a sheet's bottom primary action each have one shared component, and the design check enforces the first two.
- Icons are sketchyicons (decided 2026-11-19): every icon the app draws is a hand-drawn glyph from `@sketchyicons/static` (Lucide shapes, MIT/ISC), vendored into the asset catalog by `ios/scripts/sync-icons.sh`. No SF Symbols in our code; the design check fails on them. Only icons the system draws itself (back chevron, sheet close) stay SF Symbols. Details in docs/design-system.md ("Icons").
- One home, no modes (decided 2026-11-19, replacing the landlord and tenant modes of the overhaul below): the same tabs for everyone, now four: Inicio, Rentas, Puntaje and Cuenta (three until Puntaje was added on 2026-11-21, below). Inicio stacks "Tu renta" (rents you pay) above "Cobros" (rents you collect), each only when it applies; someone with neither picks "Cobro una renta" or "Pago una renta" (the landlord adds you with your celular, or you invite them). Rentas lists both kinds and opens the same detail screen. Cuenta shows the CLABE only to someone who collects. `auth.setMode` and `users.lastMode` are gone (the field stays in the schema, unused, for old rows); tenants read their rentals with `charges.listForTenant`.
- Puntaje tab (decided 2026-11-21 by the product owner): a fourth tab, "Puntaje" (icon `chart-line`), between Rentas and Cuenta, for everyone, because the score is the app's selling point. Inicio's "Tu puntaje" row stays as a shortcut that shows the number and switches to the tab. Someone who pays no rent (a landlord, or nobody yet) sees what the score is, how it is calculated and the sample report from `reports.sample` (Ana López, 83.0 Excelente), with "Pago una renta" (opens "Invitar a mi arrendador"); it should also read well when a landlord shows it to tenants. A tenant with rentals but no counted month sees "Tu puntaje está en construcción", "Tu primer mes cuenta cuando pagues a tiempo con CoDi." and when the next rent is due. A tenant with a score sees, top to bottom: the score with "Verificado con CoDi" and the months counted; "Cómo subir", one next step computed on the backend by re-running the score with the next month paid on time ("Paga hoy para llegar a 83.0.", "Pasarías a Excelente.") and unpaid past grace ("Si no pagas a más tardar el 24 nov, bajaría a 59.1."); "Cómo ha cambiado", the score month by month (Swift Charts, hidden under two points); "Compartir con un banco o una financiera" as the page's one primary button, with the active links listed under it and "Ver todos" when older ones exist; "Ver lo que ve el banco", an in-app preview of the lender report in the report's formal "usted" that says nothing is shared until a link is created (the same screen shows the sample); then how it is calculated and the months.
- Puntaje redesign (decided 2026-11-21 by the product owner, after testing the first version; supersedes the page layout above): the tab is a moment, not a document. Each state opens with a centered hero (the second centered exception after the payment sheets): the score in Lora with its tier, a thin bar to the next tier ("A 3.2 de Excelente"; months toward 3 while there are fewer), and "Verificado con CoDi · 12 meses". Under it one positive next step ("Paga hoy y llegas a 83.0, Excelente"); the cost of a missed payment ("bajaría a 59.1") is no longer shown, though `score.mine` still returns it. The chart starts at the third counted month with one line and no threshold lines. "Lo que ve el banco", "Cómo se calcula" (its own screen) and "Enlaces" are plain rows; the months moved to the report preview only; "Compartir con un banco o una financiera" is pinned at the bottom. Design in docs/design-system.md version 12.
- Puntaje gauge (decided 2026-11-21 by the product owner, polishing the redesign above): a half-circle gauge over the whole 0–100 range with ticks and the words Bueno and Excelente at 60 and 80 replaces the thin bar to the next tier; it fills and counts up the first time a score shows in a session and animates on a change, with the success haptic on a rise (none with Reduce Motion); the chart gets a soft ink fade, its latest score labeled and a "Cómo ha cambiado" label. Design in docs/design-system.md version 13.
- Number-first Puntaje hero (decided 2026-11-21 by the product owner, following Credit Karma and Score Nu): the gauge is removed, the large number leads the tier and one next-step line, the hero footnote is removed except for sample attribution, and the "Cómo ha cambiado" chart stays as its own left-aligned section. Design in docs/design-system.md version 15.
- No instructions on the Puntaje hero (decided 2026-11-21 by the product owner, replacing the next step of the redesign above): credit apps (Credit Karma, Score Nu) show the number and its level, not "pay by this date and reach this score", so the hero is the score (Lora 64, down from 88), "de 100" and the tier. The next-step line and the line toward the next tier are gone; before the first counted month the hero keeps only "Faltan 3 meses para tu primer nivel". `score.mine` still returns `nextStep`. Design in docs/design-system.md version 16.
- Primary buttons within thumb reach (decided 2026-11-21 by the product owner): every primary button sits in the bottom bar (`bottomAction` in sheets and flows, `tabBottomAction` on screens shown with the tab bar), never inline in scrolling content, one per screen; secondary buttons may stay inline. Inicio, the rental detail and the month's detail moved theirs there; Inicio pins Cobros setup's next step first, then "Nueva renta" when every rental ended, then "Pagar" when exactly one rent is due. `ios/scripts/check-design-tokens.sh` fails on a primary button outside the bottom bar (Welcome, a fixed screen whose button already sits at the bottom edge, is the one exception). Puntaje's pinned button reads "Compartir mi puntaje" (it was "Compartir con un banco o una financiera", which stays the title of the links screen). Design in docs/design-system.md version 17.
- Tight serif score number (decided 2026-11-21 by the product owner, after trying Allo for it): the Puntaje score stays Lora 64 with proportional figures instead of tabular digits, and a slight negative tracking (-1.6 pt, about -2.5%) so the numerals sit together. Design in docs/design-system.md version 18.
- Left-aligned Puntaje (decided 2026-11-21 by the product owner, replacing the centered score moment): the tab is left-aligned like Cobros, so the payment sheets are again the only centered moment in the signed-in app. The score reads "79.8/100" on one line ("/100" in Allo `body`, secondary, on the number's baseline, replacing the "de 100" line under the number; a Lora "/100" was tried first and its slanted slash looked off, and "79.8 de 100" read less cleanly), the tier sits under it in `headline`, and every section break is 32 (the hero-to-chart break was 48). Design in docs/design-system.md version 19.
- No score on Inicio (decided 2026-11-22 by the product owner, replacing the "Tu puntaje" shortcut of the Puntaje tab decision above): Inicio is about this month's rent, and the score has its own tab, so the row is gone and Inicio no longer subscribes to `score.mine`. A tenant whose rentals all ended and who owes nothing sees "Cobro una renta" and "Pago una renta" again (the row used to keep them on the home); their history stays in Rentas and Puntaje.
- Beveled buttons and badges (decided 2026-11-22 by the product owner): primary and secondary buttons and status badges get a quiet bevel (a light hairline at the top, a dark one at the bottom). The buttons keep Liquid Glass, rebuilt on `glassEffect` so the bevel moves with the glass, instead of the system `.glassProminent`/`.glass` styles; solid custom buttons were the alternative and were not chosen. Design in docs/design-system.md version 20.
- Ultramarine primary buttons (decided 2026-11-22 by the product owner): primary buttons on iOS are glass tinted ultramarine (`Primary`, #2B3FD6, #4F62EE in dark mode) with white labels; everything else stays monochrome, including text, links, toggles, the tab bar and the score chart. Blue-violet was picked because it stays clear of the green, amber and red of status. The web keeps ink buttons until the product owner approves the color on the phone. The bevel is also stronger (white at 50%, black at 22%). Design in docs/design-system.md version 21.
- Peach instead of ultramarine (decided 2026-11-22 by the product owner, the same day): ultramarine looked generic, so primary buttons are peach (`Primary`, #FFB48F, #F5A47F in dark mode, near Pantone Peach Fuzz) with dark ink labels (`OnPrimary` #171717, about 10:1; white text would fail at about 1.7:1). It sits near the amber and red of status in hue, but status is always a small pale badge with a word, never a large button.
- Deep peach with white labels (decided 2026-11-22 by the product owner, the same day): to keep white button text, the peach is darkened to #BA4F38 in both schemes, 4.9:1 with white (`OnPrimary` back to #FFFFFF); the light peach needed dark labels.
- Cyan (decided 2026-11-22 by the product owner, the same day, trying another hue): primary buttons are deep cyan, #0A7C94 in both schemes, 4.9:1 with white labels. It is bluer than the green of `paid` and far from the amber and red, so it does not read as a status.
- Lime (decided 2026-11-22 by the product owner, the same day; an electric cyan with a glow was tried and reverted): primary buttons are lime, #C6F432 in both schemes, with dark ink labels (`OnPrimary` #171717, about 14:1), since white on lime is about 1.3:1 and a green dark enough for white text turns olive and reads like the `paid` status.
- Emerald (decided 2026-11-22 by the product owner, the same day, wanting a green that keeps white text): primary buttons are emerald, #047857 in both schemes, 5.5:1 with white labels (`OnPrimary` back to #FFFFFF). Chosen over a vivid green (#12823A) and jade (#0F766E) because it leans blue, away from the yellowish forest green of the `paid` badge, so a green "Pagar" reads less like "already paid". (Superseded 2026-11-23 by system blue.)
- The web matches the iOS app (decided 2026-11-22 by the product owner): the iOS app is the baseline for the web's type, spacing, alignment, row anatomy and information density. Type roles on phones are the iOS point sizes (the larger `clamp()` headings are gone; only the display and title roles step up from 720 px), the rhythm is 4–8 inside a group and 32 between the blocks of a page, rows follow `LedgerRow`, `StatusRow` and `LabeledContent` (levels with a hairline between rows, never a grid of columns), the score reads "83.0/100" like `ScoreHero`, and copy is as short as the iOS copy for the same thing, keeping the Buró note, the sources and the privacy lines. Everything is left-aligned like the signed-in app, except the landing hero, which stays centered as the web's Welcome, and the tenant's charge, which is the payment sheet's centered moment. Design in docs/design-system.md version 30.
- No glow and muted secondary buttons on the web (decided 2026-11-22 by the product owner): the emerald gradient under the hero is gone, and secondary buttons are muted, the quiet `fill` with ink text and no ink border, so the primary is the only strong button on a page. Where the cards were, hairline separators frame each block above and below (and sit between the two "Cómo funciona" topics), so the content keeps its grouping without boxes; the breaks between page sections stay rule-free. iOS keeps its canvas glow and clear glass buttons for now.
- No eyebrows and no section borders on the web (decided 2026-11-22 by the product owner, after "No cards on the web"): the small uppercase labels over headings and samples go away, and so do the rules between page sections, under the header, over the footer, between the "Cómo funciona" blocks and between the report's parts. Spacing and headings set the parts apart; hairlines stay only between rows of a list (sample Cobros rows, report months, figures, score parts). The reason is the same as for the cards: they were chrome, and the iOS flat canvas has neither. A label that carried information became a quiet secondary line ("Ejemplo · Noviembre 2026", "Reporte de historial de renta"); the rest were dropped. The hero backdrop's small uppercase words stay, since they port the iOS backdrop. The same day, the tenant page's QR button on phones became "Mostrar código QR", with the computer hint in the help line.
- No cards on the web (decided 2026-11-22 by the product owner): nothing on the web looks like a card. No surface-colored panels, rounded boxes, shadows, tinted callouts or pills; blocks sit flat on the page background, separated by spacing and hairlines, like the iOS flat canvas. The reason: over the drifting hero backdrop the cards gave no real contrast and only added chrome, and the product owner wants the iOS flat canvas everywhere. The hero blocks (the copy and the sample Cobros) get their contrast from a feathered frosted scrim behind each one instead (a blur of the backdrop with no visible edge, `--scrim-blur`, `--scrim-spread`), and the backdrop's clearing behind the copy is removed so the field shows fully around them. The same day, second actions became secondary buttons like iOS: a link that sat in an action group ("Cómo funciona", "Ir a rentacuenta", the tenant page's other way to pay) is a clear beveled capsule stacked under the primary, full width up to the column, and a page has at most one primary. Links stay links only inside text. The QR code keeps its white background. Details in docs/design-system.md (version 27).
- No scrim over the hero backdrop, and it runs under the header (decided 2026-11-22 by the product owner): the frosted scrims looked artificial, and the opaque header cut the moving field off. The header is transparent and the backdrop starts under it at full strength, like the iOS one under the status bar. Contrast comes from the faint ink itself, as on iOS, plus a soft page-color text halo on the hero heading, the lead and the wordmark (`--backdrop-halo`), which dims the field only right around the letters. Details in docs/design-system.md (version 31).
- More breathing room on the web (decided 2026-11-22 by the product owner): the iOS density from version 30 felt cramped on a web page, so the web keeps the iOS 4 and 8 inside a group but spaces everything larger out: sections 96 / 160 apart, blocks inside a page 48, 32 from an intro to its content, 16 above and below each list row, 12 under headings. Details in docs/design-system.md (version 32).
- Apple's system blue replaces the emerald (decided 2026-11-23 by the product owner): the product owner wasn't loving the green. `Primary` on iOS references `systemBlueColor` (#007AFF, #0A84FF in dark mode), so it follows dark mode and Increase Contrast like the system's own controls; the canvas glow is the same blue at 12% and the receipt's wordmark is #007AFF. The web's `--primary` is #007aff in light and print and #0a84ff in dark, with white `--on-primary`. White labels drop to 4.0:1 (3.6:1 in dark mode), like Apple's own blue buttons. (Refined 2026-11-23 to Apple's button blue #0071E3, below.) Its uses are unchanged (primary buttons, the canvas glow, the score chart, the component bars, the paid segments of the Cobros bar, the paid marks, the receipt wordmark), and it is still never text, status, links, focus rings or the app tint. Details in docs/design-system.md (version 33).
- Web hero motion (decided 2026-11-22 by the product owner): the web landing hero gets the iOS welcome backdrop, a faint tilted field of the app's own data drifting slowly behind the hero (`web/app/_components/hero-backdrop.tsx`), the bottom emerald glow, and a sample Cobros card that loops a CoDi payment landing (Ana's "Pendiente" turns "Pagado", her bar segment fills, the total counts up from $9,800 to $22,300, and her amount gets the paid check; `web/app/_components/sample-cobros.tsx`). Photos were considered and rejected: next to a type-led design they look generic, and stock or commissioned images bring licensing to track. Both motions stop with Reduce Motion, and the backdrop is left out with Increase Contrast.
- Emerald on brand shapes (decided 2026-11-22 by the product owner): besides primary buttons and the canvas glow, the emerald `Primary` marks the score chart's line, fade and latest point, the score component bars, the paid segments of the Cobros collected bar (a progress bar like the component bars), the paid payment mark (emerald circle, white check) and the receipt's wordmark. These are shapes, so its 3.6:1 on the dark canvas is enough (3:1 for graphics). It stays off text in the app, off status, off the app tint and off paid marks inside rows (month dots, paid checks), so it never reads as the `paid` green (the hue is system blue since 2026-11-23; the uses stand). The web matches (2026-11-22): `--primary` and `--on-primary` in `web/app/tokens.css` color its primary buttons, score component bars, the paid segments of the sample Cobros bar and the paid mark on the tenant page; the web has no score chart.
- Bottom glow (decided 2026-11-22 by the product owner): a low emerald glow (system blue since 2026-11-23) (the `Primary` hue at 12% in both light and dark mode) rises from the bottom edge of the iOS canvas and fades out over the lower 40% of the screen, on every screen. 6% could not be seen on the phone and 22% was too much. It is decoration only: never a highlight behind text, never a status. The web landing hero had it too for a few hours on 2026-11-22 and dropped it the same day; the web is flat.
- Blue text buttons on iOS (decided 2026-11-24 by the product owner): text buttons in lists ("Editar renta", "Compartir enlace", "Nuevo cobro", "Agregar CLABE", "Reintentar") were ink like the text around them, so they did not read as actions. They are now the `Action` blue, Apple's link blue (#0066CC, 5.6:1 on white; #2997FF in dark mode, 6.6:1 on the near-black canvas; darker and lighter with Increase Contrast), applied by `buttonFont()`. `Primary` (#0071E3) stays on shapes only: on the dark canvas it is about 4:1, too dark for text. Destructive rows stay red; the app tint, toggles, navigation rows, the close button and links inside text stay ink. The web has no text buttons (second actions are secondary buttons since version 27), so it is unchanged. Details in docs/design-system.md (version 37).
- Apple's button blue #0071E3 instead of the system blue (decided 2026-11-23, the product owner left the exact blue to us): #0071E3 is the blue of apple.com's buttons, so it still reads as Apple's blue, and white labels on it are 4.7:1, passing the 4.5:1 text minimum that the system blue missed (4.0:1, 3.6:1 in dark mode). One value in light and dark mode, like the emerald was; on iOS a darker #005BBF with Increase Contrast. The glow is the same blue at 12%. Details in docs/design-system.md (version 34).
- No pinned section labels or footers on canvas lists (decided 2026-11-23 after a device report): a plain SwiftUI list pins a section's header and footer while it scrolls and paints them on an opaque band, which cut a hard edge through the canvas glow (the rental detail's "Pagos" footer above the Pagar bar) and hid the row under a pinned label. `CanvasSection` draws them as clear rows that scroll with the content. Forms (inset grouped) don't pin and keep `Section` footers.
- Main app overhaul (decided 2026-11-19, before milestone 2): a calm, left-aligned ledger. A native tab bar with three tabs (landlord: Cobros, Rentas, Cuenta; tenant: Mi renta, Historial, Cuenta; replaced by the shared tabs above) replaces the old "no tab bar" rule and the Cuenta sheet; someone who is both switches mode in the Cuenta tab. The signed-in tabs are a flat canvas (one background, thin dividers, no grouped cards) in the same monochrome palette, with color only for late rows. One "Nueva renta" flow (unit, tenant, celular, rent, pay day, account) replaces the separate unit, tenant and contract forms as the main way to add; a new rental starts on the 1st of next month when this month's pay day has passed. Details in docs/design-system.md ("Main app: a calm ledger").
- Avisos (decided 2026-11-24 by the product owner): the app sends four kinds of notifications through APNs, in Spanish: "Pago recibido" to the landlord when a tenant pays with CoDi ("Ana López pagó $12,500 de la renta de noviembre."), "Renta por vencer" to the tenant the day before the due date at 09:00 Mexico City, "Renta atrasada" to both the day a charge turns late (sent at 09:00, not at midnight), and "Nuevo cobro" to the tenant when the landlord adds an extra. Extras use their own name ("Cobro por vencer", "Cobro atrasado"). Each kind is sent at most once per charge and person, a payment marked "sin CoDi" sends nothing, and a reminder for a charge paid in the meantime is dropped. The permission is asked in context, never at launch: a sheet ("Activa los avisos", "Activar avisos" / "Ahora no") comes up once per install on Inicio after sign-in, and Cuenta has an "Avisos" row to turn them on or open Settings. These are separate from the CoDi push requests sent by Pey. Design in docs/design-system.md (version 39), backend in docs/architecture.md ("Avisos (APNs)").
- Text tabs on Inicio and the rental detail (decided 2026-11-24 by the product owner): the two longest screens were getting crowded, so each gets two words at the top of its list, following the Claude Duet app's "Today / All": the chosen word in ink, the other in gray, no box or underline, tap to switch (`TextTabs`, design system version 40). Inicio: "Este mes" | "Historial", only for someone who collects rent and has an earlier month; "Historial" replaces the Historial row and its screen, and the pinned button stays on "Este mes". Rental detail: "Pagos" (what is due, the twelve months, "Otros cobros", the months) | "Renta" (the terms, the edit buttons, the tenant link, "Terminar renta"), with "Cobrar ahora" or "Pagar" pinned only on "Pagos". Only these two screens: Rentas, Puntaje and Cuenta stay plain lists. No swipe between tabs, so the large title, the back swipe, pull to refresh and the pinned button keep working as before. The reason: a 5-year-old should be able to use the app. Refined the same day: the words are sans (Allo medium 22) instead of the serif, and the chosen word carries a short underline in the primary blue below it (not a highlighter over the letters, which the product owner found covered the text), so the selection reads at a glance; the rental detail's month list is labeled "Por mes" so "Pagos" is not repeated.
- Confirmations are alerts (decided 2026-11-24 by the product owner): "¿Cerrar sesión?" and every other destructive confirmation (terminar renta, eliminar cobro, deshacer, rechazar o cancelar una invitación, desactivar un enlace, generar un nuevo enlace) is a centered `alert` instead of a `confirmationDialog`, which iOS 26 draws as a popover pinned to the button and looked misplaced.
- App icon "recu" (decided 2026-11-24 by the product owner): the app and the web use the product owner's "re / cu" icon, blue serif letters on a soft white field (source in `docs/assets/app-icon-source.jpg`), replacing the ink "r." mark. The iOS asset is the full-bleed square (the source's rounded corners and edge shading rebuilt as plain background so the system mask cuts clean), one image for light and dark mode; the web has `icon.png` (256, rounded) and `apple-icon.png` (180).
- Haptics (decided 2026-11-24 by the product owner): the app gets four haptics, rare on purpose — `money` (a charge turns paid with CoDi while its screen watches, the score rises, an invite to collect is accepted, a CLABE turns "Activa"), `selection` (picking one option among several in a tab or a question step), `confirm` (a save, create, send or copy went through; a light impact clearly apart from the success beat) and `failure` (a wrong SMS code, a rejected CLABE, a server error). Nothing for navigation, typing, refreshing, steps or destructive actions, and nothing on top of the system's own ticks (wheel pickers, date pickers, toggles). All come from `DesignSystem/Haptics.swift`, and the design check fails on `.sensoryFeedback` anywhere else. The Cobros live-paid haptic was fixed in the same pass so loads, resubscribes and "sin CoDi" marks stay silent. Details in docs/design-system.md ("Haptics", version 42).
- Copy is Mexican Spanish (decided 2026-11-19): the app says "arrendador" (not "casero") and "propiedad" (not "unidad", which reads as "unidad habitacional" in Mexico), keeps "inquilino", "celular" (never "teléfono"), "depto", "días de tolerancia", "venció", "estado de cuenta", "la app de tu banco", and uses "tú", except on the lender report. Lenders are "un banco o una financiera", never "prestamista" (in Mexico it suggests an informal moneylender). "solo" without accent; "Buró de Crédito" capitalized. Bank errors from Pey are never shown raw; the app shows the Spanish status explanation.
- Copy coherence (decided 2026-11-20): one word per action and state. A CLABE is "agregada" (never "registrar"; "Registrando" is only the status while it reaches CoDi) and its statuses are Registrando, En validación, Activa and No válida; CoDi's wait is always "CoDi valida tu CLABE en hasta 5 días hábiles." A lease is a "renta" in every message, never "contrato". Every flow screen title is a question, and every flow ends in "Guardar", except flows that create something new: Nueva renta ends in "Crear renta", sharing with a lender in "Crear enlace" and inviting a landlord in "Crear invitación" (decided 2026-11-21). The same choice reads the same everywhere ("Cobro una renta" and "Pago una renta" keep one detail line in Inicio and Rentas). Errors name the answer to fix on the step where it is typed; the generic "Revisa los datos e intenta de nuevo." is only for races the form cannot see.
- The "Cobrar ahora" and "Pagar" sheets are full sheets (changed 2026-11-20 from half height, which was too cramped for the QR code); the row behind turns green when the sheet closes. They are the one centered screen in the signed-in app (a payment moment, like Apple Pay): a fixed header with the month, unit, amount and the other person, and only the middle changes by phase. Details in docs/design-system.md.
- Accessibility: large tap targets, Dynamic Type, enough color contrast.
- Demo seed: tenant "Ana López", landlord Roberto. The lease rent is $12,500 MXN, and the live charge on stage is 0.01 pesos.
- Milestone 3 rules (confirmed by Roberto 2026-11-20):
  - Ended leases: the landlord can still regenerate the tenant link, and an unpaid month still counts in the score as 15 days late, even when the lease ended or the CLABE is not Activa.
  - Sharing with a lender needs at least one counted month (`SIN_HISTORIAL` otherwise). Consent text version `2026-11-21` is shown and accepted before every new link.
  - "Pagado sin CoDi" is refused while a push or QR request is open; it never counts in the score.
  - Changing a tenant's celular moves the rental and its score months to the account with the new number.
  - Invites: the start date is the later of the invited date and today (or the 1st of next month when this month's pay day has passed), at most 366 days ahead; invites expire after 14 days.
  - In Inicio, a Cobros row opens the charge detail (mark paid without CoDi, undo, receipt); the rental is in Rentas. The tenant's "Tu arrendador te agrega" helper is replaced by the invite flow.
  - Web: the landing's report card uses a stored copy of the sample; the invite page links to the landing until TestFlight exists.
  - Copy as built (consent text, score explanations, report tier sentences, error messages) is accepted.
  - Editar renta and Terminar renta (2026-11-21): both live in the rental's Detalles while it is active. Terminar renta picks a date from today on, ends in "Guardar", then asks a destructive confirmation whose button is "Terminar renta". In Cobros, unpaid months of an ended rental stay in "Por cobrar" while the tenant can still pay them, marked "renta terminada", never in the late color.
  - Landlords see their ended rentals in a "Rentas que terminaron" section in Rentas, like tenants.

## Testing
1. **Automatic tests:**
   - the backend with vitest and convex-test, using fake Pey;
   - the iOS logic with `swift test`;
   - the web with typecheck and lint.
2. **Validator agents** after each milestone:
   - the iOS app in the simulator, using AXe;
   - the web pages, using agent-browser;
   - real Pey calls at 0.01 pesos.
3. **Roberto** approves one live 0.01 peso payment at the end of milestones 2, 3 and 4.

## Milestones (the dates need re-planning, because kickoff has passed)
1. **Foundation:**
   - the repo and the data model;
   - phone and SMS code login (static demo code);
   - the landlord's CLABE registered with Pey;
   - units, tenants and leases;
   - the webhook live in the cloud;
   - the landlord screens;
   - the landing page;
   - the app installed directly on both iPhones.
2. **Charging:**
   - the daily jobs;
   - "Cobrar ahora" and "Pagar" (push and QR);
   - the webhook marks charges paid, with live green rows;
   - PDF receipts;
   - live payment #1.
3. **Tenant and score:**
   - the tenant side of Inicio and Rentas ("Pagar", score, sharing);
   - the tenant web page;
   - the score;
   - share links and the lender report;
   - declared payments;
   - the tenant-invites-landlord flow;
   - live payment #2.
4. **Demo ready:**
   - the demo seed and the reset;
   - the privacy notice;
   - the prod deploy;
   - the final build delivered through Xcode Cloud and TestFlight;
   - the rehearsal;
   - live payment #3.
   - Then Roberto records the backup video and submits.
5. **Android:** optional.

## Open items
- [ ] Pey API key: is Roberto's validation as a persona física con actividad empresarial done? Can there be a second key for dev?
- [ ] Pey's answers on the email: third-party accounts in writing, the maximum push expiration, the restricted "inmuebles" activity, and who can own the key.
- [ ] Both demo iPhones: CoDi registered in their bank apps, and a 0.01 peso push received.
- [ ] App Store Connect API key on this Mac, plus its issuer ID.
- [ ] Convex CLI login on this Mac.
- [ ] Sourced numbers on Mexico's rental market for the pitch.
- [ ] Legal check on credit bureau reporting (pitch only).

## This Mac (checked 2026-11-17)
- **Ready:**
  - Xcode 27.2 with iPhone simulators;
  - Node 24;
  - Homebrew;
  - gh, logged in as robertonevarez;
  - Vercel CLI, logged in as bittendevelopment;
  - agent-browser;
  - 104 GB of free disk.
- **Missing:**
  - XcodeGen;
  - AXe;
  - the Convex CLI login;
  - the App Store Connect key.
