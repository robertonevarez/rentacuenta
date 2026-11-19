# rentacuenta design system

Version 2, 2026-11-19. This is the single source for spacing, sizes, corner radii, type and color, on iOS and on the web. Read the platform rules first: on iOS most of the layout belongs to the system.

## Platform rules

- **iOS: Apple's components and the Human Interface Guidelines come first.** Screens are built from `NavigationStack` (large titles), `List` (inset grouped), `Form` (every add or edit sheet, login and sign-up), system section headers and footers, `LabeledContent`, `Picker`, `DatePicker`, `TextField`, `SecureField`, `ContentUnavailableView`, sheets with detents, toolbar items and system button styles (`.glassProminent` for the main action, `.glass` for secondary ones, `role: .destructive`, `role: .confirm`, `role: .cancel`, `role: .close`). Minimum iOS is 26.
- **Liquid Glass is provided by the system.** Navigation bars, toolbar items, sheets and controls get it automatically. Don't put glass on content (rows, cards, badges); HIG keeps it for the control and navigation layer. Use `glassEffect` only for a custom floating control the system has no component for (there is none today).
- **The system owns iOS margins, insets and shapes.** Screen margins, list and form row insets, section spacing, corner radii, button shapes and heights, and sheet corners come from the system. iOS screens set no padding, corner radius, row inset or section spacing on system containers; `ios/scripts/check-design-tokens.sh` flags it.
- **Our tokens apply to the web and to custom iOS views only.** Custom iOS views are the ones Apple doesn't provide: `StatusBadge`, the content of a rent row (`RentRow`), the bank account row and the welcome hero. Inside them, spacing comes from the scale below, never raw numbers.
- **Shared on both platforms:** the brand color, the status colors and the rule that status is always a word, the type roles (Dynamic Type text styles on iOS), and monospaced digits for amounts.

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
| `radius.md` | 12 | Cards, grouped rows, info boxes (iOS and web). |
| `radius.lg` | 20 | Sheets and large hero containers. |
| `radius.full` | capsule | Status badges and pill buttons. |


## 5. Type

iOS uses Dynamic Type text styles only (no fixed point sizes, except the welcome symbol). The web mirrors them with fixed rem sizes.

| Role | iOS style | Web | Use |
| --- | --- | --- | --- |
| `display` | `.largeTitle.bold()` | clamp(2rem, 8vw, 3.25rem), 700 | Hero line; on iOS screen titles are the system large title |
| `title` | `.title2.bold()` | 1.5rem, 700 | Section titles on the web, empty-state title |
| `headline` | `.headline` | 1.0625rem, 600 | Card titles, names, amounts |
| `body` | `.body` | 1.0625rem, 400 | Running text |
| `subheadline` | `.subheadline` | 0.9375rem, 400 | Secondary lines (unit, due date) |
| `footnote` | `.footnote` | 0.8125rem, 400 | Help text, disclaimers |
| `badge` | `.subheadline.weight(.semibold)` | 0.875rem, 600 | Status badges |

Amounts always use monospaced digits. Line height on the web is 1.5 for body and 1.2 for titles.

## 6. Color (unchanged from decisions.md)

| Token | Value | Use |
| --- | --- | --- |
| `brand` | añil `#3D35B5` (dark mode `#6F68E0`) | Accent (the iOS `AccentColor` asset tints prominent glass buttons, links and controls), primary buttons, links |
| `status.paid` | `#1B7A3D` | "Pagado" badge background, white text |
| `status.pending` | `#8A5A00` | "Pendiente" badge background, white text |
| `status.late` | `#B3261E` | "Atrasado" badge background, white text |
| `status.neutral` | `#55555F` | Badges with no payment meaning (for example "Declarado"), white text |
| text / secondary / background / grouped background / separator | system colors on iOS; `--text`, `--muted`, `--bg`, `--bg-alt`, `--border` on the web | |

Status colors are only for status, and status is never shown by color alone.

## 7. Components

Each component owns its internal spacing, so screens only place components.

### Web

| Component | Spec |
| --- | --- |
| `Card` | `cardPadding` on all sides, `radius.md`, grouped background. Children stacked with `stackTight` unless stated. |
| `SectionHeader` | `subheadline`, secondary color, `sectionHeaderGap` below, aligned with card content. |
| `StatusBadge` | `badge` type, `space.2` horizontal and `space.1` vertical padding, `radius.full`, status color fill, white text. |
| `PrimaryButton` / `SecondaryButton` | `buttonHeight`, full width, `radius.full`; `headline` type. |
| `RentRow` | Text block (name `headline`, unit and due date `subheadline`, `stackTight`) and trailing block (amount `headline` monospaced, badge), `inlineGap` between. |
| `FormField` | Label (`subheadline`, primary color), `stackRegular`, input (`inputHeight`), optional help or error (`footnote`) after `stackTight`. Fields separated by `fieldGap`. |
| `EmptyState` | Centered, `space.8` from the top, title (`title`), `stackRegular`, body (`body`, secondary), `sectionGap`, button. |
| `InfoBox` | Like `Card` with `footnote` text, used for notices and disclaimers. |

### iOS

| Need | Use | Custom? |
| --- | --- | --- |
| Screen with a title | `NavigationStack` + `.navigationTitle` (large title; inline in sheets) | System |
| Card, grouped rows, section header | `List` with `.insetGrouped`, `Section` header and footer | System |
| Form field, label, help text | `Form` with `TextField` / `SecureField` / `Picker` / `DatePicker`; help in the section footer | System |
| Primary and secondary button | Toolbar item with `role: .confirm` in sheets; `.buttonStyle(.glassProminent)` / `.glass` with `.controlSize(.large)` and `.buttonSizing(.flexible)` outside lists; `safeAreaBar(edge: .bottom)` for a form's main action | System |
| Destructive action | `Button(role: .destructive)` in its own list section, confirmed with `confirmationDialog` | System |
| Close / cancel a sheet | `Button(role: .close)` / `Button(role: .cancel)` in the toolbar | System |
| Empty state | `ContentUnavailableView` | System |
| Notice or disclaimer | Section footer text, or a `Label` row | System |
| Key-value row | `LabeledContent` | System |
| `StatusBadge` | `badge` type, `space.2` horizontal and `space.1` vertical padding, capsule, status color fill, white text. Never glass. | Custom |
| `RentRow` | Row content inside a `List` row: text block (name `headline`, unit and due date `subheadline`, `stackTight`) and trailing block (amount monospaced `headline`, badge), `inlineGap` between. At accessibility text sizes it stacks with `stackRegular`. | Custom |
| `BankAccountRow` | Alias and masked CLABE (`stackTight`) with the status badge, `inlineGap`; stacks at accessibility sizes. | Custom |
| `ErrorText` | Red `footnote` label with an exclamation symbol, in a section footer. | Custom |

## 8. Implementation

- **iOS:** `ios/Rentacuenta/DesignSystem/` holds `Spacing.swift` (the scale and the semantic names used inside custom views), `Typography.swift`, `Colors.swift` and the custom components above. There are no radius or size tokens on iOS: the system owns them. `RentRow` gaps scale with Dynamic Type through `@ScaledMetric`.
- **Web:** `web/app/tokens.css` holds the same tokens as CSS custom properties (`--space-1` … `--space-12`, `--screen-margin`, `--card-padding`, `--radius-md`, …). `globals.css` uses only these.
- **Enforcement:** `ios/scripts/check-design-tokens.sh` runs before every UI test build. It fails on raw numbers in `padding`, `spacing:`, `cornerRadius`, frame sizes or font sizes anywhere in the app outside `Spacing.swift`, and on screens in `Views/` that override system containers (explicit padding, corner radii, rounded shapes, list row insets, content margins, section spacing, hand-drawn cell backgrounds). On the web a test fails if CSS outside `tokens.css` contains raw px or rem values for padding, margin, gap or border-radius.
