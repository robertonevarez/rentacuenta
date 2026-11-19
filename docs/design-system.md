# rentacuenta design system

Version 3, 2026-11-19: monochrome, with Lora and Allo. This is the single source for spacing, sizes, corner radii, type and color, on iOS and on the web. Read the platform rules first: on iOS most of the layout belongs to the system.

## Platform rules

- **iOS: Apple's components and the Human Interface Guidelines come first.** Screens are built from `NavigationStack` (large titles), `List` (inset grouped), `Form` (every add or edit sheet, login and sign-up), system section headers and footers, `LabeledContent`, `Picker`, `DatePicker`, `TextField`, `SecureField`, `ContentUnavailableView`, sheets with detents, toolbar items and system button styles (`.glassProminent` for the main action, `.glass` for secondary ones, `role: .destructive`, `role: .confirm`, `role: .cancel`, `role: .close`). Minimum iOS is 26.
- **Liquid Glass is provided by the system.** Navigation bars, toolbar items, sheets and controls get it automatically. Don't put glass on content (rows, cards, badges); HIG keeps it for the control and navigation layer. Use `glassEffect` only for a custom floating control the system has no component for (there is none today).
- **The system owns iOS margins, insets and shapes.** Screen margins, list and form row insets, section spacing, corner radii, button shapes and heights, and sheet corners come from the system. iOS screens set no padding, corner radius, row inset or section spacing on system containers; `ios/scripts/check-design-tokens.sh` flags it.
- **Our tokens apply to the web and to custom iOS views only.** Custom iOS views are the ones Apple doesn't provide: `StatusBadge`, the content of a rent row (`RentRow`), the bank account row and the welcome hero. Inside them, spacing comes from the scale below, never raw numbers.
- **Shared on both platforms:** the monochrome palette (ink on ivory, with dark variants), the status colors and the rule that status is always a word, the two typefaces (Lora for display, Allo for everything else) and their roles (scaled with Dynamic Type on iOS), and tabular digits for amounts.
- **Monochrome on iOS too.** The `AccentColor` asset is the ink color and the root view sets `.tint(Palette.ink)` (sheets set it again), so prominent glass buttons, toggles, links and progress bars are ink, not blue. Lists and forms keep the system's inset grouped layout and glass bars; only their colors change: `.scrollContentBackground(.hidden)` with the ivory background, and `.listRowBackground` with the row color (`warmGroupedBackground()` and `warmRows()` in `DesignSystem/Surfaces.swift`).

Sources: Apple HIG [Materials](https://developer.apple.com/design/human-interface-guidelines/materials) ("Don't use Liquid Glass in the content layer"; "Standard components from system frameworks pick up the appearance and behavior of this material automatically"), [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons), [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars), [Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets), [Lists and tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables), [Layout](https://developer.apple.com/design/human-interface-guidelines/layout), [Color](https://developer.apple.com/design/human-interface-guidelines/color), [Typography](https://developer.apple.com/design/human-interface-guidelines/typography).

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
| `space.12` (xxl) | 48 | 3rem | Web section padding on wide screens |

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
| `iconSize.sm` / `md` / `lg` | 20 / 24 / 64 | Inline icons, toolbar icons, the welcome screen symbol. |
| `contentMaxWidth` | 960 px (web), 600 pt (iPad, if ever) | Page content width. Long text is also capped at 40rem. |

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

- **Lora** (serif) for display: the hero line, screen titles (the iOS navigation titles, large and inline), section titles on the web, the Cobros total and empty-state titles. Set at regular or medium weight, large and calm, the way Claude sets its serif headings over a plain sans.
- **Allo** (sans) for everything else: body, labels, buttons, rows, badges, amounts. Roundness is fixed at 50 ("Friendly", the designer's default): at text sizes the rounding is barely visible, it softens the Inter-based shapes enough to sit well next to Lora, the static iOS faces are cut at that value so iOS and web match, and the web file with roundness fixed at 50 is half the size of the full variable file.

On iOS every role is `Font.custom(_:size:relativeTo:)` at Apple's default point size for its text style, so Dynamic Type scales every role. The web uses fixed rem sizes.

| Role | Face | iOS (relative to) | Web | Use |
| --- | --- | --- | --- | --- |
| `display` | Lora 400 | 34, `.largeTitle` | clamp(2.25rem, 8.5vw, 3.25rem) | Hero line |
| navigation title | Lora 500 / 600 | 34 `.largeTitle` / 17 `.headline` | (none) | iOS large and inline titles, through `UINavigationBar.appearance()` |
| `title` | Lora 400 (500 on iOS) | 22, `.title2` | clamp(1.625rem, 5vw, 2.125rem) | Section titles on the web, empty-state title, the welcome wordmark |
| `hero` | Lora 400 | 34, `.largeTitle` | clamp(2rem, 7vw, 2.75rem) | The month's collected total on Cobros (proportional figures: one number, no column) |
| `headline` | Allo 600 | 17, `.headline` | 1.0625rem, 600 | Card titles, names |
| `body` | Allo 400 | 17, `.body` | 1.0625rem, 400 | Running text; the iOS default font for every system control |
| `subheadline` | Allo 400 | 15, `.subheadline` | 0.9375rem, 400 | Secondary lines (unit, due date) |
| `footnote` | Allo 400 | 13, `.footnote` | 0.8125rem, 400 | Help text, disclaimers |
| `eyebrow` | Allo 500 | 13, `.footnote` | 0.8125rem, 500, uppercase, 0.08em tracking on the web | The month over the Cobros total, labels over sections |
| `badge` | Allo 500 | 15, `.subheadline` | 0.875rem, 500 | Status badges |
| `amount` | Allo 600, tabular | 17, `.headline` | headline + `tabular-nums` | Amounts in rows |

**All buttons use Allo medium (weight 500), on every platform:** primary, secondary, destructive, toolbar, text and link-style buttons. On iOS that is `.fontWeight(.medium)` on button labels (set once in the shared button styling and on toolbar items); on the web it is `font-weight: 500` through a `--button-weight` token. No button uses semibold or bold.

Amounts use Allo's tabular figures (`tnum`; `.monospacedDigit()` on iOS, `font-variant-numeric: tabular-nums` on the web). Line height on the web is 1.5 for body and 1.15 for titles; display type has -0.015em tracking. On iOS the root view sets `Typography.body` as the default font, so system rows, form fields and buttons use Allo too; the segmented control gets Allo through `UISegmentedControl.appearance()`. SwiftUI has no font modifier for navigation titles in the iOS 27.2 SDK (`navigationTitle` takes only text; checked in `SwiftUI.swiftinterface`), so `SystemChromeStyle` sets `largeTitleTextAttributes` and `titleTextAttributes` on the appearance proxy, which keeps the system glass bar. Those two fonts follow the Dynamic Type size at launch.

### Fonts and licenses

| Font | Version | Source | License | Files |
| --- | --- | --- | --- | --- |
| Allo, by Josh Puckett | 1.0.3 (2026-11-18) | [github.com/joshpuckett/allo](https://github.com/joshpuckett/allo), release `Allo-1.0.3.zip`; [allo.joshpuckett.me](https://allo.joshpuckett.me/) | SIL OFL 1.1 | iOS: `ios/Rentacuenta/Fonts/Allo-{Regular,Medium,SemiBold}.otf` (static, roundness 50, PostScript names `Allo-Regular`, `Allo-Medium`, `Allo-SemiBold`). Web: `web/app/fonts/AlloVariableFriendly.woff2` (weight 100-900, optical size, roundness 50) through `next/font/local`. OG image: `web/assets/fonts/Allo-Regular.otf`. |
| Lora, by Cyreal | 3.021 | [github.com/cyrealtype/Lora-Cyrillic](https://github.com/cyrealtype/Lora-Cyrillic); [Google Fonts](https://fonts.google.com/specimen/Lora) | SIL OFL 1.1 | iOS: `ios/Rentacuenta/Fonts/Lora-Variable.ttf` (family `Lora`, weight 400-700; Core Text maps the weight trait to the weight axis). Web: `next/font/google` (variable). OG image: `web/assets/fonts/Lora-Medium.ttf` (Satori reads TTF, OTF or WOFF, not WOFF2). |

Each folder with font files has the OFL text next to it (`Allo-OFL.txt`, `Lora-OFL.txt`), and the iOS app bundles both. The web vendors the Allo file instead of depending on the `allo-font` npm package because `next/font/local` needs a path relative to `layout.tsx`, and npm workspaces can put `node_modules` in a different folder depending on where the install runs.

## 6. Color

Monochrome, inspired by the Claude apps and anthropic.com: warm ivory backgrounds, near-black ink, a warm gray ramp, thin warm borders instead of shadows, and ink buttons with ivory text (inverted in dark mode). **Inspired by, not copied:** the values are our own, and rentacuenta uses none of Anthropic's logo, wordmark, spark mark, fonts or terracotta accent. Status is the only hue.

| Token (web / iOS asset) | Light | Dark | Use |
| --- | --- | --- | --- |
| `--bg` / `Background` (also `LaunchBackground`) | `#F4F1EA` | `#1B1A17` | Screen and page background |
| `--surface` / `SecondaryBackground` | `#FCFBF8` | `#262521` | List and form rows, the web hero card |
| `--ink` / `Ink` = `AccentColor` | `#1C1B18` | `#F2EFE7` | Text, tint, primary buttons. 15.3:1 on `bg` (light), 15.1:1 (dark) |
| `--ink-secondary` / `InkSecondary` | `#5F5C55` | `#B3AFA5` | Secondary text. 5.9:1 on `bg`, 6.5:1 on `surface` (light); 8.0:1 and 7.0:1 (dark) |
| `--ink-tertiary` / `InkTertiary` | `#8A877F` | `#858178` | Decorative only (underlines, faint marks). 3.2:1, so never for text that matters |
| `--on-ink` / `OnInk` | `#FCFBF8` | `#1B1A17` | Text on an ink fill (primary button label) |
| `--border` / `Separator` | `#DCD8CE` | `#3A3833` | Hairlines, card borders |
| `--fill` / `Fill` | `#EAE6DC` | `#312F2B` | Quiet fills (callout, progress track, hover) |
| `--danger` / `Danger` | `#A33A2A` | `#EDB3A6` | Error text, always with a symbol. 5.8:1 (light), 9.6:1 (dark) |

Status badges are a pale fill with dark text in light mode and a deep fill with pale text in dark mode. Every pair is above 4.5:1:

| Status | Light fill / text | Ratio | Dark fill / text | Ratio |
| --- | --- | --- | --- | --- |
| `paid` (Pagado, Activa) | `#E2EADB` / `#2E5626` | 6.9:1 | `#2A3625` / `#B5CFA5` | 7.5:1 |
| `pending` (Pendiente) | `#F2E6CC` / `#6E4A0C` | 6.4:1 | `#3B3020` / `#E3C68C` | 7.8:1 |
| `late` (Atrasado) | `#F4DDD6` / `#8C2F1F` | 6.4:1 | `#3E2622` / `#EDB3A6` | 7.7:1 |
| `neutral` (Declarado) | `#E7E4DC` / `#4A4842` | 7.2:1 | `#33312C` / `#C9C5BB` | 7.5:1 |

Status colors are only for status, and status is never shown by color alone. iOS reads every color from the asset catalog (`Palette` and `StatusColor` in `Colors.swift`); the web reads them from `tokens.css`, with the dark values under `prefers-color-scheme: dark`.

Sources for the reference look: Anthropic's published brand colors in [anthropics/skills brand-guidelines](https://github.com/anthropics/skills/blob/main/skills/brand-guidelines/SKILL.md) (dark `#141413`, light `#faf9f5`, mid gray `#b0aea5`, light gray `#e8e6dc`); the [shadcn.io Anthropic design notes](https://www.shadcn.io/design/anthropic) (slate ink on ivory cream with no chromatic call to action, hairline `#d1cfc5`, soft 16 px radius, no shadows); [Siteprint on Claude's fonts](https://siteprint.app/blog/claude-fonts/) (a large light serif over plain sans text "is most of what makes Claude look like Claude"); and [Geist's Anthropic identity case study](https://geist.co/work/anthropic) (a serif and sans pairing, warmth for both marketing and product UI).

## 7. Components

Each component owns its internal spacing, so screens only place components.

### Web

| Component | Spec |
| --- | --- |
| `Card` | `space.6` padding, `radius.md`, 1 px `border` and no fill or shadow. Children stacked with `stackTight` unless stated. |
| Section | `section-padding` top and bottom with a hairline `border` on top. One section ("¿Por qué ahora?") is an inverted band: `on-ink` text on `ink`. |
| `SectionHeader` | `subheadline`, secondary color, `sectionHeaderGap` below, aligned with card content. |
| `StatusBadge` | `badge` type, `space.2` horizontal and `space.1` vertical padding, `radius.full`, status fill with status text. |
| `PrimaryButton` / `SecondaryButton` | `buttonHeight`, `radius.full`, Allo medium (500) at the `headline` size. Primary: ink fill, `on-ink` text. Secondary: 1 px ink border, transparent. |
| `RentRow` | Text block (name `headline`, unit and due date `subheadline`, `stackTight`) and trailing block (amount `headline` monospaced, badge), `inlineGap` between. |
| `FormField` | Label (`subheadline`, primary color), `stackRegular`, input (`inputHeight`), optional help or error (`footnote`) after `stackTight`. Fields separated by `fieldGap`. |
| `EmptyState` | Centered, `space.8` from the top, title (`title`), `stackRegular`, body (`body`, secondary), `sectionGap`, button. |
| `InfoBox` | Like `Card` with `footnote` text and a dashed border, used for notices and disclaimers. The callout uses the `fill` color instead of a border. |

### iOS

| Need | Use | Custom? |
| --- | --- | --- |
| Screen with a title | `NavigationStack` + `.navigationTitle` (large title; inline in sheets) | System |
| Card, grouped rows, section header | `List` with `.insetGrouped`, `Section` header and footer | System |
| Form field, label, help text | `Form` with `TextField` / `SecureField` / `Picker` / `DatePicker`; help in the section footer | System |
| Primary and secondary button | Toolbar item with `role: .confirm` in sheets; `.buttonStyle(.glassProminent)` / `.glass` with `.controlSize(.large)` and `.buttonSizing(.flexible)` outside lists; `safeAreaBar(edge: .bottom)` for a form's main action | System |
| Destructive action | `Button(role: .destructive)` in its own list section, confirmed with `confirmationDialog` | System |
| Close / cancel a sheet | `Button(role: .close)` / `Button(role: .cancel)` in the toolbar | System |
| Empty state | `ContentUnavailableView` with its title label in `Typography.title` | System |
| Notice or disclaimer | Section footer text, or a `Label` row | System |
| Key-value row | `LabeledContent` | System |
| `StatusBadge` | `badge` type, `space.2` horizontal and `space.1` vertical padding, capsule, status fill with status text. Never glass. | Custom |
| `MonthSummary` | The top of Cobros, on the screen background (clear row background): month (`eyebrow`, secondary), collected total (`hero`), "cobrado de $Y" (`body`, secondary), a system `ProgressView` in ink; `stackRegular` and `stackTight` gaps. | Custom |
| `RentRow` | Row content inside a `List` row: text block (name `headline`, unit and due date `subheadline`, `stackTight`) and trailing block (amount monospaced `headline`, badge), `inlineGap` between. At accessibility text sizes it stacks with `stackRegular`. | Custom |
| `BankAccountRow` | Alias and masked CLABE (`stackTight`) with the status badge, `inlineGap`; stacks at accessibility sizes. | Custom |
| `ErrorText` | `danger` `footnote` label with an exclamation symbol, in a section footer. | Custom |

## 8. Implementation

- **iOS:** `ios/Rentacuenta/DesignSystem/` holds `Spacing.swift` (the scale and the semantic names used inside custom views), `Typography.swift` (roles and the navigation title fonts), `Colors.swift` (`Palette`, `StatusColor`), `Surfaces.swift` (warm list and screen backgrounds) and the custom components above. The fonts live in `ios/Rentacuenta/Fonts/` and are registered with `UIAppFonts` in `project.yml`. There are no radius or size tokens on iOS: the system owns them. `RentRow` gaps scale with Dynamic Type through `@ScaledMetric`.
- **Web:** `web/app/tokens.css` holds the same tokens as CSS custom properties (`--space-1` … `--space-12`, `--screen-margin`, `--card-padding`, `--radius-md`, …). `globals.css` uses only these.
- **Enforcement:** `ios/scripts/check-design-tokens.sh` runs before every UI test build. It fails on raw numbers in `padding`, `spacing:`, `cornerRadius`, frame sizes or font sizes anywhere in the app outside `Spacing.swift`, and on screens in `Views/` that override system containers (explicit padding, corner radii, rounded shapes, list row insets, content margins, section spacing, hand-drawn cell backgrounds). It also fails on raw colors (hex, RGB, or fixed system colors such as `.white`) outside `Colors.swift`, and on custom font names, system text styles in `.font(...)` or `.fontDesign(...)` outside `Typography.swift`. On the web a test fails if CSS outside `tokens.css` contains raw px or rem values for padding, margin, gap, border-radius, font size or max width, or any hex, `rgb()` or `hsl()` color.
