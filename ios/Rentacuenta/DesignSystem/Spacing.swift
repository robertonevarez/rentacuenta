import CoreGraphics

/// Spacing for the inside of our own views (ledger row, status badge, welcome hero), from the
/// 4-point scale in docs/design-system.md. Lists, forms, sheets, toolbars and buttons take their
/// margins, insets and section spacing from the system, so nothing here applies to them.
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
  /// Between the blocks of a custom screen layout (the welcome hero).
  static let sectionGap = space6

  // The Puntaje rhythm: 4–8 inside a group, 24 between related groups, 32–48 between sections.
  /// From a screen header to the score hero under it (the explainer's sample).
  static let heroLeadGap = space8
  /// From the gauge (its "0" and "100" included) to the tier verdict under it.
  static let heroVerdictGap = space6
  /// From the score hero to the section after it (the chart, or the rows when there is no chart).
  static let heroSectionBreak = space12
  /// From the chart to the rows section under it.
  static let rowsBreak = space8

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
  /// The half-circle gauge at the center of Puntaje: its widest outer diameter (narrower columns fit
  /// it, scaled with the score's Dynamic Type), the arc's stroke, the tier ticks (hairline width and
  /// how far they reach past the arc's outer edge), and the gap from the bottom of each foot to its
  /// "0" or "100".
  static let scoreGaugeWidth: CGFloat = 320
  static let scoreGaugeStroke = space2
  static let scoreGaugeTickWidth: CGFloat = 1
  static let scoreGaugeTickOverhang = space1
  static let scoreGaugeEndLabelGap = space1
  /// The share of the bowl's inner width the score may take, so its corners clear the curve.
  static let scoreGaugeBowlShare: CGFloat = 0.8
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
