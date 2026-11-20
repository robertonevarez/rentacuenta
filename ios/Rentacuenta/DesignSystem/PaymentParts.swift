import CoreImage
import CoreImage.CIFilterBuiltins
import RentacuentaCore
import SwiftUI

/// A CoDi QR code, drawn module for module so it stays crisp at any size. The code is always dark
/// on white with its quiet zone baked into the image: bank apps can't read it inverted, so it does
/// not follow dark mode.
struct QRCodeImage: View {
  let payload: String
  @State private var image: CGImage?

  var body: some View {
    Group {
      if let image {
        Image(decorative: image, scale: 1)
          .interpolation(.none)
          .resizable()
          .scaledToFit()
      } else {
        Color.clear
      }
    }
    .frame(width: Spacing.qrCodeSize, height: Spacing.qrCodeSize)
    .frame(maxWidth: .infinity)
    .accessibilityElement()
    .accessibilityLabel("Código QR de CoDi")
    .accessibilityIdentifier("payment.qr")
    .task(id: payload) { image = Self.render(payload) }
  }

  /// Modules of white margin around the code; QR readers need at least four.
  private static let quietZone: CGFloat = 4
  /// Pixels per module before SwiftUI scales the image (without interpolation) to its frame.
  private static let pixelsPerModule: CGFloat = 8

  static func render(_ payload: String) -> CGImage? {
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(payload.utf8)
    filter.correctionLevel = "M"
    guard let code = filter.outputImage else { return nil }
    let extent = code.extent.insetBy(dx: -quietZone, dy: -quietZone)
    let framed = code.composited(over: CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: extent))
    let scaled = framed.samplingNearest()
      .transformed(by: CGAffineTransform(scaleX: pixelsPerModule, y: pixelsPerModule))
    return CIContext().createCGImage(scaled, from: scaled.extent)
  }
}

/// The body of a payment sheet, left-aligned on the canvas: the amount (or "Pagado" with a
/// checkmark), one line in ink and one quiet line, such as the countdown.
struct PaymentStatusBlock: View {
  let amount: String
  var title: String?
  var detail: String?
  var isPaid = false
  /// The amount as a row figure instead of the large serif number, when a QR code takes the room.
  var compact = false

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.stackRegular) {
      if isPaid {
        HStack(spacing: Spacing.space2) {
          IconImage(.check, size: Spacing.iconSmall, relativeTo: .title2)
          Text("Pagado").serifFont(Typography.title)
        }
        .foregroundStyle(Palette.ink)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
      }
      if compact {
        Text(amount).font(Typography.amount).foregroundStyle(Palette.ink)
      } else if !isPaid {
        Text(amount)
          .serifFont(Typography.hero)
          .foregroundStyle(Palette.ink)
          .minimumScaleFactor(0.6)
          .lineLimit(1)
      }
      VStack(alignment: .leading, spacing: Spacing.stackTight) {
        if let title {
          Text(title).font(Typography.body).foregroundStyle(Palette.ink)
        }
        if let detail {
          Text(detail)
            .font(Typography.subheadline)
            .monospacedDigit()
            .foregroundStyle(Palette.inkSecondary)
            .contentTransition(.numericText(countsDown: true))
        }
      }
      .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}

/// Work in progress inside a sheet ("Enviando la solicitud…"), in secondary ink.
struct ProgressLine: View {
  let text: String

  var body: some View {
    HStack(spacing: Spacing.inlineGap) {
      ProgressView()
      Text(text).font(Typography.body)
    }
    .foregroundStyle(Palette.inkSecondary)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}
