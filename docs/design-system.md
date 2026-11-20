# rentacuenta design system

Version 9, 2026-11-20: the "Cobrar ahora" and "Pagar" sheets and the PDF receipt (version 8 put one canvas surface on every iOS screen and added shared loading, close, help-text and bottom-action components; version 7 made icons sketchyicons): the main app is a calm, left-aligned ledger on a flat canvas with a native tab bar (version 6 added one input per screen; version 5 made the palette neutral monochrome, with Lora and Allo, a centered layout and fewer elements per screen; version 4 centered the layout; version 3 added the palette and type). This is the single source for spacing, sizes, corner radii, type and color, on iOS and on the web. Read the platform rules first: on iOS most of the layout belongs to the system.

## Platform rules

- **iOS: Apple's components and the Human Interface Guidelines come first.** Screens are built from `NavigationStack` (large titles), `List` (inset grouped), `Form` (each step of sign-in and the add sheets, one input per step), system section headers and footers, `LabeledContent`, `Picker`, `DatePicker`, `TextField`, `SecureField`, sheets with detents, toolbar items and system button styles (`.glassProminent` for the main action, `.glass` for secondary ones, `role: .destructive`, `role: .confirm`, `role: .cancel`, `role: .close`). Minimum iOS is 26.
- **Liquid Glass is provided by the system.** Navigation bars, toolbar items, sheets and controls get it automatically. Don't put glass on content (rows, cards, badges); HIG keeps it for the control and navigation layer. Use `glassEffect` only for a custom floating control the system has no component for (there is none today).
- **The system owns iOS margins, insets and shapes.** Screen margins, list and form row insets, section spacing, corner radii, button shapes and heights, and sheet corners come from the system. iOS screens set no padding, corner radius, row inset or section spacing on system containers; `ios/scripts/check-design-tokens.sh` flags it.
- **Our tokens apply to the web and to custom iOS views only.** Custom iOS views are the ones Apple doesn't provide: `StatusBadge`, the content of a ledger row (`LedgerRow`, `Avatar`), the bank account row, `CollectedSummary` with its `SegmentedBar`, `MonthStrip`, `ScreenHeader`, `LeadingHeader`, `SetupStepRow`, `SectionLabel` and the welcome hero. Inside them, spacing comes from the scale below, never raw numbers.
- **Shared on both platforms:** the neutral monochrome palette (black ink on white and neutral gray, with dark variants), the status colors and the rule that status is always a word, the two typefaces (Lora for display, Allo for everything else) and their roles (scaled with Dynamic Type on iOS), and tabular digits for amounts.
- **Monochrome on iOS too.** The `AccentColor` asset is the ink color and the root view sets `.tint(Palette.ink)` (sheets set it again), so prominent glass buttons, toggles, links and progress bars are ink, not blue. **One surface.** Every iOS screen sits on the canvas (white, near-black in dark mode): the tabs, sheets, question flows, welcome and loading, so moving between them never changes the background. Tabs and sheets are plain lists with thin dividers (`canvasList()`); a question step keeps the system's inset grouped `Form` so its one field sits in a rounded row in the quiet `fill` color (`canvasForm()`, `fieldRows()`). All in `DesignSystem/Surfaces.swift`.

Sources: Apple HIG [Materials](https://developer.apple.com/design/human-interface-guidelines/materials) ("Don't use Liquid Glass in the content layer"; "Standard components from system frameworks pick up the appearance and behavior of this material automatically"), [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons), [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars), [Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets), [Lists and tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables), [Layout](https://developer.apple.com/design/human-interface-guidelines/layout), [Color](https://developer.apple.com/design/human-interface-guidelines/color), [Typography](https://developer.apple.com/design/human-interface-guidelines/typography).

## Main app: a calm ledger

The signed-in app reads like a ledger: one flat canvas, everything left-aligned, rows separated by thin dividers, and color only where something needs attention. Sign-in and the question flows keep the centered layout below.

- **Tab bar.** A native `TabView` with the same three tabs for everyone: Inicio (`house`), Rentas (`building.2`), Cuenta (`person.crop.circle`). There are no landlord and tenant modes: whether you collect rent, pay it or both only changes what each tab shows. Tab labels are Allo Medium through `UITabBarItem.appearance()`. HIG: tab bars are for top-level sections people move between often, three to five tabs.
- **Flat canvas.** Each tab is a plain `List` on one background (`Canvas`: white, near-black in dark mode) with palette dividers: `canvasList()`, `canvasRows()` and `canvasBlock()` (a non-row block such as a header or the total, no divider) in `Surfaces.swift`. No grouped cards on these screens. Section headers are `SectionLabel` (eyebrow, secondary ink). Liquid Glass stays on the system bars, the tab bar and the main buttons.
- **Inicio.** One home. "Tu renta" (rents you pay) comes first, then "Cobros" (rents you collect), each only when it applies; with both, the Cobros total gets a "Cobros" section label. "Tu renta" is `RentDueSummary`: "Tu renta" (eyebrow; the unit's name when you pay more than one), the amount (`hero`), one status line ("Vence el 5 dic", "Vence hoy", "Venció el 5 dic", "3 días tarde" in the late color with a dot, or "Pagada el 3 nov · la próxima vence el 5 dic" with a checkmark) and "unit · landlord"; it opens the rental detail. With an unpaid charge, "Pagar" sits under it (the primary button; secondary while Cobros setup shows its own) and opens the Pagar sheet for the earliest unpaid month. Someone with nothing yet sees the empty state "¿Cobras o pagas una renta?" with two rows: "Cobro una renta" opens Nueva renta (which asks for the CLABE first), and "Pago una renta" opens a sheet that explains the landlord adds you with your celular, shows it, and offers "Invitar a mi arrendador" (a share sheet with a short message and rentacuenta.com). Adding a CLABE or a rental turns Inicio into Cobros setup or the ledger. If loading fails before the screen has what it needs, it shows the error with "Reintentar" instead of "Cargando…".
- **Cobros.** At the top, `CollectedSummary`, left-aligned: the month (eyebrow), what has come in (`hero`, Lora 48), "cobrado de $X", and a `SegmentedBar` with one capsule per rent, filled in ink when paid (paid first). Then "Por cobrar" (unpaid earlier months first, with the month in the detail line, then this month's, earliest due date first, so late ones lead; the summary counts only this month), "Pagado" (most recent payment first) and "Próximas" (rentals whose first charge is next month). Amounts drop ".00" when there are no centavos (`Money.short`). The bank account appears on Cobros only when CoDi rejected the CLABE an active rental pays into (with no active rentals: when no CLABE is usable), as an error line naming it with "Agregar otra CLABE"; otherwise it lives in Cuenta. Never during setup. The toolbar has one item, "+" for "Nueva renta".
- **Live payment.** When a charge turns paid, the row moves from "Por cobrar" to "Pagado" with a smooth animation, the total counts up (`numericText` content transition), its segment fills, and the phone plays the success haptic. With Reduce Motion the number changes without the count-up.
- **Ledger rows.** `LedgerRow`: initials circle, name (`headline`), one detail line (`subheadline`, secondary), amount at the trailing edge (`amount`). Detail wording: "Depto 3 · vence el 5 dic", "vence hoy", "venció el 5 dic" (inside the 3 días de tolerancia, no color), "3 días tarde" (late: a dot and the line in the late status color, the only color on the screen), "pagó el 2 dic" or "pagado sin CoDi" (paid: dimmer amount with a checkmark). A charge from an earlier month adds its month: "Depto 3 · octubre · 35 días tarde". Rows open the rental detail; the disclosure chevron is hidden (`navigationLinkIndicatorVisibility(.hidden)`).
- **Setup.** Before the first rental, someone who has started collecting (a CLABE, a unit or a lease) sees "Empieza a cobrar" (`LeadingHeader`) with two `SetupStepRow`s, a checklist of nouns, "Tu CLABE" and "Tu primera renta", and the next step as the one primary button, labeled with its action ("Agregar CLABE", then "Nueva renta") so it never repeats the row. A CLABE still being validated counts as done, with "CoDi valida tu CLABE en hasta 5 días hábiles." under it; one CoDi rejected stays undone with "CoDi no aceptó esta CLABE." under it.
- **Nueva renta.** One question flow replaces the separate unit, tenant and contract forms: unit (existing free units plus "Otra propiedad"; skipped when there are none), its name if new, tenant (existing tenants plus "Otro inquilino"; skipped when there are none), name and celular if new, rent, pay day, and the account only when there are two or more usable ones (otherwise the pay day footer says where the money goes). The rental starts today, unless this month's pay day has passed, then on the 1st of next month, so it never opens with an overdue charge; the pay day footer says "El primer cobro es el 5 dic." A celular that matches an existing tenant blocks the step and asks to pick them instead; your own celular blocks it with "Ese es tu celular. Escribe el de tu inquilino." If saving fails after the property or tenant was created, a retry reuses them (editing that answer creates a new one), and any edit clears the error. A server error shows on the step where its answer is typed (celular, property, account), and the last step repeats it with where to go back ("Regresa al celular de tu inquilino."). A chosen property that gets a rental meanwhile is named on the property and last steps: "Casa ya tiene una renta. Regresa y elige otra propiedad." The account picker preselects an Activa CLABE and shows each one's status word. The close button is disabled while saving. Without a usable CLABE the sheet asks for it first. Standalone "Agregar propiedad" and "Agregar inquilino" stay in the Rentas "+" menu.
- **Rentas.** Rentals you collect as ledger rows (tenant, "Depto 3 · día 5", rent), rentals you pay (landlord, unit and day, rent), labeled "Cobras" and "Pagas" only when both are there, then "Propiedades libres" (tapping one starts Nueva renta with it chosen). Empty: "Todavía no tienes rentas" with "Cobro una renta" and "Pago una renta", with the same detail lines as Inicio.
- **Rental detail.** The system default title (no display mode set, so the large title carries over from the tab) with the tenant's name and the unit as subtitle (for a rental you pay: the unit, with the landlord as subtitle and "Arrendador" in the contract instead of celular and account); a `MonthStrip` of the last twelve months (ink dot paid, late color unpaid past grace, ink ring due, quiet fill no charge) with "5 de 6 meses pagados" under it; the contract (rent, pay day, celular, account, start); and "Pagos", one `LedgerRow` per month without the avatar (month, status word as the detail line, amount at the trailing edge, late color and checkmark like Cobros). On an active rental with an unpaid month, the screen opens with "Por cobrar" (or "Por pagar") as a `RentDueSummary` for the earliest unpaid month (amount, "Vence el 5 dic" or "3 días tarde", the month) and one primary button, "Cobrar ahora" (or "Pagar"). In "Pagos", an unpaid month opens the same sheet for that month and a paid month opens its receipt (the detail line reads "Preparando recibo…" meanwhile); the footer says "Toca un mes pagado para ver su recibo." "Compartir enlace" joins this screen in milestone 3.
- **Cobrar ahora sheet.** `.presentationDetents([.medium])` only, so the room can watch the row turn green behind it. Inline title "¿Cómo quieres cobrar?" over the amount (`hero`) and "Ana López · noviembre 2026", then two `ChoiceButton` rows: "Enviar a su celular" (`smartphone`, "Le llega una solicitud de CoDi al 55 9876 5432.") and "Mostrar código QR" (`qr-code`, "Lo escanea aquí con la app de su banco."). Choosing one shows "Enviando la solicitud…" or "Preparando el código…" (`ProgressLine`) until CoDi accepts it. Push: the amount, "Le enviamos la solicitud a Ana." and the countdown "Vence en 9:42". QR: the code (`QRCodeImage`), the amount as a row figure, "Muéstrale este código. Lo escanea con la app de su banco." and the countdown. Paid: a checkmark with "Pagado" (`title`), "Ana pagó $12,500.00.", the success haptic and "Listo". Expired (also locally once the countdown reaches 0:00): "La solicitud venció." ("Ana no la aprobó a tiempo." for a push) with "Enviar de nuevo" or "Mostrar otro código". Failed: `ErrorText` with "CoDi no aceptó esta CLABE." (the CLABE is not active) or "CoDi no está disponible. Intenta de nuevo.", and "Intentar de nuevo" returns to the two choices. Opening the sheet while a request is still open resumes it instead of sending another. Errors from sending ("Esta renta ya está pagada.", "Ya hay una solicitud en camino. Espera a que venza.") show under the choices.
- **Pagar sheet.** Same sheet, half height, for the person who pays: "¿Te enviamos la solicitud?" over the amount and "María Fernández · noviembre 2026", "Te llega una solicitud de CoDi al 55 1234 5678 y la apruebas en la app de tu banco." and the primary "Enviar a mi celular". Then "Abre la app de tu banco para aprobar el pago." with the countdown, and "Pagado" with "Tu renta de $9,800.00 quedó pagada." No QR for the tenant. It resumes an open request to your celular, never the landlord's QR.
- **Simular pago.** Only while the backend runs fake Pey (`auth.me` `fakePey`): both sheets show "Simular pago" as the secondary button while a request is pending. Never shown otherwise.
- **Recibo.** A one-page Letter PDF drawn on the device (`ReceiptPDF`), always in the light palette: "rentacuenta" (Lora), "Recibo de renta" (Lora 500), "Depto 3 · Noviembre 2026", the amount (Lora) and "Pagado con CoDi" or "Pagado sin CoDi", then hairline-separated lines with the label in secondary Allo and the value in Allo Medium: Folio, Pagó (tenant), Recibió (landlord), Propiedad, Mes, Monto ("$12,500.00"), Fecha de pago ("20 de noviembre de 2026"), Forma de pago, and Clave de rastreo and Folio CoDi when present; "Generado con rentacuenta el 20 de noviembre de 2026." at the foot. It opens in QuickLook, whose share button saves or sends it. The lines and their formatting live in `Receipt.lines` (RentacuentaCore).
- **Cuenta.** Name and celular, "Cuenta para cobrar" with each CLABE, its status and what the status means under it (only for someone who collects rent; "Agregar CLABE" or "Agregar otra CLABE" appears once the list has loaded), "Cerrar sesión" and the version. Sharing your history with a lender joins it, for someone who pays rent, in milestone 3.

Sources (read 2026-11-19): Apple HIG [Tab bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars) and WWDC25 [Get to know the new design system](https://developer.apple.com/videos/play/wwdc2025/356/) (content first, Liquid Glass only on the navigation layer); [Copilot Money](https://copilot.money) as the reference for a calm finance ledger (left-aligned totals, quiet rows, color only for problems).

## Layout: centered (sign-in and question flows)

Sign-in and the question flows are built around one centered column, so the eye lands in one place. The signed-in tabs are left-aligned (see "Main app: a calm ledger").

- **Centered:** screen heroes (the welcome screen, the sign-in question headers), the single primary action under them, and short helper text of one or two lines.
- **Not centered:** everything in the signed-in tabs (Tu renta, the Cobros total, setup, choices, rows), content of native `List` and `Form` rows (names, amounts, badges, fields), lists and steps inside web cards, and running text longer than about three lines. HIG list rows are leading-aligned; centering them makes scanning a column of names and amounts harder.
- **iOS:** centered blocks are custom views (`ScreenHeader`, the welcome hero), placed in a list or form section with a clear row background so they sit on the canvas. A screen with a centered `ScreenHeader` (every `QuestionStep`) keeps `navigationTitle` for VoiceOver and the back menu but removes the visible bar title with `.toolbar(removing: .title)`, so the name isn't shown twice.
- **Web:** every section sits in `.column` (`--column-max-width`, 38rem) centered in `.wrap`; headers, intros, the callout and actions are `.centered`; cards and score rows inside keep left-aligned text. The hero is one centered column with the sample Cobros card under it (`--sample-max-width`, 26rem), not a two-column grid. The header is the centered wordmark alone. Sections are separated by `--section-padding` (32 px on phones, 64 px from 720 px).

## Simplicity rules

Derived from the research below; each is a rule for rentacuenta, not a copy of another product.

1. **One primary action per screen.** A screen has at most one prominent (ink, `.glassProminent`) button; anything else is a secondary glass button, a text link, a toolbar item or a row. On the web the second action in the hero is a text link, not a second filled button. Revolut's home on Mobbin is "Balance. Three buttons." with everything else one tap away.
2. **Lead with the one number.** A summary screen opens with the figure the user came for, large, and a one-line explanation under it ("cobrado de $37,500"); detail lives in the rows below. Mobbin's dashboard study: the best dashboards "give you the verdict first, the evidence second", and "the hard part of design is knowing what to leave out".
3. **Empty states say why and offer the next step, in one layout.** Every empty state is `EmptyState`, the Inicio choices layout: on the flat canvas, left-aligned, a Lora title (`LeadingHeader`), one plain sentence under it, then each way forward as a `ChoiceButton` row (icon, choice, one line, chevron, divider). Used by Inicio's "¿Cobras o pagas una renta?", Rentas' "Aún no tienes rentas" (Cobro una renta, Pago una renta), Nueva renta's "Primero, tu CLABE" (Agregar CLABE) and "Esta renta ya no está activa" (Ver mis rentas). `ContentUnavailableView` is not used: it centers the layout and draws its title in bold system type over any font set on it, and `check-design-tokens.sh` fails on it. Cobros setup follows the same shape with numbered `SetupStepRow`s and the next step as the primary button. Mobbin's empty-state guide: "explain clearly why the state is empty and what users can do" and "suggest a call to action".
4. **Short onboarding.** Welcome is one screen with one choice, "Empezar". Sign-in is one flow for everyone: phone, then the SMS code, then a name only for a new phone, each on its own screen (rule 9). Mobbin's onboarding study finds finance flows average 40 screens because they must confirm something; ours confirms only a phone, so it stays short.
5. **Remove labels that repeat.** No section header when the fields, a hero or the screen title already say it (for example "Rentas del mes" under the month summary, "Quién y dónde" over the unit and tenant pickers). Help text is one short sentence, only where it prevents a mistake or answers a worry (money never touched, CoDi validation time, grace days).
6. **Status stays a word.** Status is never color alone and never an alarm. On Cobros the section ("Por cobrar", "Pagado") and the detail line ("vence el 5 dic", "3 días tarde", "pagó el 2 dic") carry it, with a checkmark on paid amounts and the late color only on late rows; the rental's payments use the same rows; bank accounts use the word on a tinted badge.
7. **Quiet toolbars.** At most one item on each side. Cobros shows "+" (Nueva renta) only once setup is done; during setup the steps on screen are the way to add things. Rentas has one "+" menu: Nueva renta, Agregar propiedad, Agregar inquilino.
8. **Balance, alignment, contrast.** Awwwards' description of minimal design ("the three fundamentals of minimal design are balance, alignment and contrast") is the test for a new element: if it doesn't add one of those or answer a first-time user's question, it goes.
9. **One input per screen.** Every screen has at most one input: one text field, one secure field, one picker or one date picker. Anything that needs more is a flow of question screens, each with a centered question as its title, the one input, help or errors under it, and one primary button ("Continuar", and on the last step the action itself: "Enviar código", "Entrar", "Crear cuenta", "Guardar", "Registrar", "Crear renta"). The system back button and swipe go to the previous question, answers are kept, and a server error shows on the step where its answer is typed (and on the last step, with where to go back), or on the last step when no single answer caused it. Prefilled answers (the account holder's name, the alias, a preselected free unit) are still shown on their own step so the user confirms them with one tap. A flow may skip a question that has only one possible answer (Nueva renta's unit and tenant pickers when there is nothing to pick, and its account question with a single usable account, which the last step's footer names instead).

Research sources (read 2026-11-19): Awwwards [Minimal](https://www.awwwards.com/websites/minimal/), [Fintech](https://www.awwwards.com/websites/fintech/), [Mobile & Apps](https://www.awwwards.com/websites/mobile-apps/), [Sites of the Day](https://www.awwwards.com/websites/sites_of_the_day/) and the [VELTO fintech app concept](https://www.awwwards.com/sites/velto-fintech-app-concept) ("clear transfer totals"); Mobbin [empty state glossary](https://mobbin.com/glossary/empty-state), [What good dashboard design looks like](https://mobbin.com/blog/what-good-dashboard-design-looks-like), [1,460 app onboarding flows](https://mobbin.com/blog/the-long-onboarding-a-study-of-1-460-flows), and the public pattern indexes for [empty state](https://mobbin.com/explore/mobile/screens/empty-state), [login](https://mobbin.com/explore/mobile/screens/login) and [onboarding](https://mobbin.com/explore/mobile/flows/onboarding) (screen images there need a Mobbin account, which we don't use, so only titles and tags were readable).

## Why
An audit of milestone 1 found 8 different spacing values on iOS (2, 4, 6, 8, 10, 12, 20, 24) and 15 on the web (0.15 to 3 rem). The card corner radius was 12 on iOS and 14 on the web. Similar elements had different gaps, for example the title-to-subtitle gap was 2, 4 or 6 depending on the screen. A first iOS pass that applied every token literally replaced `List` and `Form` with custom cards; version 2 returns those to the system.
## 1. Spacing scale (4-point grid)

On the web every gap, padding and margin is one of these values; on iOS they apply inside custom views only. Web values use 1 rem = 16 px.

| Token | Points | Web | Typical use |
| --- | --- | --- | --- |
| `space.1` (xxs) | 4 | 0.25rem | Title to subtitle in one block; badge vertical padding |
| `space.2` (xs) | 8 | 0.5rem | Icon to label; badge horizontal padding; label to its input |
| `space.3` (sm) | 12 | 0.75rem | Between items in a row; between buttons in a stack |
| `space.4` (md) | 16 | 1rem | Card padding; screen side margin; between form fields; between cards |
| `space.6` (lg) | 24 | 1.5rem | Between sections; around a hero block |
| `space.8` (xl) | 32 | 2rem | Top of an empty state; web section padding on phones |
| `space.12` (xxl) | 48 | 3rem | Space above the web sample card; large web gaps |
| `space.16` | 64 | 4rem | Web only: section padding at 720 px and wider |

There is no 2, 6, 10 or 20. A value that seems to need one rounds to the nearest token.

## 2. Semantic spacing (use these first)

Views use these names, not the raw scale, so a layout change is made in one place. On iOS, `screenMargin`, `sectionGap`, `sectionHeaderGap`, `cardPadding`, `cardGap` and `fieldGap` belong to `List` and `Form` and are not used; the iOS code keeps `stackTight`, `stackRegular`, `inlineGap`, `buttonStackGap` and `sectionGap` (welcome hero only).

| Name | Value | Rule |
| --- | --- | --- |
| `screenMargin` | 16 | Left and right margin of every screen and web page on phones. 24 on web at 720 px and wider. |
| `sectionGap` | 24 | Between sections of a screen (for example "Rentas del mes" and "Cuenta para cobrar"). |
| `sectionHeaderGap` | 8 | Between a section header and its first card. |
| `cardPadding` | 16 | Inside every card, on all four sides. |
| `cardGap` | 12 | Between cards or rows in the same section. |
| `stackTight` | 4 | Between lines of one text block (name, unit, due date). |
| `stackRegular` | 8 | Between a label and its control, or a control and its help text. |
| `fieldGap` | 16 | Between form fields. |
| `inlineGap` | 12 | Between side-by-side elements in a row (text block and amount, icon and text). |
| `buttonStackGap` | 12 | Between stacked buttons. |

## 3. Sizes

Web only, except `minTapTarget`, which the system controls already meet on iOS.

| Token | Value | Rule |
| --- | --- | --- |
| `minTapTarget` | 44 | Minimum height and width of anything tappable. |
| `buttonHeight` | 50 | Primary and secondary full-width buttons. |
| `inputHeight` | 44 | Minimum height of text fields. |
| `iconSize.sm` / `md` / `lg` | 20 / 24 / 64 | Inline icons, toolbar icons, the welcome screen symbol. On iOS: `iconXSmall` 16 beside a line of text, `iconSmall` 20 inside an `Avatar`, scaled with the text style next to them; tab bars, toolbars and menus draw the glyph at its own 24 pt. |
| `contentMaxWidth` | 960 px (web), 600 pt (iPad, if ever) | Page content width. Long text is also capped at 40rem. |
| `columnMaxWidth` | 38rem (web) | The centered column every web section sits in. |
| `sampleMaxWidth` | 26rem (web) | The sample Cobros card and the width of centered buttons. |

## 4. Corner radius

Web only. On iOS the system draws every corner (list sections, buttons, sheets); `StatusBadge` is a capsule.

| Token | Value | Use |
| --- | --- | --- |
| `radius.sm` | 8 | Inputs on the web, small chips. |
| `radius.md` | 16 | Cards, score rows, info boxes. Softer than before (was 12), closer to the Claude look. |
| `radius.lg` | 24 | The hero sample card, the video placeholder. |
| `radius.full` | capsule | Status badges and pill buttons. |


## 5. Type

Two open-source typefaces on both platforms (see "Fonts and licenses" below):

- **Lora** (serif) for display: the hero line, screen titles (the iOS navigation titles, large and inline), section titles on the web, the Cobros total and empty-state titles. Every Lora heading is medium (500), large and calm, the way Claude sets its serif headings over a plain sans.
- **Allo** (sans) for everything else: body, labels, buttons, rows, badges, amounts. Roundness is fixed at 50 ("Friendly", the designer's default): at text sizes the rounding is barely visible, it softens the Inter-based shapes enough to sit well next to Lora, the static iOS faces are cut at that value so iOS and web match, and the web file with roundness fixed at 50 is half the size of the full variable file.

On iOS every role is `Font.custom(_:size:relativeTo:)` at Apple's default point size for its text style, so Dynamic Type scales every role. The web uses fixed rem sizes.

| Role | Face | iOS (relative to) | Web | Use |
| --- | --- | --- | --- | --- |
| `display` | Lora 500 | 34, `.largeTitle` | clamp(2.25rem, 8.5vw, 3.25rem) | Hero line |
| navigation title | Lora 500 | 34 `.largeTitle` / 17 `.headline` | (none) | iOS large and inline titles, through `UINavigationBar.appearance()` |
| `title` | Lora 500 | 22, `.title2` | clamp(1.625rem, 5vw, 2.125rem) | Section titles on the web, empty-state title, the welcome wordmark |
| `hero` | Lora 500 | 48, `.largeTitle` | clamp(2rem, 7vw, 2.75rem) | The month's collected total on Cobros (proportional figures: one number, no column) |
| `headline` | Allo 500 | 17, `.headline` | 1.0625rem, 500 | Card titles, names |
| `body` | Allo 400 | 17, `.body` | 1.0625rem, 400 | Running text; the iOS default font for every system control |
| `subheadline` | Allo 400 | 15, `.subheadline` | 0.9375rem, 400 | Secondary lines (unit, due date) |
| `footnote` | Allo 400 | 13, `.footnote` | 0.8125rem, 400 | Help text, disclaimers |
| `eyebrow` | Allo 500 | 13, `.footnote` | 0.8125rem, 500, uppercase, 0.08em tracking on the web | The month over the Cobros total, labels over sections |
| `badge` | Allo 500 | 15, `.subheadline` | 0.875rem, 500 | Status badges |
| `amount` | Allo 500, tabular | 17, `.headline` | headline + `tabular-nums` | Amounts in rows |

**Heading weights.** No serif text is ever heavier than medium. One weight for every Lora heading: 500, on both platforms (web `--type-heading-weight`, which `--type-display-weight`, `--type-title-weight` and `--type-hero-number-weight` and the wordmark use). No Allo text is heavier than 500, so sans card titles never outweigh the serif headings. Weights are never set outside the roles: `design-tokens.test.ts` fails on any raw `font-weight` outside `tokens.css`, and `check-design-tokens.sh` fails on `.fontWeight`, `.bold()` or `.weight(...)` outside `Typography.swift`, and on any Lora role there that is not medium. Lora is a variable font whose bold request lands on its 700 instance (checked in Core Text: medium gives `wght` 500, bold 700), so the weight is also pinned where a container could bold it: iOS screens apply Lora roles with `.serifFont(_:)` (in `Typography.swift`, the role plus `.fontWeight(.medium)` closest to the text, so a container can't bold it), and `check-design-tokens.sh` fails on `.font(Typography.display|title|hero)`. That only works when the modifier is on the text itself: `ContentUnavailableView` styles the title of a `Label` (and a string title) in bold system type, closer to the text than any modifier on the Label, so "Aún no tienes rentas" rendered bold. Empty states therefore use `EmptyState` (the serif set on the title text itself), and `check-design-tokens.sh` fails on `ContentUnavailableView`. On the web, browsers draw `<strong>` and `<b>` at 700, so bold sans text is set to `--type-headline-weight` (Allo 500) and bold markup inside a serif element stays at `--type-heading-weight`; `design-tokens.test.ts` checks that every `font-weight` in `globals.css` resolves to 500 or less, that the `strong, b` rule exists, and that every rule using `--font-display` resolves to 500 or less. The iOS app bundles only Allo Regular and Medium, so no heavier Allo face can be picked by name. The iOS Bold Text accessibility setting still makes text heavier for people who turn it on.

**All buttons use Allo medium (weight 500), on every platform:** primary, secondary, destructive, toolbar, text and link-style buttons. No button uses semibold or bold.

- **iOS:** `Typography.button` is Allo-Medium at 17 relative to `.body`. `DesignSystem/Buttons.swift` has `primaryActionStyle()` (`.glassProminent`, large, flexible width), `secondaryActionStyle()` (`.glass`) and `buttonFont()` for buttons that keep their system style (toolbar items, destructive rows, text buttons in lists). SwiftUI has no environment value that reaches button labels only, and a root `PrimitiveButtonStyle` would be overridden by the glass styles and change how list rows draw buttons, so each button opts in; `check-design-tokens.sh` fails on `.buttonStyle(.glassProminent)` or `.glass` in `Views/`, so screens must go through the shared styles. `SystemChromeStyle` also sets Allo Medium on `UIBarButtonItem.appearance()` for bar buttons UIKit draws, and on both segmented-control states. Alert and confirmation-dialog buttons are drawn by the system and keep the system font. List rows that navigate (the setup steps) are rows, not buttons, and keep `body`.
- **Web:** `--button-weight: 500` in `tokens.css`, used by `.button` and `.text-link`. `design-tokens.test.ts` requires the token and fails if any button rule sets another weight.

Amounts use Allo's tabular figures (`tnum`; `.monospacedDigit()` on iOS, `font-variant-numeric: tabular-nums` on the web). Line height on the web is 1.5 for body and 1.15 for titles; display type has -0.015em tracking. On iOS the root view sets `Typography.body` as the default font, so system rows, form fields and buttons use Allo too; the segmented control gets Allo through `UISegmentedControl.appearance()`. SwiftUI has no font modifier for navigation titles in the iOS 27.2 SDK (`navigationTitle` takes only text; checked in `SwiftUI.swiftinterface`), so `SystemChromeStyle` sets `largeTitleTextAttributes` and `titleTextAttributes` on the appearance proxy, which keeps the system glass bar. Those two fonts follow the Dynamic Type size at launch.

### Fonts and licenses

| Font | Version | Source | License | Files |
| --- | --- | --- | --- | --- |
| Allo, by Josh Puckett | 1.0.3 (2026-11-18) | [github.com/joshpuckett/allo](https://github.com/joshpuckett/allo), release `Allo-1.0.3.zip`; [allo.joshpuckett.me](https://allo.joshpuckett.me/) | SIL OFL 1.1 | iOS: `ios/Rentacuenta/Fonts/Allo-{Regular,Medium}.otf` (static, roundness 50, PostScript names `Allo-Regular`, `Allo-Medium`; no heavier face is bundled because no text is above 500). Web: `web/app/fonts/AlloVariableFriendly.woff2` (weight 100-900, optical size, roundness 50) through `next/font/local`. OG image: `web/assets/fonts/Allo-Regular.otf`. |
| Lora, by Cyreal | 3.021 | [github.com/cyrealtype/Lora-Cyrillic](https://github.com/cyrealtype/Lora-Cyrillic); [Google Fonts](https://fonts.google.com/specimen/Lora) | SIL OFL 1.1 | iOS: `ios/Rentacuenta/Fonts/Lora-Variable.ttf` (family `Lora`, weight 400-700; Core Text maps the weight trait to the weight axis). Web: `next/font/google` (variable). OG image: `web/assets/fonts/Lora-Medium.ttf` (Satori reads TTF, OTF or WOFF, not WOFF2). |

Each folder with font files has the OFL text next to it (`Allo-OFL.txt`, `Lora-OFL.txt`), and the iOS app bundles both. The web vendors the Allo file instead of depending on the `allo-font` npm package because `next/font/local` needs a path relative to `layout.tsx`, and npm workspaces can put `node_modules` in a different folder depending on where the install runs.

### Icons

Every icon in the iOS app is a [sketchyicons](https://sketchyicons.com/guide) glyph, never an SF Symbol: Lucide's shapes with a generated hand-drawn line. Names match Lucide's.

- **Source:** `@sketchyicons/static` 0.5.0 (MIT; the geometry keeps Lucide's ISC terms, notice in `ios/ThirdPartyNotices/sketchyicons.txt`). `ios/scripts/sync-icons.sh` copies the glyphs the app uses into `Assets.xcassets/Icons` as template vector images (`currentColor` becomes black, which the template turns into the foreground color). The files are generated deterministically from the icon name, so a rerun changes nothing.
- **In code:** `IconName` and `IconImage` in `DesignSystem/Icon.swift`. Tabs, toolbar buttons and menu items use `Tab(_:image:)` and `Label(_:image:)` with `IconName.x.rawValue`; our own views use `IconImage(name, size:, relativeTo:)`.
- **In use:** `smartphone` (Enviar a su celular), `qr-code` (Mostrar código QR), `house` (Inicio tab, Pago una renta, Agregar propiedad), `building-2` (Rentas tab, Ver mis rentas), `circle-user` (Cuenta tab), `plus` (add buttons), `file-text` (Nueva renta), `user-plus` (Agregar inquilino), `banknote` (Cobro una renta), `landmark` (Agregar CLABE), `check` (paid, done steps), `chevron-right` (choice rows), `circle-alert` (errors), `info` (welcome notice).
- **Stroke:** the glyphs keep their 2-unit stroke at every size, as the guide asks below 20 px. The smallest we draw is 16 pt.
- **Add one:** find the name on [sketchyicons.com/icons](https://sketchyicons.com/icons), add it to `ICONS` in the script, run it, and add a case to `IconName`.
- **Out of our control:** icons the system draws itself (the back chevron, the sheet close button, menu checkmarks) stay SF Symbols. The web pages have no icons.

## 6. Color

Neutral monochrome: every color outside status has zero hue (R = G = B) in light and dark mode. On iOS every screen is the white canvas (near-black in dark mode) with thin dividers, and the only filled shapes are a question's field, avatar circles, bar segments and month dots in `fill`. On the web the page is the neutral light gray `bg` with white cards. Thin neutral borders instead of shadows, and ink buttons with white text (inverted in dark mode). The layout and type are **inspired by, not copied** from the Claude apps and anthropic.com: the values are our own, and rentacuenta uses none of Anthropic's logo, wordmark, spark mark, fonts or terracotta accent. Status is the only hue.

Contrast ratios use the WCAG 2 relative luminance formula (sRGB).

| Token (web / iOS asset) | Light | Dark | Use |
| --- | --- | --- | --- |
| `--bg` (web only) | `#F5F5F5` | `#0A0A0A` | Page background |
| (iOS only) `Canvas` (also `LaunchBackground`) | `#FFFFFF` | `#0A0A0A` | The one surface of every iOS screen (rows and background are one color) |
| `--surface` (web only) | `#FFFFFF` | `#1C1C1C` | The web hero card and cards |
| `--ink` / `Ink` = `AccentColor` | `#171717` | `#F5F5F5` | Text, tint, primary buttons. Light: 16.4:1 on `bg`, 17.9:1 on `surface`, 15.0:1 on `fill`. Dark: 18.2:1, 15.6:1, 13.9:1 |
| `--ink-secondary` / `InkSecondary` | `#595959` | `#A3A3A3` | Secondary text. Light: 6.4:1 on `bg`, 7.0:1 on `surface`, 5.9:1 on `fill`. Dark: 7.9:1, 6.8:1, 6.0:1 |
| `--ink-tertiary` / `InkTertiary` | `#8F8F8F` | `#737373` | Decorative only (underlines, faint marks). Light: 3.0:1 on `bg`, 3.2:1 on `surface`. Dark: 4.2:1, 3.6:1. Never for text that matters |
| `--on-ink` / `OnInk` | `#FFFFFF` | `#0A0A0A` | Text on an ink fill (primary button label). 17.9:1 (light), 18.2:1 (dark) |
| `--border` / `Separator` | `#E0E0E0` | `#333333` | Hairlines, card borders (1.3:1 on `surface`, not text) |
| `--fill` / `Fill` | `#EBEBEB` | `#262626` | Quiet fills: a question's field row, avatar circles, unpaid bar segments and month dots on iOS; callout, progress track and hover on the web |
| `--danger` / `Danger` | `#B42318` | `#F5A8A0` | Error text, always with an icon. Light: 6.0:1 on `bg`, 6.6:1 on `surface`, 5.5:1 on `fill`. Dark: 10.4:1, 8.9:1, 7.9:1 |

Status badges are a pale fill with dark text in light mode and a deep fill with pale text in dark mode, in clean hues without an earthy cast. Every pair is above 4.5:1, and the status text also passes on the row and screen backgrounds:

| Status | Light fill / text | Text on fill (on `surface`, `bg`) | Dark fill / text | Text on fill (on `surface`, `bg`) |
| --- | --- | --- | --- | --- |
| `paid` (Pagado, Activa) | `#E3F1E6` / `#1E5E30` | 6.7:1 (7.8:1, 7.1:1) | `#15301D` / `#9FD8AE` | 8.8:1 (10.5:1, 12.2:1) |
| `pending` (Pendiente) | `#FBEFD5` / `#7A4B00` | 6.5:1 (7.4:1, 6.8:1) | `#33280F` / `#F0CB7A` | 9.3:1 (11.0:1, 12.8:1) |
| `late` (Atrasado) | `#FBE4E2` / `#9B2318` | 6.5:1 (7.9:1, 7.3:1) | `#3A1A17` / `#F5A8A0` | 8.2:1 (8.9:1, 10.4:1) |
| `neutral` (Declarado) | `#EBEBEB` / `#404040` | 8.7:1 (10.4:1, 9.5:1) | `#2A2A2A` / `#C7C7C7` | 8.5:1 (10.1:1, 11.7:1) |

Status colors are only for status, and status is never shown by color alone. iOS reads every color from the asset catalog (`Palette` and `StatusColor` in `Colors.swift`); the web reads them from `tokens.css`, with the dark values under `prefers-color-scheme: dark`.

Sources for the reference look (the colors no longer follow these references; only the layout, type and restraint do): Anthropic's published brand guidelines in [anthropics/skills brand-guidelines](https://github.com/anthropics/skills/blob/main/skills/brand-guidelines/SKILL.md); the [shadcn.io Anthropic design notes](https://www.shadcn.io/design/anthropic) (no chromatic call to action, hairline borders, soft 16 px radius, no shadows); [Siteprint on Claude's fonts](https://siteprint.app/blog/claude-fonts/) (a large light serif over plain sans text "is most of what makes Claude look like Claude"); and [Geist's Anthropic identity case study](https://geist.co/work/anthropic) (a serif and sans pairing, warmth for both marketing and product UI).

## 7. Components

Each component owns its internal spacing, so screens only place components.

### Web

| Component | Spec |
| --- | --- |
| `Card` | `space.6` padding, `radius.md`, 1 px `border` and no fill or shadow. Children stacked with `stackTight` unless stated. |
| Section | `section-padding` top and bottom with a hairline `border` on top. One section ("¿Por qué ahora?") is an inverted band: `on-ink` text on `ink`. |
| `SectionHeader` | `subheadline`, secondary color, `sectionHeaderGap` below, aligned with card content. |
| `StatusBadge` | `badge` type, `space.2` horizontal and `space.1` vertical padding, `radius.full`, status fill with status text. |
| `PrimaryButton` / `SecondaryButton` | `buttonHeight`, `radius.full`, `--button-weight` (500) at the `headline` size, centered, full width up to `sampleMaxWidth`. Primary: ink fill, `on-ink` text. Secondary: 1 px ink border, transparent. One primary per view. |
| `TextLink` (`.text-link`) | The quiet second action: underlined link text at `--button-weight`, `minTapTarget` high, centered under the primary button. |
| Column (`.column`, `.centered`) | `columnMaxWidth` centered; `.centered` centers headers, intros, callouts and actions. Cards and lists inside stay left-aligned. |
| `RentRow` | Text block (name `headline`, unit and due date `subheadline`, `stackTight`) and trailing block (amount `headline` monospaced, badge), `inlineGap` between. |
| `FormField` | Label (`subheadline`, primary color), `stackRegular`, input (`inputHeight`), optional help or error (`footnote`) after `stackTight`. One `FormField` per page or step (Simplicity rule 9); a longer web form becomes steps. |
| `EmptyState` | Centered, `space.8` from the top, title (`title`), `stackRegular`, body (`body`, secondary), `sectionGap`, button. |
| `InfoBox` | Like `Card` with `footnote` text and a dashed border, used for notices and disclaimers. The callout uses the `fill` color instead of a border. |

### iOS

| Need | Use | Custom? |
| --- | --- | --- |
| Screen with a title | `NavigationStack` + `.navigationTitle` (large title; inline in sheets) | System |
| Card, grouped rows, section header | `List` with `.insetGrouped`, `Section` header and footer | System |
| Form field, label, help text | One `TextField`, `SecureField`, `Picker` (`.inline` for choices, `.wheel` for the pay day) or `DatePicker` (`.graphical`) per screen, inside `QuestionStep`; help in the section footer | System |
| `LoadingState` / `CloseButton` / `HelpText` / `FooterStack` | The shared states: "Cargando…" in secondary ink centered on the canvas (every loading screen, `Surfaces.swift`); the system close button at the top trailing edge of every sheet and question step (`Buttons.swift`); a quiet `footnote` line in secondary ink under a field or section, the same size as `ErrorText`; and the stack for those lines (`stackRegular` gap) (`HelpText.swift`). `check-design-tokens.sh` fails on `ProgressView` or `Button(role: .close)` in `Views/`. | Custom |
| Primary action placement | In a sheet or question step, the one primary button sits in a bar pinned to the bottom (`bottomAction`, which lifts with the keyboard): every `QuestionStep` and "Invitar a mi arrendador". On a tab, it sits inline under the content it acts on (Cobros setup), above the tab bar. | Custom |
| `QuestionStep` / `QuestionFlow` / `QuestionSheet` | `DesignSystem/QuestionStep.swift`. `QuestionStep` is one screen: a `Form` with a centered `ScreenHeader` (the question), one input section with its footer, and the primary button in `bottomAction` (a bottom `safeAreaBar`); text fields get focus on appear. `QuestionFlow` pushes the steps one at a time in the current navigation stack, either a fixed list or a `following` function that picks the next step from the answers so far. `QuestionSheet` hosts a flow in a sheet and puts the close button on every step. | Custom, from system parts |
| Primary and secondary button | The bottom bar of `QuestionStep` in flows; `primaryActionStyle()` / `secondaryActionStyle()` outside lists (system `.glassProminent` / `.glass`, large, flexible, Allo Medium); `safeAreaBar(edge: .bottom)` for a form's main action | System |
| Destructive action | `Button(role: .destructive)` in its own list section, confirmed with `confirmationDialog` | System |
| Close / cancel a sheet | `Button(role: .close)` / `Button(role: .cancel)` in the toolbar | System |
| Notice or disclaimer | Section footer text, or a `Label` row | System |
| Key-value row | `LabeledContent` | System |
| `StatusBadge` | `badge` type, `space.2` horizontal and `space.1` vertical padding, capsule, status fill with status text. Never glass. | Custom |
| `CollectedSummary` + `SegmentedBar` | The top of Cobros, left-aligned on the canvas: month (`eyebrow`, secondary), collected total (`hero`, numeric-text transition), "cobrado de $Y" (`body`, secondary), then one capsule per rent (`barHeight` high, `space1` apart, ink when paid, `fill` otherwise); `stackRegular` and `stackTight` gaps. | Custom |
| `EmptyState` + `ChoiceButton` | Every empty state: a canvas `List` with `LeadingHeader` (title `title`, Lora 500; one line `body`, secondary) as a block, then a section of `ChoiceButton` rows (a `ChoiceRow` that is a button, palette divider). | Custom |
| `RentDueSummary` | The top of "Tu renta" in Inicio, left-aligned like `CollectedSummary`: title (`eyebrow`, secondary), amount (`hero`), status line (`body`, secondary; late: `dotSize` dot and `StatusColor.lateText`; paid: a checkmark), "unit · landlord" (`subheadline`, secondary); `stackRegular` and `stackTight` gaps. | Custom |
| `ChoiceRow` | A way forward in an empty state: `Avatar` with an icon, title `headline`, one line `subheadline` secondary, a `footnote` chevron in `inkTertiary`; `inlineGap` between, `stackTight` in the text. | Custom |
| `LedgerRow` + `Avatar` | Initials on a `fill` circle (`avatarSize`, scaled), name `headline`, detail `subheadline` secondary (late: `dotSize` dot and text in `StatusColor.lateText`), amount `amount` (paid: secondary with a checkmark); `inlineGap` between, `stackTight` in the text. Stacks at accessibility sizes. Used on Cobros, Rentas and Cuenta. | Custom |
| `MonthStrip` | Twelve `monthDotSize` dots with the month initial (`footnote`) under each, spread across the row; summary line (`subheadline`, secondary). One accessibility element with the summary. | Custom |
| `LeadingHeader` / `SetupStepRow` / `SectionLabel` | Left-aligned `title` and one `body` line; a numbered `Avatar` (ink checkmark when done) with the step and an optional quiet line; eyebrow section headers on the canvas. | Custom |
| `ScreenHeader` | Centered title (`display`) and one optional short line (`body`, secondary), `stackRegular` gap, header trait. Used at the top of every `QuestionStep` (the question), in a clear-background section. | Custom |
| `WelcomeBackdrop` | Behind the welcome screen, full bleed from the top: a field of names (`display`), amounts (`amount`), rent scores (`hero`) and words such as "Pagado" or "CoDi" (`eyebrow`) in `ink` at 7% opacity (14% in dark mode, where light ink on near-black reads weaker), rows staggered by `sectionGap`, tilted -14°, fading to transparent by 55% of the screen height. Motion: fades in over 1.6 s, and each row drifts sideways at 6–10.5 pt/s, alternating direction, looping seamlessly. Reduce Motion: still, no fade. Fixed at the Large type size, hidden from VoiceOver, ignores taps, left out with Increase Contrast. | Custom |
| `BankAccountRow` | Alias and masked CLABE (`stackTight`) with the status badge, `inlineGap`; stacks at accessibility sizes. | Custom |
| `ErrorText` | `danger` `footnote` label with the `circle-alert` icon, in a section footer. | Custom |
| `PaymentStatusBlock` / `ProgressLine` / `QRCodeImage` | The payment sheets (`PaymentParts.swift`): the amount (`hero`, or `amount` beside a QR) or a checkmark with "Pagado" (`title`), one `body` line in ink and one `subheadline` line in secondary ink with tabular digits (the countdown); a system progress indicator with a `body` line; and the CoDi QR from CoreImage `CIQRCodeGenerator`, drawn without interpolation at `qrCodeSize` (192), always dark on white with a four-module quiet zone baked in, in both color schemes, because bank apps can't read it inverted. | Custom |
| `ReceiptPDF` | The receipt layout (`UIGraphicsPDFRenderer`), with `PrintTypography` (fixed Lora 500 and Allo sizes), `PrintPalette` (the light variants of the palette) and the `receipt*` sizes in `Spacing.swift` (Letter page, 48 pt margin, 160 pt label column). | Custom |

## 8. Implementation

- **iOS:** `ios/Rentacuenta/DesignSystem/` holds `Spacing.swift` (the scale and the semantic names used inside custom views), `Typography.swift` (roles and the navigation title fonts), `Colors.swift` (`Palette`, `StatusColor`), `Surfaces.swift` (palette list and screen backgrounds) and the custom components above. The fonts live in `ios/Rentacuenta/Fonts/` and are registered with `UIAppFonts` in `project.yml`. There are no radius tokens on iOS: the system owns them. The only iOS sizes are the ledger's own marks in `Spacing.swift` (`avatarSize` 40, `dotSize` 8, `monthDotSize` 12, `ringWidth` 1.5, `barHeight` 8), scaled with Dynamic Type through `@ScaledMetric`. The ledger marks scale with Dynamic Type through `@ScaledMetric`.
- **Web:** `web/app/tokens.css` holds the same tokens as CSS custom properties (`--space-1` … `--space-12`, `--screen-margin`, `--card-padding`, `--radius-md`, …). `globals.css` uses only these.
- **Enforcement:** `ios/scripts/check-design-tokens.sh` runs before every UI test build. It fails on raw numbers in `padding`, `spacing:`, `cornerRadius`, frame sizes or font sizes anywhere in the app outside `Spacing.swift`, and on screens in `Views/` that override system containers (explicit padding, corner radii, rounded shapes, list row insets, content margins, section spacing, hand-drawn cell backgrounds). It also fails on glass button styles set directly in `Views/` (use the shared styles in `Buttons.swift`), on raw colors (hex, RGB, or fixed system colors such as `.white`) outside `Colors.swift`, and on custom font names, system text styles in `.font(...)` or `.fontDesign(...)` outside `Typography.swift`, and on SF Symbols (`systemImage:`, `systemName:`) anywhere in the app. It also fails when a screen in `Views/` has two inputs (`TextField`, `SecureField`, `Picker`, `DatePicker`, `Toggle`, `Stepper`, `Slider`, `TextEditor`, ...): without `QuestionStep` a view may hold one input, and in a view that uses `QuestionStep` every input must be inside a step, one per step. On the web a test fails if CSS outside `tokens.css` contains raw px or rem values for padding, margin, gap, border-radius, font size or max width, or any hex, `rgb()` or `hsl()` color.
