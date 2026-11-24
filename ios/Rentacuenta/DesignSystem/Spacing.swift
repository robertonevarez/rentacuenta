import CoreGraphics

/// Spacing for the inside of our own views (ledger row, status badge, welcome hero), from the
/// 4-point scale in docs/design-system.md. Lists, forms, sheets, toolbars and buttons take their
/// margins, insets and section spacing from the system, so nothing here applies to them, except the
/// section labels and footers of a canvas list, which are rows (`CanvasSection`).
enum Spacing {
  static let space1: CGFloat = 4
  static let space2: CGFloat = 8
  static let space3: CGFloat = 12
  static let space4: CGFloat = 16
  static let space6: CGFloat = 24
  static let space8: CGFloat = 32
  static let space12: CGFloat = 48

  /// Between lines of one text block (name, unit, due date).
  static let stackTight = space1
  /// Between a block and the line that follows it, or rows of a stacked layout.
  static let stackRegular = space2
  /// Between side-by-side elements in a custom row (text block and amount).
  static let inlineGap = space3
  /// Between stacked buttons outside a list.
  static let buttonStackGap = space3
  /// The large glass button: the system's large control height, scaled with Dynamic Type, and the
  /// label's side padding.
  static let buttonHeight: CGFloat = 50
  static let buttonPadding = space4
  /// The hairline of the bevel on buttons and badges.
  static let bevelWidth: CGFloat = 1
  /// Between the blocks of a custom screen layout (the welcome hero).
  static let sectionGap = space6
  /// Between the words of `TextTabs` ("Este mes   Historial").
  static let textTabGap = space6
  /// The marker stroke behind the chosen `TextTabs` word: its height from the bottom of the word,
  /// and how far it reaches past each end, like a highlighter swipe.
  static let textTabMarkHeight: CGFloat = 10
  static let textTabMarkBleed: CGFloat = 4
  /// The smallest height of something tappable we draw ourselves (a `TextTabs` word); Apple's minimum.
  static let minTapTarget: CGFloat = 44

  // The Puntaje rhythm: 4–8 inside a group, 32 between sections, the same after every block.
  /// From a screen header to the score hero under it (the explainer's sample).
  static let heroLeadGap = space8
  /// From the score hero to the section after it (the chart, or the rows when there is no chart).
  static let heroSectionBreak = space8
  /// From the chart to the rows section under it.
  static let rowsBreak = space8

  // A canvas list's section labels and footers are rows (`CanvasSection`), so the system's header
  // and footer spacing doesn't apply; these stand in for it. Each sits on the neighboring row's own
  // inset, so the visible gaps are a little larger.
  /// From the row above to a section label: the break between sections.
  static let sectionLabelLead = space6
  /// From a section label to its first row.
  static let sectionLabelGap = space2
  /// From the divider under a section's last row to its footer.
  static let sectionFooterGap = space2
  /// From a section footer to the next row.
  static let sectionFooterTrail = space4

  // Sizes of the ledger's own marks. Scaled with Dynamic Type through @ScaledMetric where used.
  /// An icon beside a line of text (a checkmark, a chevron, the error mark).
  static let iconXSmall: CGFloat = 16
  /// An icon inside an avatar circle.
  static let iconSmall: CGFloat = 20
  /// The initials circle at the start of ledger and setup rows.
  static let avatarSize: CGFloat = 40
  /// The late dot before a row's detail line.
  static let dotSize = space2
  /// A month in the twelve-month strip.
  static let monthDotSize = space3
  /// The ring of a month that is still due.
  static let ringWidth: CGFloat = 1.5
  /// Height of the segmented bar under the Cobros total.
  static let barHeight = space2
  /// The thin bar of each score component in "Cómo se calcula" and the report preview.
  static let thinBarHeight = space1
  /// The largest side of a CoDi QR code; narrower screens fit it to the column. Large enough to scan
  /// across a table.
  static let qrCodeSize: CGFloat = 280
  /// The circle above a payment phase's message (waiting, paid), and the icon inside it.
  static let paymentMarkSize: CGFloat = 88
  static let paymentMarkIcon: CGFloat = 40
  /// The score chart in "Puntaje": its plot height, the line and the area of the latest point.
  static let chartHeight: CGFloat = 120
  static let chartLineWidth: CGFloat = 2
  static let chartPointArea: CGFloat = 36
  /// How far up the canvas glow reaches before it is gone, as a fraction of the screen height.
  static let canvasGlowHeight: CGFloat = 0.4

  // The printed receipt, in PDF points on a US Letter page (the "carta" size used in Mexico).
  static let receiptPageWidth: CGFloat = 612
  static let receiptPageHeight: CGFloat = 792
  static let receiptMargin: CGFloat = 48
  /// Between the receipt's header blocks (wordmark, title, amount, details).
  static let receiptBlockGap = space6
  /// Width of the label column of the receipt's detail lines.
  static let receiptLabelColumn: CGFloat = 160
  static let receiptHairline: CGFloat = 0.5
}
