# rentacuenta design system

Version 1, 2026-11-19. This is the single source for spacing, sizes, corner radii, type and color, on iOS and on the web. Screens may only use the tokens defined here: no raw numbers for padding, gaps or radii in view code or CSS.

## Why
An audit of milestone 1 found 8 different spacing values on iOS (2, 4, 6, 8, 10, 12, 20, 24) and 15 on the web (0.15 to 3 rem). The card corner radius was 12 on iOS and 14 on the web. Similar elements had different gaps, for example the title-to-subtitle gap was 2, 4 or 6 depending on the screen.

## 1. Spacing scale (4-point grid)

Every gap, padding and margin is one of these values. Web values use 1 rem = 16 px.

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

Views use these names, not the raw scale, so a layout change is made in one place.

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

| Token | Value | Rule |
| --- | --- | --- |
| `minTapTarget` | 44 | Minimum height and width of anything tappable. |
| `buttonHeight` | 50 | Primary and secondary full-width buttons. |
| `inputHeight` | 44 | Minimum height of text fields. |
| `iconSize.sm` / `md` / `lg` | 20 / 24 / 64 | Inline icons, toolbar icons, the welcome screen symbol. |
| `contentMaxWidth` | 960 px (web), 600 pt (iPad, if ever) | Page content width. Long text is also capped at 40rem. |

## 4. Corner radius

| Token | Value | Use |
| --- | --- | --- |
| `radius.sm` | 8 | Inputs on the web, small chips. |
| `radius.md` | 12 | Cards, grouped rows, info boxes (iOS and web). |
| `radius.lg` | 20 | Sheets and large hero containers. |
| `radius.full` | capsule | Status badges and pill buttons. |

iOS cards use the continuous corner style.

## 5. Type

iOS uses Dynamic Type text styles only (no fixed point sizes, except the welcome symbol). The web mirrors them with fixed rem sizes.

| Role | iOS style | Web | Use |
| --- | --- | --- | --- |
| `display` | `.largeTitle.bold()` | clamp(2rem, 8vw, 3.25rem), 700 | Screen titles ("Cobros"), hero line |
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
| `brand` | añil `#3D35B5` (dark mode `#6F68E0`) | Accent, primary buttons, links |
| `status.paid` | `#1B7A3D` | "Pagado" badge background, white text |
| `status.pending` | `#8A5A00` | "Pendiente" badge background, white text |
| `status.late` | `#B3261E` | "Atrasado" badge background, white text |
| `status.neutral` | `#55555F` | Badges with no payment meaning (for example "Declarado"), white text |
| text / secondary / background / grouped background / separator | system colors on iOS; `--text`, `--muted`, `--bg`, `--bg-alt`, `--border` on the web | |

Status colors are only for status, and status is never shown by color alone.

## 7. Components

Each component owns its internal spacing, so screens only place components using section and card gaps.

| Component | Spec |
| --- | --- |
| `Card` | `cardPadding` on all sides, `radius.md`, grouped background. Children stacked with `stackTight` unless stated. |
| `SectionHeader` | `subheadline`, secondary color, `sectionHeaderGap` below, aligned with card content. |
| `StatusBadge` | `badge` type, `space.2` horizontal and `space.1` vertical padding, `radius.full`, status color fill, white text. |
| `PrimaryButton` / `SecondaryButton` | `buttonHeight`, full width, `radius.md` on iOS (prominent bordered style), `radius.full` on the web; `headline` type. |
| `RentRow` | Text block (name `headline`, unit and due date `subheadline`, `stackTight`) and trailing block (amount `headline` monospaced, badge), `inlineGap` between. At accessibility text sizes it stacks vertically with `stackRegular`. |
| `FormField` | Label (`subheadline`, primary color, so it differs from a `SectionHeader`), `stackRegular`, input (`inputHeight`), optional help or error (`footnote`) after `stackTight`. Fields separated by `fieldGap`. |
| `EmptyState` | Centered, `space.8` from the top, title (`title`), `stackRegular`, body (`body`, secondary), `sectionGap`, button. |
| `InfoBox` | Like `Card` with `footnote` text, used for notices and disclaimers. |

## 8. Implementation

- **iOS:** `ios/Rentacuenta/DesignSystem/` holds `Spacing.swift`, `Radius.swift`, `Sizes.swift`, `Typography.swift` and the components above. Spacing values scale with Dynamic Type through `@ScaledMetric` where a layout grows with text (card padding, row gaps), capped at `space.6` (24) so text keeps room at accessibility sizes; screen margins stay fixed.
- **Web:** `web/app/tokens.css` holds the same tokens as CSS custom properties (`--space-1` … `--space-12`, `--screen-margin`, `--card-padding`, `--radius-md`, …). `globals.css` uses only these.
- **Enforcement:** a test fails if iOS view files contain numeric literals in `padding`, `spacing:`, `cornerRadius` or `frame(minHeight:)`, or if web CSS outside `tokens.css` contains raw px or rem values for padding, margin, gap or border-radius.
