import RentacuentaCore
import UIKit

/// The one-page receipt of a paid month, drawn on the device as a Letter-size PDF in the app's calm
/// monochrome: wordmark, "Recibo de renta", the amount, then one labeled line per detail.
enum ReceiptPDF {
  static func data(for receipt: Receipt, generatedOn today: String = MXDate.string(from: Date())) -> Data {
    let page = CGRect(x: 0, y: 0, width: Spacing.receiptPageWidth, height: Spacing.receiptPageHeight)
    let format = UIGraphicsPDFRendererFormat()
    format.documentInfo = [
      kCGPDFContextTitle as String: "Recibo de renta \(receipt.folio)",
      kCGPDFContextCreator as String: "rentacuenta",
    ]
    return UIGraphicsPDFRenderer(bounds: page, format: format).pdfData { context in
      context.beginPage()
      draw(receipt, in: page, context: context.cgContext, today: today)
    }
  }

  /// Writes the PDF to a temporary file named after the folio, for QuickLook and sharing.
  static func write(_ receipt: Receipt) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(receipt.fileName)
    try data(for: receipt).write(to: url, options: .atomic)
    return url
  }

  private static func draw(_ receipt: Receipt, in page: CGRect, context: CGContext, today: String) {
    let margin = Spacing.receiptMargin
    let width = page.width - margin * 2
    var y = margin

    y += text("rentacuenta", PrintTypography.wordmark, PrintPalette.primary, at: CGPoint(x: margin, y: y), width: width)
    y += Spacing.receiptBlockGap
    y += text("Recibo de renta", PrintTypography.title, PrintPalette.ink, at: CGPoint(x: margin, y: y), width: width)
    y += Spacing.space2
    y += text(
      "\(receipt.unitLabel) · \(receipt.monthText)", PrintTypography.body, PrintPalette.inkSecondary,
      at: CGPoint(x: margin, y: y), width: width)
    y += Spacing.receiptBlockGap
    y += text(
      Money.format(centavos: receipt.amountCentavos), PrintTypography.amount, PrintPalette.ink,
      at: CGPoint(x: margin, y: y), width: width)
    y += Spacing.space1
    y += text(receipt.methodText, PrintTypography.body, PrintPalette.inkSecondary, at: CGPoint(x: margin, y: y), width: width)
    y += Spacing.receiptBlockGap

    rule(at: y, from: margin, width: width, context: context)
    let valueX = margin + Spacing.receiptLabelColumn
    for line in receipt.lines {
      y += Spacing.space3
      let labelHeight = text(
        line.label, PrintTypography.label, PrintPalette.inkSecondary, at: CGPoint(x: margin, y: y),
        width: Spacing.receiptLabelColumn - Spacing.space3)
      let valueHeight = text(
        line.value, PrintTypography.value, PrintPalette.ink, at: CGPoint(x: valueX, y: y), width: width - Spacing.receiptLabelColumn)
      y += max(labelHeight, valueHeight) + Spacing.space3
      rule(at: y, from: margin, width: width, context: context)
    }

    let footer = "Generado con rentacuenta el \(MXDate.long(today))."
    let footerHeight = PrintTypography.label.lineHeight
    _ = text(
      footer, PrintTypography.label, PrintPalette.inkSecondary,
      at: CGPoint(x: margin, y: page.height - margin - footerHeight), width: width)
  }

  /// Draws wrapped text and returns its height.
  @discardableResult
  private static func text(_ string: String, _ font: UIFont, _ color: UIColor, at origin: CGPoint, width: CGFloat) -> CGFloat {
    let attributed = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
    let bounds = attributed.boundingRect(
      with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading],
      context: nil)
    attributed.draw(
      with: CGRect(origin: origin, size: CGSize(width: width, height: ceil(bounds.height))),
      options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
    return ceil(bounds.height)
  }

  private static func rule(at y: CGFloat, from x: CGFloat, width: CGFloat, context: CGContext) {
    context.setFillColor(PrintPalette.separator.cgColor)
    context.fill(CGRect(x: x, y: y, width: width, height: Spacing.receiptHairline))
  }
}
